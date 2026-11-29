# frozen_string_literal: true

require 'net/http'
require 'json'
require 'uri'
require 'openssl'
require 'time'
require 'bigdecimal'
require 'bigdecimal/util'
require 'securerandom'
require 'monitor'
require 'logger'
require 'digest'
require 'cgi'

module MagnumOpus
  ##
  # Custom exceptions for Magnum Opus Wallet & Oracle Operations
  class WalletServiceError < StandardError; end
  class NetworkError < WalletServiceError; end
  class InvalidAddressError < WalletServiceError; end
  class RateLimitError < WalletServiceError; end
  class CalculationError < WalletServiceError; end
  class OracleError < WalletServiceError; end
  class ConfigurationError < WalletServiceError; end

  ##
  # MagnumOpus::WalletService
  #
  # High-performance, fault-tolerant glue-layer service for the Magnum Opus Web3 ecosystem.
  # Bridges front-end telemetry, back-end transaction processors, smart contracts, and
  # high-frequency crypto computation engines with real-time multi-chain balances,
  # automated exchange-rate feeds, DeFi impermanent-loss models, gas-estimation oracles,
  # and NFT asset-portfolio metadata.
  #
  class WalletService
    include MonitorMixin

    # ---------------------------------------------------------------------
    # Configuration constants
    # ---------------------------------------------------------------------
    BASE_COINGECKO_URI    = URI('https://api.coingecko.com/api/v3')
    DEFAULT_TIMEOUT_SEC   = 5
    DEFAULT_CACHE_TTL_SEC = 60
    MAX_RETRY_ATTEMPTS    = 3
    MAX_REQUESTS_PER_MIN  = 30

    # Fallback rates in USD when external pricing APIs are unavailable or rate-limited
    FALLBACK_RATES = {
      'eth'       => BigDecimal('3450.75'),
      'ethereum'  => BigDecimal('3450.75'),
      'btc'       => BigDecimal('67850.20'),
      'bitcoin'   => BigDecimal('67850.20'),
      'sol'       => BigDecimal('185.40'),
      'solana'    => BigDecimal('185.40'),
      'matic'     => BigDecimal('0.72'),
      'polygon'   => BigDecimal('0.72'),
      'arbitrum'  => BigDecimal('1.12'),
      'optimism'  => BigDecimal('2.45'),
      'avax'      => BigDecimal('38.60'),
      'avalanche' => BigDecimal('38.60'),
      'bnb'       => BigDecimal('582.30'),
      'usdt'      => BigDecimal('1.00'),
      'tether'    => BigDecimal('1.00'),
      'usdc'      => BigDecimal('1.00'),
      'mag'       => BigDecimal('4.20'),
      'magnum'    => BigDecimal('4.20')
    }.freeze

    SUPPORTED_CHAINS = %i[ethereum solana polygon arbitrum optimism avalanche bsc].freeze

    CHAIN_METADATA = {
      ethereum:  { name: 'Ethereum Mainnet',   native: 'ETH',   chain_id: 1,     block_time_sec: 12.0, rpc: 'https://rpc.ankr.com/eth' },
      solana:    { name: 'Solana High-Speed',  native: 'SOL',   chain_id: 101,   block_time_sec: 0.4,  rpc: 'https://api.mainnet-beta.solana.com' },
      polygon:   { name: 'Polygon PoS',        native: 'MATIC', chain_id: 137,   block_time_sec: 2.1,  rpc: 'https://polygon-rpc.com' },
      arbitrum:  { name: 'Arbitrum One L2',    native: 'ETH',   chain_id: 42161, block_time_sec: 0.25, rpc: 'https://arb1.arbitrum.io/rpc' },
      optimism:  { name: 'OP Mainnet L2',      native: 'ETH',   chain_id: 10,    block_time_sec: 2.0,  rpc: 'https://mainnet.optimism.io' },
      avalanche: { name: 'Avalanche C-Chain',  native: 'AVAX',  chain_id: 43114, block_time_sec: 1.5,  rpc: 'https://api.avax.network/ext/bc/C/rpc' },
      bsc:       { name: 'BNB Smart Chain',    native: 'BNB',   chain_id: 56,    block_time_sec: 3.0,  rpc: 'https://bsc-dataseed.binance.org' }
    }.freeze

    # Token metadata per chain - address, decimals and CoinGecko identifier
    KNOWN_TOKENS = {
      ethereum: {
        'USDT' => { address: '0xdAC17F958D2ee523a2206206994597C13D831ec7', decimals: 6,  coingecko_id: 'tether' },
        'USDC' => { address: '0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48', decimals: 6,  coingecko_id: 'usd-coin' },
        'MAG'  => { address: '0x999999cf1046e68e36E1aA2E0E07105eDDD1f08E', decimals: 18, coingecko_id: 'magnum' },
        'WBTC' => { address: '0x2260FAC5E5542a773Aa44fBCfeDf7C193bc2C599', decimals: 8,  coingecko_id: 'bitcoin' }
      },
      polygon: {
        'USDC' => { address: '0x2791Bca1f2de4661ED88A30C99A7a9449Aa84174', decimals: 6,  coingecko_id: 'usd-coin' },
        'WETH' => { address: '0x7ceB23fD6bC0adD59E62ac25578270cFf1b9f619', decimals: 18, coingecko_id: 'ethereum' },
        'MAG'  => { address: '0x333333cf1046e68e36E1aA2E0E07105eDDD1f08E', decimals: 18, coingecko_id: 'magnum' }
      },
      solana: {
        'USDC' => { address: 'EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v', decimals: 6,  coingecko_id: 'usd-coin' },
        'MAG'  => { address: 'MAGNUMxx11111111111111111111111111111111111', decimals: 9,  coingecko_id: 'magnum' }
      },
      arbitrum: {
        'USDC' => { address: '0xaf88d065e77c8cC2239327C5EDb3A432268e5831', decimals: 6,  coingecko_id: 'usd-coin' },
        'ARB'  => { address: '0x912CE59144191C1204E64559FE8253a0e49E6548', decimals: 18, coingecko_id: 'arbitrum' },
        'MAG'  => { address: '0x777777cf1046e68e36E1aA2E0E07105eDDD1f08E', decimals: 18, coingecko_id: 'magnum' }
      }
    }.freeze

    # EVM chain explorer API endpoints for balance queries
    EVM_EXPLORER_APIS = {
      ethereum:  { base: 'https://api.etherscan.io/api',     key_env: 'ETHERSCAN_API_KEY' },
      bsc:       { base: 'https://api.bscscan.com/api',      key_env: 'BSCSCAN_API_KEY' },
      polygon:   { base: 'https://api.polygonscan.com/api',  key_env: 'POLYGONSCAN_API_KEY' },
      arbitrum:  { base: 'https://api.arbiscan.io/api',      key_env: 'ARBISCAN_API_KEY' },
      optimism:  { base: 'https://api-optimistic.etherscan.io/api', key_env: 'OPTIMISTIC_ETHERSCAN_API_KEY' },
      avalanche: { base: 'https://api.snowtrace.io/api',     key_env: 'SNOWTRACE_API_KEY' }
    }.freeze

    # ---------------------------------------------------------------------
    # Instance state
    # ---------------------------------------------------------------------
    def initialize(logger: nil, cache_ttl_sec: DEFAULT_CACHE_TTL_SEC)
      super() # MonitorMixin initialization
      @logger = logger || Logger.new($stdout)
      @cache = {}
      @cache_ttl_sec = cache_ttl_sec
      @request_timestamps = []
      @http_client = build_http_client
    end

    # ---------------------------------------------------------------------
    # Public API
    # ---------------------------------------------------------------------
    # Returns the USD price for a native chain token or any CoinGecko identifier.
    # Symbol can be a symbol (e.g. 'eth') or a full CoinGecko id (e.g. 'ethereum').
    def price(symbol)
      key = symbol.to_s.downcase
      cached = fetch_from_cache("price:#{key}")
      return cached if cached

      begin
        uri = BASE_COINGECKO_URI + "/simple/price?ids=#{CGI.escape(key)}&vs_currencies=usd"
        json = fetch_json(uri)
        if json[key] && json[key]['usd']
          bd_price = BigDecimal(json[key]['usd'].to_s)
          store_in_cache("price:#{key}", bd_price)
          bd_price
        else
          fallback_or_raise(key)
        end
      rescue StandardError => e
        @logger.warn "CoinGecko request failed for #{key}: #{e.message}. Using fallback."
        fallback_or_raise(key)
      end
    end

    # Returns the USD price for a known token on a specific chain.
    # token_symbol must exist in KNOWN_TOKENS[chain].
    def token_price(chain, token_symbol)
      chain_key = chain.to_sym
      raise ArgumentError, "Unsupported chain #{chain}" unless SUPPORTED_CHAINS.include?(chain_key)

      token_info = KNOWN_TOKENS.dig(chain_key, token_symbol.to_s.upcase)
      raise ArgumentError, "Unknown token #{token_symbol} on #{chain}" unless token_info

      coingecko_id = token_info[:coingecko_id]
      price(coingecko_id)
    end

    # Simple exchange rate between two symbols (both must resolve via #price).
    def exchange_rate(base_symbol, quote_symbol)
      base_price = price(base_symbol)
      quote_price = price(quote_symbol)
      raise CalculationError, "Zero price for quote #{quote_symbol}" if quote_price.zero?

      (base_price / quote_price).to_f
    end

    # Retrieves the native balance for an address on a given chain.
    def native_balance(address, chain)
      validate_address!(address, chain)
      chain_key = chain.to_sym
      raise ArgumentError, "Unsupported chain #{chain}" unless SUPPORTED_CHAINS.include?(chain_key)

      cache_key = "balance:native:#{chain_key}:#{address.downcase}"
      cached = fetch_from_cache(cache_key)
      return cached if cached

      balance = case chain_key
                when :ethereum, :bsc, :polygon, :arbitrum, :optimism, :avalanche
                  fetch_evm_native_balance(address, chain_key)
                when :solana
                  fetch_solana_native_balance(address)
                end

      store_in_cache(cache_key, balance)
      balance
    end

    # Retrieves ERC-20 / SPL token balance for an address on a given chain.
    def token_balance(address, chain, token_symbol)
      validate_address!(address, chain)
      chain_key = chain.to_sym
      raise ArgumentError, "Unsupported chain #{chain}" unless SUPPORTED_CHAINS.include?(chain_key)

      token_info = KNOWN_TOKENS.dig(chain_key, token_symbol.to_s.upcase)
      raise ArgumentError, "Unknown token #{token_symbol} on #{chain}" unless token_info

      cache_key = "balance:token:#{chain_key}:#{token_symbol.upcase}:#{address.downcase}"
      cached = fetch_from_cache(cache_key)
      return cached if cached

      balance = case chain_key
                when :ethereum, :bsc, :polygon, :arbitrum, :optimism, :avalanche
                  fetch_evm_token_balance(address, chain_key, token_info)
                when :solana
                  fetch_solana_token_balance(address, token_info)
                end

      store_in_cache(cache_key, balance)
      balance
    end

    # Returns a complete portfolio snapshot for an address across all supported chains.
    def portfolio(address)
      validate_address!(address, :ethereum) # Basic format validation
      
      result = {}
      SUPPORTED_CHAINS.each do |chain|
        begin
          native = native_balance(address, chain)
          tokens = {}
          KNOWN_TOKENS[chain]&.each_key do |token_symbol|
            tokens[token_symbol] = token_balance(address, chain, token_symbol)
          rescue StandardError => e
            @logger.debug "Token balance fetch failed for #{token_symbol} on #{chain}: #{e.message}"
            tokens[token_symbol] = BigDecimal('0')
          end
          
          result[chain] = {
            native: native,
            tokens: tokens,
            usd_value: calculate_usd_value(chain, native, tokens)
          }
        rescue StandardError => e
          @logger.warn "Portfolio fetch failed for #{chain}: #{e.message}"
          result[chain] = { native: BigDecimal('0'), tokens: {}, usd_value: BigDecimal('0'), error: e.message }
        end
      end
      result
    end

    # Estimates gas fee in native token for a simple transfer on the given chain.
    def estimate_gas(chain, complexity: :simple)
      chain_key = chain.to_sym
      raise ArgumentError, "Unsupported chain #{chain}" unless SUPPORTED_CHAINS.include?(chain_key)

      case chain_key
      when :ethereum
        base_gas = 21_000
        multiplier = complexity == :simple ? 1.0 : 1.5
        gas_price_gwei = fetch_gas_price_ethereum
        (BigDecimal(base_gas * multiplier) * BigDecimal(gas_price_gwei) / BigDecimal(10**9)).round(8)
      when :polygon, :arbitrum, :optimism, :bsc, :avalanche
        BigDecimal('0.001') # L2s / BSC / Avax - minimal fees
      when :solana
        BigDecimal('0.000005') # ~5000 lamports
      else
        BigDecimal('0')
      end
    rescue StandardError => e
      @logger.warn "Gas estimation failed for #{chain}: #{e.message}"
      BigDecimal('0')
    end

    # Calculates impermanent loss percentage for a two-asset LP position.
    # price_ratio = price_token_a / price_token_b (current) vs initial.
    def impermanent_loss(price_ratio_initial, price_ratio_current)
      raise CalculationError, 'Price ratios must be positive' if price_ratio_initial <= 0 || price_ratio_current <= 0
      
      ratio = BigDecimal(price_ratio_current.to_s) / BigDecimal(price_ratio_initial.to_s)
      sqrt_ratio = BigDecimal(Math.sqrt(ratio.to_f))
      il = (2 * sqrt_ratio / (1 + ratio) - 1).abs * 100
      il.round(4)
    end

    # Clears all cached data.
    def clear_cache!
      synchronize { @cache.clear }
    end

    # Returns cache statistics.
    def cache_stats
      synchronize do
        now = Time.now.to_i
        valid = @cache.count { |_, v| v[:expires_at] > now }
        expired = @cache.size - valid
        { total_entries: @cache.size, valid_entries: valid, expired_entries: expired }
      end
    end

    # ---------------------------------------------------------------------
    # Private implementation
    # ---------------------------------------------------------------------
    private

    # Builds a reusable HTTP client with connection pooling and timeouts.
    def build_http_client
      client = Net::HTTP.new(BASE_COINGECKO_URI.host, BASE_COINGECKO_URI.port)
      client.use_ssl = true
      client.open_timeout = DEFAULT_TIMEOUT_SEC
      client.read_timeout = DEFAULT_TIMEOUT_SEC
      client.write_timeout = DEFAULT_TIMEOUT_SEC
      client.max_retries = 0 # We handle retries manually
      client
    end

    # Fetches JSON from a URI with retry logic and rate limiting.
    def fetch_json(uri, attempts = MAX_RETRY_ATTEMPTS)
      enforce_rate_limit!
      
      request = Net::HTTP::Get.new(uri)
      request['Accept'] = 'application/json'
      request['User-Agent'] = 'MagnumOpus-WalletService/1.0'

      response = @http_client.request(request)
      
      case response
      when Net::HTTPSuccess
        JSON.parse(response.body)
      when Net::HTTPTooManyRequests
        raise RateLimitError, 'Rate limited by upstream API'
      else
        raise NetworkError, "HTTP #{response.code}: #{response.message}"
      end
    rescue RateLimitError, NetworkError => e
      if attempts > 1
        sleep(2 ** (MAX_RETRY_ATTEMPTS - attempts)) # Exponential backoff
        fetch_json(uri, attempts - 1)
      else
        raise
      end
    rescue JSON::ParserError => e
      raise OracleError, "Invalid JSON response: #{e.message}"
    end

    # Enforces a simple per-minute rate limit.
    def enforce_rate_limit!
      synchronize do
        now = Time.now.to_i
        @request_timestamps.reject! { |ts| ts < now - 60 }
        if @request_timestamps.size >= MAX_REQUESTS_PER_MIN
          raise RateLimitError, 'Local rate limit exceeded (30 req/min)'
        end
        @request_timestamps << now
      end
    end

    # Fetches native balance for EVM chains via explorer APIs.
    def fetch_evm_native_balance(address, chain_key)
      api_config = EVM_EXPLORER_APIS[chain_key]
      api_key = ENV[api_config[:key_env]]
      
      unless api_key
        @logger.info "#{api_config[:key_env]} omitted - returning simulated native balance for #{address} on #{chain_key}"
        return simulated_native_balance(address, chain_key)
      end

      uri = URI(api_config[:base])
      uri.query = URI.encode_www_form(
        module: 'account',
        action: 'balance',
        address: address,
        tag: 'latest',
        apikey: api_key
      )

      json = fetch_json(uri)
      raise OracleError, "Explorer error: #{json['message']}" unless json['status'] == '1'

      wei = BigDecimal(json['result'])
      decimals = chain_key == :bsc ? 18 : 18 # All EVM chains use 18 decimals for native
      wei / (10**decimals)
    rescue StandardError => e
      @logger.warn "EVM native balance fetch failed for #{chain_key}: #{e.message}. Using simulation."
      simulated_native_balance(address, chain_key)
    end

    # Fetches native SOL balance via Solana RPC.
    def fetch_solana_native_balance(address)
      rpc_url = CHAIN_METADATA[:solana][:rpc]
      uri = URI(rpc_url)
      
      payload = {
        jsonrpc: '2.0',
        id: 1,
        method: 'getBalance',
        params: [address]
      }.to_json

      request = Net::HTTP::Post.new(uri)
      request['Content-Type'] = 'application/json'
      request.body = payload

      response = @http_client.request(request)
      raise NetworkError, "HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)

      json = JSON.parse(response.body)
      raise OracleError, "RPC error: #{json['error']}" if json['error']

      lamports = BigDecimal(json.dig('result', 'value').to_s)
      lamports / BigDecimal(10**9)
    rescue StandardError => e
      @logger.warn "Solana native balance fetch failed: #{e.message}. Using simulation."
      simulated_native_balance(address, :solana)
    end

    # Fetches ERC-20 token balance for EVM chains.
    def fetch_evm_token_balance(address, chain_key, token_info)
      api_config = EVM_EXPLORER_APIS[chain_key]
      api_key = ENV[api_config[:key_env]]
      
      unless api_key
        @logger.info "#{api_config[:key_env]} omitted - returning simulated token balance for #{address} on #{chain_key}"
        return simulated_token_balance(address, chain_key, token_info)
      end

      uri = URI(api_config[:base])
      uri.query = URI.encode_www_form(
        module: 'account',
        action: 'tokenbalance',
        contractaddress: token_info[:address],
        address: address,
        tag: 'latest',
        apikey: api_key
      )

      json = fetch_json(uri)
      raise OracleError, "Explorer error: #{json['message']}" unless json['status'] == '1'

      raw = BigDecimal(json['result'])
      raw / (10**token_info[:decimals])
    rescue StandardError => e
      @logger.warn "EVM token balance fetch failed for #{chain_key}: #{e.message}. Using simulation."
      simulated_token_balance(address, chain_key, token_info)
    end

    # Fetches SPL token balance for Solana.
    def fetch_solana_token_balance(address, token_info)
      rpc_url = CHAIN_METADATA[:solana][:rpc]
      uri = URI(rpc_url)
      
      # Get token accounts by owner
      payload = {
        jsonrpc: '2.0',
        id: 1,
        method: 'getTokenAccountsByOwner',
        params: [
          address,
          { mint: token_info[:address] },
          { encoding: 'jsonParsed' }
        ]
      }.to_json

      request = Net::HTTP::Post.new(uri)
      request['Content-Type'] = 'application/json'
      request.body = payload

      response = @http_client.request(request)
      raise NetworkError, "HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)

      json = JSON.parse(response.body)
      raise OracleError, "RPC error: #{json['error']}" if json['error']

      accounts = json.dig('result', 'value') || []
      total = accounts.sum do |acc|
        BigDecimal(acc.dig('account', 'data', 'parsed', 'info', 'tokenAmount', 'amount').to_s)
      end
      total / (10**token_info[:decimals])
    rescue StandardError => e
      @logger.warn "Solana token balance fetch failed: #{e.message}. Using simulation."
      simulated_token_balance(address, :solana, token_info)
    end

    # Generates a deterministic simulated native balance for testing/demo.
    def simulated_native_balance(address, chain_key)
      seed = Digest::SHA256.hexdigest("#{address}:#{chain_key}:native")[0..15].hex
      case chain_key
      when :ethereum, :arbitrum, :optimism
        BigDecimal((seed % 10000 / 100.0).to_s) # 0-100 ETH
      when :bsc
        BigDecimal((seed % 50000 / 100.0).to_s) # 0-500 BNB
      when :polygon
        BigDecimal((seed % 1000000 / 100.0).to_s) # 0-10000 MATIC
      when :avalanche
        BigDecimal((seed % 50000 / 100.0).to_s) # 0-500 AVAX
      when :solana
        BigDecimal((seed % 20000 / 100.0).to_s) # 0-200 SOL
      else
        BigDecimal('0')
      end
    end

    # Generates a deterministic simulated token balance for testing/demo.
    def simulated_token_balance(address, chain_key, token_info)
      seed = Digest::SHA256.hexdigest("#{address}:#{chain_key}:#{token_info[:address]}")[0..15].hex
      max_balance = case token_info[:decimals]
                    when 6 then 1_000_000  # USDC/USDT
                    when 8 then 100        # WBTC
                    when 9 then 10_000     # SPL tokens
                    when 18 then 10_000    # ERC-20 18 decimals
                    else 1000
                    end
      BigDecimal((seed % max_balance / 100.0).to_s)
    end

    # Validates address format for the given chain.
    def validate_address!(address, chain)
      raise InvalidAddressError, 'Address cannot be nil or empty' if address.nil? || address.strip.empty?
      
      chain_key = chain.to_sym
      case chain_key
      when :ethereum, :bsc, :polygon, :arbitrum, :optimism, :avalanche
        unless address.match?(/0x[a-fA-F0-9]{40}/)
          raise InvalidAddressError, "Invalid EVM address format: #{address}"
        end
      when :solana
        # Base58 check - Solana addresses are 32-44 chars, base58
        unless address.match?(/[1-9A-HJ-NP-Za-km-z]{32,44}/)
          raise InvalidAddressError, "Invalid Solana address format: #{address}"
        end
      else
        raise ArgumentError, "Unsupported chain for validation: #{chain}"
      end
      true
    end

    # Calculates total USD value for a chain's holdings.
    def calculate_usd_value(chain, native_balance, token_balances)
      chain_key = chain.to_sym
      native_symbol = CHAIN_METADATA[chain_key][:native].downcase
      native_price = price(native_symbol)
      
      total = native_balance * native_price
      
      token_balances.each do |symbol, balance|
        next if balance.zero?
        token_price_usd = token_price(chain, symbol)
        total += balance * token_price_usd
      rescue StandardError => e
        @logger.debug "Price fetch failed for #{symbol} on #{chain}: #{e.message}"
      end
      
      total.round(2)
    end

    # Fetches current gas price in gwei for Ethereum.
    def fetch_gas_price_ethereum
      api_key = ENV['ETHERSCAN_API_KEY']
      return 20.0 unless api_key # Default fallback

      uri = URI('https://api.etherscan.io/api')
      uri.query = URI.encode_www_form(
        module: 'gastracker',
        action: 'gasoracle',
        apikey: api_key
      )

      json = fetch_json(uri)
      raise OracleError, "Gas oracle error: #{json['message']}" unless json['status'] == '1'

      BigDecimal(json.dig('result', 'ProposeGasPrice').to_s).to_f
    rescue StandardError => e
      @logger.warn "Gas price fetch failed: #{e.message}. Using default."
      20.0
    end

    # Cache helpers
    def fetch_from_cache(key)
      synchronize do
        entry = @cache[key]
        return nil unless entry
        return nil if Time.now.to_i > entry[:expires_at]
        entry[:value]
      end
    end

    def store_in_cache(key, value)
      synchronize do
        @cache[key] = {
          value: value,
          expires_at: Time.now.to_i + @cache_ttl_sec
        }
      end
    end

    # Returns fallback price or raises if not available.
    def fallback_or_raise(key)
      fallback = FALLBACK_RATES[key]
      return fallback if fallback
      raise OracleError, "No price data available for #{key} and no fallback configured"
    end
  end
end
