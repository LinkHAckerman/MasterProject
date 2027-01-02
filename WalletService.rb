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
  # Bridges front‑end telemetry, back‑end transaction processors, smart contracts, and
  # high‑frequency crypto computation engines with real‑time multi‑chain balances,
  # automated exchange‑rate feeds, DeFi impermanent‑loss models, gas‑estimation oracles,
  # and NFT asset‑portfolio metadata.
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

    # Fallback rates in USD when external pricing APIs are unavailable or rate‑limited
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

    # Token metadata per chain – address, decimals and CoinGecko identifier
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

      enforce_rate_limit!
      attempts = 0
      begin
        attempts += 1
        uri = BASE_COINGECKO_URI + "/simple/price?ids=#{CGI.escape(key)}&vs_currencies=usd"
        json = fetch_json(uri)
        if json[key] && json[key]['usd']
          bd_price = BigDecimal(json[key]['usd'].to_s)
          store_in_cache("price:#{key}", bd_price)
          return bd_price
        else
          raise OracleError, "Unexpected response structure for #{key}"
        end
      rescue StandardError => e
        @logger.warn "CoinGecko request failed (attempt #{attempts}) for #{key}: #{e.message}"
        retry if attempts < MAX_RETRY_ATTEMPTS
        fallback_or_raise(key)
      end
    end

    # Alias for price – more expressive when dealing with USD values.
    def price_usd(symbol)
      price(symbol)
    end

    # Returns the USD price for a known token on a specific chain.
    # token_symbol must exist in KNOWN_TOKENS[chain].
    def token_price(chain, token_symbol)
      chain_key = chain.to_sym
      unless SUPPORTED_CHAINS.include?(chain_key)
        raise ArgumentError, "Unsupported chain #{chain}"
      end

      token_info = KNOWN_TOKENS.dig(chain_key, token_symbol.to_s.upcase)
      unless token_info
        raise ArgumentError, "Unknown token #{token_symbol} on #{chain}"
      end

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
      unless SUPPORTED_CHAINS.include?(chain_key)
        raise ArgumentError, "Unsupported chain #{chain}"
      end

      cache_key = "balance:native:#{chain_key}:#{address.downcase}"
      cached = fetch_from_cache(cache_key)
      return cached if cached

      balance = case chain_key
                when :ethereum, :bsc, :polygon, :arbitrum, :optimism, :avalanche
                  evm_native_balance(address, chain_key)
                when :solana
                  solana_native_balance(address)
                else
                  raise NotImplementedError, "Native balance not implemented for #{chain}"
                end
      store_in_cache(cache_key, balance)
      balance
    end

    # Retrieves the token balance for a known token on a given chain.
    # Returns a BigDecimal representing the token amount (adjusted for decimals).
    def token_balance(address, chain, token_symbol)
      validate_address!(address, chain)
      chain_key = chain.to_sym
      unless SUPPORTED_CHAINS.include?(chain_key)
        raise ArgumentError, "Unsupported chain #{chain}"
      end

      token_info = KNOWN_TOKENS.dig(chain_key, token_symbol.to_s.upcase)
      raise ArgumentError, "Unknown token #{token_symbol} on #{chain}" unless token_info

      cache_key = "balance:token:#{chain_key}:#{token_symbol.upcase}:#{address.downcase}"
      cached = fetch_from_cache(cache_key)
      return cached if cached

      raw_balance = case chain_key
                    when :ethereum, :bsc, :polygon, :arbitrum, :optimism, :avalanche
                      evm_token_balance(address, token_info[:address], chain_key)
                    when :solana
                      solana_token_balance(address, token_info[:address])
                    else
                      raise NotImplementedError, "Token balance not implemented for #{chain}"
                    end
      # Adjust for token decimals
      decimals = token_info[:decimals]
      adjusted = (BigDecimal(raw_balance.to_s) / (10 ** decimals))
      store_in_cache(cache_key, adjusted)
      adjusted
    end

    # Convenience method returning a hash with native and known token balances.
    def all_balances(address, chain)
      native = native_balance(address, chain)
      tokens = {}
      KNOWN_TOKENS[chain.to_sym]&.each_key do |sym|
        begin
          tokens[sym] = token_balance(address, chain, sym)
        rescue StandardError => e
          @logger.warn "Failed to fetch token #{sym} balance on #{chain}: #{e.message}"
        end
      end
      { native: native, tokens: tokens }
    end

    # ---------------------------------------------------------------------
    # Private helpers
    # ---------------------------------------------------------------------
    private

    def fetch_json(uri)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = (uri.scheme == 'https')
      http.read_timeout = DEFAULT_TIMEOUT_SEC
      request = Net::HTTP::Get.new(uri)
      response = http.request(request)
      raise NetworkError, "HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)
      JSON.parse(response.body)
    rescue JSON::ParserError => e
      raise NetworkError, "Invalid JSON response: #{e.message}"
    rescue StandardError => e
      raise NetworkError, e.message
    end

    def enforce_rate_limit!
      now = Time.now
      @request_timestamps.reject! { |t| now - t > 60 }
      if @request_timestamps.size >= MAX_REQUESTS_PER_MIN
        raise RateLimitError, "Exceeded #{MAX_REQUESTS_PER_MIN} requests per minute"
      end
      @request_timestamps << now
    end

    def fetch_from_cache(key)
      entry = @cache[key]
      return nil unless entry
      if Time.now - entry[:timestamp] < @cache_ttl_sec
        entry[:value]
      else
        @cache.delete(key)
        nil
      end
    end

    def store_in_cache(key, value)
      @cache[key] = { value: value, timestamp: Time.now }
    end

    def fallback_or_raise(key)
      if FALLBACK_RATES.key?(key)
        @logger.info "Falling back to static rate for #{key}"
        FALLBACK_RATES[key]
      else
        raise OracleError, "No fallback rate for #{key}"
      end
    end

    def validate_address!(address, chain)
      chain_key = chain.to_sym
      case chain_key
      when :ethereum, :bsc, :polygon, :arbitrum, :optimism, :avalanche
        unless address =~ /\\A0x[0-9a-fA-F]{40}\\\z/
          raise InvalidAddressError, "Invalid EVM address #{address}"
        end
      when :solana
        # Simple base58 length check (44‑45 chars typical). Full validation would require a library.
        unless address =~ /\[1-9A-HJ-NP-Za-km-z]{43,44}\/
          raise InvalidAddressError, "Invalid Solana address #{address}"
        end
      else
        raise ArgumentError, "Unsupported chain for address validation: #{chain}"
      end
    end

    def evm_native_balance(address, chain_key)
      api = EVM_EXPLORER_APIS[chain_key]
      raise ConfigurationError, "Explorer API not configured for #{chain_key}" unless api
      api_key = ENV[api[:key_env]]
      raise ConfigurationError, "Missing API key env #{api[:key_env]}" unless api_key

      uri = URI(api[:base])
      uri.query = URI.encode_www_form(
        module: 'account',
        action: 'balance',
        address: address,
        tag: 'latest',
        apikey: api_key
      )
      json = fetch_json(uri)
      if json['status'] == '1' && json['result']
        # Result is in wei (or smallest unit). Convert to decimal based on native token decimals (18 for ETH/BNB etc.)
        raw = BigDecimal(json['result'])
        decimals = 18
        (raw / (10 ** decimals)).to_f
      else
        raise NetworkError, "Etherscan error: #{json['message']}"
      end
    end

    def solana_native_balance(address)
      rpc = CHAIN_METADATA[:solana][:rpc]
      payload = {
        jsonrpc: '2.0',
        id: 1,
        method: 'getBalance',
        params: [address]
      }
      uri = URI(rpc)
      response = Net::HTTP.post(uri, payload.to_json, 'Content-Type' => 'application/json')
      raise NetworkError, "Solana RPC error #{response.code}" unless response.is_a?(Net::HTTPSuccess)
      body = JSON.parse(response.body)
      lamports = body['result']['value']
      # 1 SOL = 1_000_000_000 lamports
      (BigDecimal(lamports.to_s) / 1_000_000_000).to_f
    rescue StandardError => e
      raise NetworkError, e.message
    end

    def evm_token_balance(address, contract_address, chain_key)
      api = EVM_EXPLORER_APIS[chain_key]
      raise ConfigurationError, "Explorer API not configured for #{chain_key}" unless api
      api_key = ENV[api[:key_env]]
      raise ConfigurationError, "Missing API key env #{api[:key_env]}" unless api_key

      uri = URI(api[:base])
      uri.query = URI.encode_www_form(
        module: 'account',
        action: 'tokenbalance',
        contractaddress: contract_address,
        address: address,
        tag: 'latest',
        apikey: api_key
      )
      json = fetch_json(uri)
      if json['status'] == '1' && json['result']
        json['result']
      else
        raise NetworkError, "Etherscan token balance error: #{json['message']}"
      end
    end

    def solana_token_balance(owner_address, mint_address)
      rpc = CHAIN_METADATA[:solana][:rpc]
      payload = {
        jsonrpc: '2.0',
        id: 1,
        method: 'getTokenAccountsByOwner',
        params: [
          owner_address,
          { mint: mint_address },
          { encoding: 'jsonParsed' }
        ]
      }
      uri = URI(rpc)
      response = Net::HTTP.post(uri, payload.to_json, 'Content-Type' => 'application/json')
      raise NetworkError, "Solana RPC token error #{response.code}" unless response.is_a?(Net::HTTPSuccess)
      body = JSON.parse(response.body)
      accounts = body['result']['value']
      total = accounts.reduce(0) do |sum, acct|
        amount_str = acct.dig('account', 'data', 'parsed', 'info', 'tokenAmount', 'amount')
        sum + amount_str.to_i
      end
      total
    rescue StandardError => e
      raise NetworkError, e.message
    end
  end
end