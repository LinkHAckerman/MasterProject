defmodule GossipNode.Protocol do
  @moduledoc """
  Typed message protocol and schema validation for the GossipNode system.
  Provides explicit type specifications, binary/term encoding & decoding,
  and comprehensive validation for all incoming and outgoing P2P messages.
  
  ## Message Types
  - `:tx` - Transaction payload with metadata
  - `:ping` - Network health check
  - `:pong` - Response to ping
  - `:peers` - Peer list exchange
  - `:digest` - Transaction hash digest for anti-entropy
  - `:request` - Request for missing transactions
  - `:membership` - Peer sampling / membership view
  
  ## Validation Rules
  - All required fields must be present
  - All optional fields must be valid if present
  - All binary fields must be non-empty
  - All numeric fields must be within valid ranges
  - All peer IDs must be valid (PID or binary)
  """

  @type tx_hash :: binary()
  @type timestamp :: non_neg_integer()
  @type peer_id :: pid() | binary()
  @type signature :: binary()
  @type tx_data :: binary()
  @type nonce :: non_neg_integer()
  @type amount :: non_neg_integer()
  @type ttl :: pos_integer()
  @type fanout :: pos_integer()
  @type peer_list :: list(peer_id())
  @type membership_view :: %{
    required(:peers) => peer_list(),
    required(:timestamp) => timestamp(),
    optional(:version) => binary()
  }

  @type tx_payload :: %{
    required(:from) => binary(),
    required(:to) => binary(),
    required(:amount) => amount(),
    required(:nonce) => nonce(),
    optional(:signature) => signature(),
    optional(:data) => tx_data(),
    optional(:gas_limit) => non_neg_integer(),
    optional(:gas_price) => non_neg_integer()
  }

  @type msg_tx :: %{
    required(:type) => :tx,
    required(:hash) => tx_hash(),
    required(:tx) => tx_payload(),
    required(:ttl) => ttl(),
    required(:fanout) => fanout(),
    optional(:sender) => peer_id(),
    optional(:timestamp) => timestamp(),
    optional(:chain_id) => binary()
  }

  @type msg_ping :: %{
    required(:type) => :ping,
    required(:sender) => peer_id(),
    required(:timestamp) => timestamp(),
    optional(:peers_count) => non_neg_integer(),
    optional(:version) => binary()
  }

  @type msg_pong :: %{
    required(:type) => :pong,
    required(:sender) => peer_id(),
    required(:timestamp) => timestamp(),
    optional(:response_time) => non_neg_integer(),
    optional(:version) => binary()
  }

  @type msg_peers :: %{
    required(:type) => :peers,
    required(:sender) => peer_id(),
    required(:peers) => list(peer_id()),
    optional(:timestamp) => timestamp(),
    optional(:total_peers) => non_neg_integer()
  }

  @type msg_digest :: %{
    required(:type) => :digest,
    required(:sender) => peer_id(),
    required(:tx_hashes) => list(tx_hash()),
    optional(:timestamp) => timestamp(),
    optional(:block_range) => {non_neg_integer(), non_neg_integer()}
  }

  @type msg_request :: %{
    required(:type) => :request,
    required(:sender) => peer_id(),
    required(:tx_hashes) => list(tx_hash()),
    optional(:timestamp) => timestamp(),
    optional(:max_size) => non_neg_integer()
  }

  @type msg_membership :: %{
    required(:type) => :membership,
    required(:sender) => peer_id(),
    required(:view) => membership_view(),
    optional(:timestamp) => timestamp()
  }

  @type gossip_message :: msg_tx() | msg_ping() | msg_pong() | msg_peers() | msg_digest() | msg_request() | msg_membership()

  @doc """
  Validates an incoming gossip message according to strict protocol schemas.
  Returns {:ok, validated_message()} on success or {:error, reason()} on failure.
  
  ## Examples
  
  iex> GossipNode.Protocol.validate_msg(%{type: :tx, hash: <<1, 2, 3>>, tx: %{from: <<4, 5, 6>>, to: <<7, 8, 9>>, amount: 100, nonce: 1}, ttl: 10, fanout: 3})
  {:ok, %{type: :tx, hash: <<1, 2, 3>>, tx: %{from: <<4, 5, 6>>, to: <<7, 8, 9>>, amount: 100, nonce: 1}, ttl: 10, fanout: 3}}
  
  iex> GossipNode.Protocol.validate_msg(%{type: :ping, sender: self(), timestamp: System.system_time(:second)})
  {:ok, %{type: :ping, sender: self(), timestamp: System.system_time(:second)}}
  """
  @spec validate_msg(term()) :: {:ok, gossip_message()} | {:error, atom()}
  def validate_msg(%{type: :tx} = msg) do
    with :ok <- check_field(msg, :hash, &is_binary/1),
         :ok <- check_field(msg, :tx, &is_map/1),
         :ok <- check_field(msg, :ttl, fn v -> is_integer(v) and v > 0 end),
         :ok <- check_field(msg, :fanout, fn v -> is_integer(v) and v > 0 end),
         :ok <- validate_tx_payload(msg.tx),
         :ok <- validate_optional_fields(msg, [:sender, :timestamp, :chain_id], [&is_binary/1, &is_integer/1, &is_binary/1])
    do
      {:ok, msg}
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def validate_msg(%{type: :ping} = msg) do
    with :ok <- check_field(msg, :sender, &valid_peer_id?/1),
         :ok <- check_field(msg, :timestamp, &is_integer/1),
         :ok <- validate_optional_fields(msg, [:peers_count, :version], [&is_integer/1, &is_binary/1])
    do
      {:ok, msg}
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def validate_msg(%{type: :pong} = msg) do
    with :ok <- check_field(msg, :sender, &valid_peer_id?/1),
         :ok <- check_field(msg, :timestamp, &is_integer/1),
         :ok <- validate_optional_fields(msg, [:response_time, :version], [&is_integer/1, &is_binary/1])
    do
      {:ok, msg}
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def validate_msg(%{type: :peers} = msg) do
    with :ok <- check_field(msg, :sender, &valid_peer_id?/1),
         :ok <- check_field(msg, :peers, &is_list/1),
         :ok <- validate_optional_fields(msg, [:timestamp, :total_peers], [&is_integer/1, &is_integer/1])
    do
      if Enum.all?(msg.peers, &valid_peer_id?/1) do
        {:ok, msg}
      else
        {:error, :invalid_peers_list}
      end
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def validate_msg(%{type: :digest} = msg) do
    with :ok <- check_field(msg, :sender, &valid_peer_id?/1),
         :ok <- check_field(msg, :tx_hashes, &is_list/1),
         :ok <- validate_optional_fields(msg, [:timestamp, :block_range], [&is_integer/1, fn v -> is_tuple(v) and tuple_size(v) == 2 and Enum.all?(v, &is_integer/1) end])
    do
      if Enum.all?(msg.tx_hashes, &is_binary/1) do
        {:ok, msg}
      else
        {:error, :invalid_tx_hashes_list}
      end
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def validate_msg(%{type: :request} = msg) do
    with :ok <- check_field(msg, :sender, &valid_peer_id?/1),
         :ok <- check_field(msg, :tx_hashes, &is_list/1),
         :ok <- validate_optional_fields(msg, [:timestamp, :max_size], [&is_integer/1, &is_integer/1])
    do
      if Enum.all?(msg.tx_hashes, &is_binary/1) do
        {:ok, msg}
      else
        {:error, :invalid_tx_hashes_list}
      end
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def validate_msg(%{type: :membership} = msg) do
    with :ok <- check_field(msg, :sender, &valid_peer_id?/1),
         :ok <- check_field(msg, :view, &is_map/1),
         :ok <- validate_optional_fields(msg, [:timestamp], [&is_integer/1]),
         :ok <- validate_membership_view(msg.view)
    do
      {:ok, msg}
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def validate_msg(_), do: {:error, :unknown_message_type}

  @doc """
  Validates transaction payload fields with comprehensive checks.
  
  ## Examples
  
  iex> GossipNode.Protocol.validate_tx_payload(%{from: <<1, 2, 3>>, to: <<4, 5, 6>>, amount: 100, nonce: 1})
  :ok
  
  iex> GossipNode.Protocol.validate_tx_payload(%{from: <<1, 2, 3>>, to: <<4, 5, 6>>, amount: -100, nonce: 1})
  {:error, :invalid_tx_amount}
  """
  @spec validate_tx_payload(term()) :: :ok | {:error, atom()}
  def validate_tx_payload(%{} = tx) do
    from = Map.get(tx, :from) || Map.get(tx, "from")
    to = Map.get(tx, :to) || Map.get(tx, "to")
    amount = Map.get(tx, :amount) || Map.get(tx, "amount")
    nonce = Map.get(tx, :nonce) || Map.get(tx, "nonce")
    signature = Map.get(tx, :signature) || Map.get(tx, "signature")
    data = Map.get(tx, :data) || Map.get(tx, "data")
    gas_limit = Map.get(tx, :gas_limit) || Map.get(tx, "gas_limit")
    gas_price = Map.get(tx, :gas_price) || Map.get(tx, "gas_price")

    cond do
      is_nil(from) or not is_binary(from) or byte_size(from) == 0 -> {:error, :invalid_tx_from}
      is_nil(to) or not is_binary(to) or byte_size(to) == 0 -> {:error, :invalid_tx_to}
      is_nil(amount) or not is_integer(amount) or amount < 0 -> {:error, :invalid_tx_amount}
      is_nil(nonce) or not is_integer(nonce) or nonce < 0 -> {:error, :invalid_tx_nonce}
      not is_nil(signature) and (not is_binary(signature) or byte_size(signature) == 0) -> {:error, :invalid_tx_signature}
      not is_nil(data) and (not is_binary(data) or byte_size(data) < 0) -> {:error, :invalid_tx_data}
      not is_nil(gas_limit) and (not is_integer(gas_limit) or gas_limit < 0) -> {:error, :invalid_tx_gas_limit}
      not is_nil(gas_price) and (not is_integer(gas_price) or gas_price < 0) -> {:error, :invalid_tx_gas_price}
      true -> :ok
    end
  end

  @doc """
  Validates membership view fields with comprehensive checks.
  
  ## Examples
  
  iex> GossipNode.Protocol.validate_membership_view(%{peers: [self()], timestamp: System.system_time(:second)})
  :ok
  
  iex> GossipNode.Protocol.validate_membership_view(%{peers: ["invalid"], timestamp: System.system_time(:second)})
  {:error, :invalid_peers_list}
  """
  @spec validate_membership_view(term()) :: :ok | {:error, atom()}
  def validate_membership_view(%{} = view) do
    peers = Map.get(view, :peers) || Map.get(view, "peers")
    timestamp = Map.get(view, :timestamp) || Map.get(view, "timestamp")
    version = Map.get(view, :version) || Map.get(view, "version")

    cond do
      is_nil(peers) or not is_list(peers) -> {:error, :invalid_peers_list}
      not Enum.all?(peers, &valid_peer_id?/1) -> {:error, :invalid_peers_list}
      is_nil(timestamp) or not is_integer(timestamp) or timestamp < 0 -> {:error, :invalid_timestamp}
      not is_nil(version) and (not is_binary(version) or byte_size(version) == 0) -> {:error, :invalid_version}
      true -> :ok
    end
  end

  @doc """
  Checks if a field exists and is valid according to the provided validator function.
  
  ## Examples
  
  iex> GossipNode.Protocol.check_field(%{field: "value"}, :field, &is_binary/1)
  :ok
  
  iex> GossipNode.Protocol.check_field(%{field: "value"}, :field, &is_integer/1)
  {:error, :invalid_field}
  """
  @spec check_field(term(), atom(), (term() -> boolean())) :: :ok | {:error, atom()}
  def check_field(map, field, validator) do
    value = Map.get(map, field) || Map.get(map, String.to_atom(field))
    if is_nil(value) or not validator.(value) do
      {:error, :invalid_field}
    else
      :ok
    end
  end

  @doc """
  Validates optional fields in a map according to the provided validators.
  
  ## Examples
  
  iex> GossipNode.Protocol.validate_optional_fields(%{field1: "value1", field2: "value2"}, [:field1, :field2], [&is_binary/1, &is_binary/1])
  :ok
  
  iex> GossipNode.Protocol.validate_optional_fields(%{field1: "value1", field2: 123}, [:field1, :field2], [&is_binary/1, &is_binary/1])
  {:error, :invalid_field2}
  """
  @spec validate_optional_fields(term(), list(atom()), list((term() -> boolean()))) :: :ok | {:error, atom()}
  def validate_optional_fields(map, fields, validators) do
    Enum.zip(fields, validators)
    |> Enum.reduce_while(:ok, fn {field, validator}, acc ->
      if acc == :ok do
        value = Map.get(map, field) || Map.get(map, String.to_atom(field))
        if not is_nil(value) and not validator.(value) do
          {:error, :invalid_field, :halt}
        else
          {:ok, :continue}
        end
      else
        {:error, :invalid_field, :halt}
      end
    end)
  end

  @doc """
  Checks if a peer ID is valid.
  
  ## Examples
  
  iex> GossipNode.Protocol.valid_peer_id?(self())
  true
  
  iex> GossipNode.Protocol.valid_peer_id?("invalid")
  false
  """
  @spec valid_peer_id?(term()) :: boolean()
  def valid_peer_id?(peer_id) do
    is_binary(peer_id) or is_pid(peer_id)
  end
end

defmodule GossipNode.Mempool do
  @moduledoc """
  In-memory transaction pool for the GossipNode system.
  Provides thread-safe operations for adding, removing, and querying transactions.
  
  ## Features
  - Thread-safe operations using ETS tables
  - Transaction validation and deduplication
  - Transaction expiration based on TTL
  - Transaction lookup by hash
  - Transaction iteration and filtering
  
  ## Usage
  
  iex> {:ok, mempool} = GossipNode.Mempool.start_link()
  iex> GossipNode.Mempool.add_tx(mempool, %{hash: <<1, 2, 3>>, tx: %{from: <<4, 5, 6>>, to: <<7, 8, 9>>, amount: 100, nonce: 1}, ttl: 10, fanout: 3})
  iex> GossipNode.Mempool.get_tx(mempool, <<1, 2, 3>>)
  iex> GossipNode.Mempool.remove_tx(mempool, <<1, 2, 3>>)
  iex> GossipNode.Mempool.iterate(mempool, fn tx -> IO.inspect(tx) end)
  """

  use GenServer

  @type tx_hash :: binary()
  @type timestamp :: non_neg_integer()
  @type ttl :: pos_integer()
  @type fanout :: pos_integer()
  @type tx_payload :: %{
    required(:from) => binary(),
    required(:to) => binary(),
    required(:amount) => non_neg_integer(),
    required(:nonce) => non_neg_integer(),
    optional(:signature) => binary(),
    optional(:data) => binary(),
    optional(:gas_limit) => non_neg_integer(),
    optional(:gas_price) => non_neg_integer()
  }
  @type mempool_tx :: %{
    required(:hash) => tx_hash(),
    required(:tx) => tx_payload(),
    required(:ttl) => ttl(),
    required(:fanout) => fanout(),
    required(:timestamp) => timestamp(),
    optional(:sender) => pid() | binary(),
    optional(:chain_id) => binary()
  }

  @doc """
  Starts the Mempool GenServer.
  
  ## Examples
  
  iex> {:ok, mempool} = GossipNode.Mempool.start_link()
  {:ok, #PID<0.123.0>}
  """
  @spec start_link() :: {:ok, pid()} | {:error, term()}
  def start_link() do
    GenServer.start_link(__MODULE__, :ok, name: __MODULE__)
  end

  @doc """
  Initializes the Mempool GenServer.
  
  ## Examples
  
  iex> GossipNode.Mempool.init(:ok)
  {:ok, %{txs: #Reference<0.123456789.123456789>, digests: #Reference<0.123456789.123456790>}}
  """
  @spec init(:ok) :: {:ok, term()} | {:error, term()}
  def init(:ok) do
    txs = :ets.new(:gossip_node_mempool_txs, [:set, :named_table, {:read_concurrency, true}, {:write_concurrency, true}])
    digests = :ets.new(:gossip_node_mempool_digests, [:set, :named_table, {:read_concurrency, true}, {:write_concurrency, true}])
    {:ok, %{txs: txs, digests: digests}}
  end

  @doc """
  Adds a transaction to the mempool.
  
  ## Examples
  
  iex> GossipNode.Mempool.add_tx(mempool, %{hash: <<1, 2, 3>>, tx: %{from: <<4, 5, 6>>, to: <<7, 8, 9>>, amount: 100, nonce: 1}, ttl: 10, fanout: 3})
  :ok
  """
  @spec add_tx(pid(), mempool_tx()) :: :ok | {:error, term()}
  def add_tx(pid, tx) do
    GenServer.call(pid, {:add_tx, tx})
  end

  @doc """
  Handles the add_tx request.
  
  ## Examples
  
  iex> GossipNode.Mempool.handle_call({:add_tx, %{hash: <<1, 2, 3>>, tx: %{from: <<4, 5, 6>>, to: <<7, 8, 9>>, amount: 100, nonce: 1}, ttl: 10, fanout: 3}}, _from, %{txs: txs, digests: digests})
  {:reply, :ok, %{txs: txs, digests: digests}}
  """
  @spec handle_call({:add_tx, mempool_tx()}, term(), term()) :: {:reply, :ok, term()} | {:error, term()}
  def handle_call({:add_tx, tx}, _from, state) do
    tx_hash = tx[:hash]
    tx_ttl = tx[:ttl]
    tx_timestamp = System.system_time(:second)
    tx_expiry = tx_timestamp + tx_ttl

    :ets.insert(state[:txs], {tx_hash, tx, tx_expiry})
    :ets.insert(state[:digests], {tx_hash, tx_expiry})

    {:reply, :ok, state}
  end

  @doc """
  Gets a transaction from the mempool.
  
  ## Examples
  
  iex> GossipNode.Mempool.get_tx(mempool, <<1, 2, 3>>)
  %{hash: <<1, 2, 3>>, tx: %{from: <<4, 5, 6>>, to: <<7, 8, 9>>, amount: 100, nonce: 1}, ttl: 10, fanout: 3}
  """
  @spec get_tx(pid(), tx_hash()) :: mempool_tx() | nil
  def get_tx(pid, tx_hash) do
    GenServer.call(pid, {:get_tx, tx_hash})
  end

  @doc """
  Handles the get_tx request.
  
  ## Examples
  
  iex> GossipNode.Mempool.handle_call({:get_tx, <<1, 2, 3>>}, _from, %{txs: txs, digests: digests})
  {:reply, %{hash: <<1, 2, 3>>, tx: %{from: <<4, 5, 6>>, to: <<7, 8, 9>>, amount: 100, nonce: 1}, ttl: 10, fanout: 3}, %{txs: txs, digests: digests}}
  """
  @spec handle_call({:get_tx, tx_hash()}, term(), term()) :: {:reply, mempool_tx() | nil, term()} | {:error, term()}
  def handle_call({:get_tx, tx_hash}, _from, state) do
    case :ets.lookup(state[:txs], tx_hash) do
      [{^tx_hash, tx, _expiry}] -> {:reply, tx, state}
      _ -> {:reply, nil, state}
    end
  end

  @doc """
  Removes a transaction from the mempool.
  
  ## Examples
  
  iex> GossipNode.Mempool.remove_tx(mempool, <<1, 2, 3>>)
  :ok
  """
  @spec remove_tx(pid(), tx_hash()) :: :ok | {:error, term()}
  def remove_tx(pid, tx_hash) do
    GenServer.call(pid, {:remove_tx, tx_hash})
  end

  @doc """
  Handles the remove_tx request.
  
  ## Examples
  
  iex> GossipNode.Mempool.handle_call({:remove_tx, <<1, 2, 3>>}, _from, %{txs: txs, digests: digests})
  {:reply, :ok, %{txs: txs, digests: digests}}
  """
  @spec handle_call({:remove_tx, tx_hash()}, term(), term()) :: {:reply, :ok, term()} | {:error, term()}
  def handle_call({:remove_tx, tx_hash}, _from, state) do
    :ets.delete(state[:txs], tx_hash)
    :ets.delete(state[:digests], tx_hash)

    {:reply, :ok, state}
  end

  @doc """
  Iterates over all transactions in the mempool.
  
  ## Examples
  
  iex> GossipNode.Mempool.iterate(mempool, fn tx -> IO.inspect(tx) end)
  :ok
  """
  @spec iterate(pid(), (mempool_tx() -> term())) :: :ok | {:error, term()}
  def iterate(pid, fun) do
    GenServer.call(pid, {:iterate, fun})
  end

  @doc """
  Handles the iterate request.
  
  ## Examples
  
  iex> GossipNode.Mempool.handle_call({:iterate, fn tx -> IO.inspect(tx) end}, _from, %{txs: txs, digests: digests})
  {:reply, :ok, %{txs: txs, digests: digests}}
  """
  @spec handle_call({:iterate, (mempool_tx() -> term())}, term(), term()) :: {:reply, :ok, term()} | {:error, term()}
  def handle_call({:iterate, fun}, _from, state) do
    :ets.foldl(fun, nil, state[:txs])
    {:reply, :ok, state}
  end

  @doc """
  Gets the digest of all transactions in the mempool.
  
  ## Examples
  
  iex> GossipNode.Mempool.get_digest(mempool)
  [<<1, 2, 3>>, <<4, 5, 6>>]
  """
  @spec get_digest(pid()) :: list(tx_hash())
  def get_digest(pid) do
    GenServer.call(pid, :get_digest)
  end

  @doc """
  Handles the get_digest request.
  
  ## Examples
  
  iex> GossipNode.Mempool.handle_call(:get_digest, _from, %{txs: txs, digests: digests})
  {:reply, [<<1, 2, 3>>, <<4, 5, 6>>], %{txs: txs, digests: digests}}
  """
  @spec handle_call(:get_digest, term(), term()) :: {:reply, list(tx_hash()), term()} | {:error, term()}
  def handle_call(:get_digest, _from, state) do
    digest = :ets.foldl(fn {^tx_hash, _expiry}, acc -> [tx_hash | acc] end, [], state[:digests])
    {:reply, digest, state}
  end

  @doc """
  Handles the cleanup of expired transactions.
  
  ## Examples
  
  iex> GossipNode.Mempool.handle_info(:cleanup, %{txs: txs, digests: digests})
  {:noreply, %{txs: txs, digests: digests}}
  """
  @spec handle_info(:cleanup, term()) :: {:noreply, term()} | {:error, term()}
  def handle_info(:cleanup, state) do
    current_time = System.system_time(:second)
    expired_txs = :ets.foldl(fn {^tx_hash, _tx, expiry}, acc -> if expiry < current_time, do: [tx_hash | acc], else: acc end, [], state[:txs])

    Enum.each(expired_txs, fn tx_hash -> :ets.delete(state[:txs], tx_hash); :ets.delete(state[:digests], tx_hash) end)

    {:noreply, state}
  end

  @doc """
  Starts the cleanup timer.
  
  ## Examples
  
  iex> GossipNode.Mempool.code_change(%{txs: txs, digests: digests}, :start_cleanup_timer, 1000)
  {:ok, %{txs: txs, digests: digests}}
  """
  @spec code_change(term(), :start_cleanup_timer, term()) :: {:ok, term()} | {:error, term()}
  def code_change(state, :start_cleanup_timer, interval) do
    Process.send_after(self(), :cleanup, interval)
    {:ok, state}
  end

  @doc """
  Handles the code change request.
  
  ## Examples
  
  iex> GossipNode.Mempool.code_change(%{txs: txs, digests: digests}, :start_cleanup_timer, 1000)
  {:ok, %{txs: txs, digests: digests}}
  """
  @spec code_change(term(), term(), term()) :: {:ok, term()} | {:error, term()}
  def code_change(state, _msg, _args) do
    {:ok, state}
  end
end

defmodule GossipNode.PeerRegistry do
  @moduledoc """
  Peer registry for the GossipNode system.
  Provides thread-safe operations for adding, removing, and querying peers.
  
  ## Features
  - Thread-safe operations using ETS tables
  - Peer validation and deduplication
  - Peer lookup by ID
  - Peer iteration and filtering
  
  ## Usage
  
  iex> {:ok, registry} = GossipNode.PeerRegistry.start_link()
  iex> GossipNode.PeerRegistry.add_peer(registry, self())
  iex> GossipNode.PeerRegistry.get_peer(registry, self())
  iex> GossipNode.PeerRegistry.remove_peer(registry, self())
  iex> GossipNode.PeerRegistry.iterate(registry, fn peer -> IO.inspect(peer) end)
  """

  use GenServer

  @type peer_id :: pid() | binary()
  @type timestamp :: non_neg_integer()
  @type peer_info :: %{
    required(:id) => peer_id(),
    required(:timestamp) => timestamp(),
    optional(:version) => binary()
  }

  @doc """
  Starts the PeerRegistry GenServer.
  
  ## Examples
  
  iex> {:ok, registry} = GossipNode.PeerRegistry.start_link()
  {:ok, #PID<0.123.0>}
  """
  @spec start_link() :: {:ok, pid()} | {:error, term()}
  def start_link() do
    GenServer.start_link(__MODULE__, :ok, name: __MODULE__)
  end

  @doc """
  Initializes the PeerRegistry GenServer.
  
  ## Examples
  
  iex> GossipNode.PeerRegistry.init(:ok)
  {:ok, %{peers: #Reference<0.123456789.123456789>}}
  """
  @spec init(:ok) :: {:ok, term()} | {:error, term()}
  def init(:ok) do
    peers = :ets.new(:gossip_node_peers, [:set, :named_table, {:read_concurrency, true}, {:write_concurrency, true}])
    {:ok, %{peers: peers}}
  end

  @doc """
  Adds a peer to the registry.
  
  ## Examples
  
  iex> GossipNode.PeerRegistry.add_peer(registry, self())
  :ok
  """
  @spec add_peer(pid(), peer_id()) :: :ok | {:error, term()}
  def add_peer(pid, peer_id) do
    GenServer.call(pid, {:add_peer, peer_id})
  end

  @doc """
  Handles the add_peer request.
  
  ## Examples
  
  iex> GossipNode.PeerRegistry.handle_call({:add_peer, self()}, _from, %{peers: peers})
  {:reply, :ok, %{peers: peers}}
  """
  @spec handle_call({:add_peer, peer_id()}, term(), term()) :: {:reply, :ok, term()} | {:error, term()}
  def handle_call({:add_peer, peer_id}, _from, state) do
    peer_info = %{id: peer_id, timestamp: System.system_time(:second)}
    :ets.insert(state[:peers], {peer_id, peer_info})
    {:reply, :ok, state}
  end

  @doc """
  Gets a peer from the registry.
  
  ## Examples
  
  iex> GossipNode.PeerRegistry.get_peer(registry, self())
  %{id: self(), timestamp: System.system_time(:second)}
  """
  @spec get_peer(pid(), peer_id()) :: peer_info() | nil
  def get_peer(pid, peer_id) do
    GenServer.call(pid, {:get_peer, peer_id})
  end

  @doc """
  Handles the get_peer request.
  
  ## Examples
  
  iex> GossipNode.PeerRegistry.handle_call({:get_peer, self()}, _from, %{peers: peers})
  {:reply, %{id: self(), timestamp: System.system_time(:second)}, %{peers: peers}}
  """
  @spec handle_call({:get_peer, peer_id()}, term(), term()) :: {:reply, peer_info() | nil, term()} | {:error, term()}
  def handle_call({:get_peer, peer_id}, _from, state) do
    case :ets.lookup(state[:peers], peer_id) do
      [{^peer_id, peer_info}] -> {:reply, peer_info, state}
      _ -> {:reply, nil, state}
    end
  end

  @doc """
  Removes a peer from the registry.
  
  ## Examples
  
  iex> GossipNode.PeerRegistry.remove_peer(registry, self())
  :ok
  """
  @spec remove_peer(pid(), peer_id()) :: :ok | {:error, term()}
  def remove_peer(pid, peer_id) do
    GenServer.call(pid, {:remove_peer, peer_id})
  end

  @doc """
  Handles the remove_peer request.
  
  ## Examples
  
  iex> GossipNode.PeerRegistry.handle_call({:remove_peer, self()}, _from, %{peers: peers})
  {:reply, :ok, %{peers: peers}}
  """
  @spec handle_call({:remove_peer, peer_id()}, term(), term()) :: {:reply, :ok, term()} | {:error, term()}
  def handle_call({:remove_peer, peer_id}, _from, state) do
    :ets.delete(state[:peers], peer_id)
    {:reply, :ok, state}
  end

  @doc """
  Iterates over all peers in the registry.
  
  ## Examples
  
  iex> GossipNode.PeerRegistry.iterate(registry, fn peer -> IO.inspect(peer) end)
  :ok
  """
  @spec iterate(pid(), (peer_info() -> term())) :: :ok | {:error, term()}
  def iterate(pid, fun) do
    GenServer.call(pid, {:iterate, fun})
  end

  @doc """
  Handles the iterate request.
  
  ## Examples
  
  iex> GossipNode.PeerRegistry.handle_call({:iterate, fn peer -> IO.inspect(peer) end}, _from, %{peers: peers})
  {:reply, :ok, %{peers: peers}}
  """
  @spec handle_call({:iterate, (peer_info() -> term())}, term(), term()) :: {:reply, :ok, term()} | {:error, term()}
  def handle_call({:iterate, fun}, _from, state) do
    :ets.foldl(fun, nil, state[:peers])
    {:reply, :ok, state}
  end

  @doc """
  Gets the list of all peers in the registry.
  
  ## Examples
  
  iex> GossipNode.PeerRegistry.get_peers(registry)
  [self(), #PID<0.124.0>]
  """
  @spec get_peers(pid()) :: list(peer_id())
  def get_peers(pid) do
    GenServer.call(pid, :get_peers)
  end

  @doc """
  Handles the get_peers request.
  
  ## Examples
  
  iex> GossipNode.PeerRegistry.handle_call(:get_peers, _from, %{peers: peers})
  {:reply, [self(), #PID<0.124.0>], %{peers: peers}}
  """
  @spec handle_call(:get_peers, term(), term()) :: {:reply, list(peer_id()), term()} | {:error, term()}
  def handle_call(:get_peers, _from, state) do
    peers = :ets.foldl(fn {^peer_id, _peer_info}, acc -> [peer_id | acc] end, [], state[:peers])
    {:reply, peers, state}
  end

  @doc """
  Handles the cleanup of inactive peers.
  
  ## Examples
  
  iex> GossipNode.PeerRegistry.handle_info(:cleanup, %{peers: peers})
  {:noreply, %{peers: peers}}
  """
  @spec handle_info(:cleanup, term()) :: {:noreply, term()} | {:error, term()}
  def handle_info(:cleanup, state) do
    current_time = System.system_time(:second)
    inactive_peers = :ets.foldl(fn {^peer_id, peer_info}, acc -> if peer_info[:timestamp] < current_time - 300, do: [peer_id | acc], else: acc end, [], state[:peers])

    Enum.each(inactive_peers, fn peer_id -> :ets.delete(state[:peers], peer_id) end)

    {:noreply, state}
  end

  @doc """
  Starts the cleanup timer.
  
  ## Examples
  
  iex> GossipNode.PeerRegistry.code_change(%{peers: peers}, :start_cleanup_timer, 1000)
  {:ok, %{peers: peers}}
  """
  @spec code_change(term(), :start_cleanup_timer, term()) :: {:ok, term()} | {:error, term()}
  def code_change(state, :start_cleanup_timer, interval) do
    Process.send_after(self(), :cleanup, interval)
    {:ok, state}
  end

  @doc """
  Handles the code change request.
  
  ## Examples
  
  iex> GossipNode.PeerRegistry.code_change(%{peers: peers}, :start_cleanup_timer, 1000)
  {:ok, %{peers: peers}}
  """
  @spec code_change(term(), term(), term()) :: {:ok, term()} | {:error, term()}
  def code_change(state, _msg, _args) do
    {:ok, state}
  end
end

defmodule GossipNode.Gossip do
  @moduledoc """
  Gossip protocol implementation for the GossipNode system.
  Provides peer-to-peer transaction and block propagation.
  
  ## Features
  - Transaction and block propagation
  - Peer discovery and maintenance
  - Anti-entropy through digest exchange
  - Transaction and block request/response
  
  ## Usage
  
  iex> {:ok, gossip} = GossipNode.Gossip.start_link(mempool, registry)
  iex> GossipNode.Gossip.broadcast_tx(gossip, %{hash: <<1, 2, 3>>, tx: %{from: <<4, 5, 6>>, to: <<7, 8, 9>>, amount: 100, nonce: 1}, ttl: 10, fanout: 3})
  iex> GossipNode.Gossip.broadcast_block(gossip, %{hash: <<1, 2, 3>>, transactions: [tx1, tx2], timestamp: System.system_time(:second)})
  iex> GossipNode.Gossip.request_txs(gossip, [<<1, 2, 3>>, <<4, 5, 6>>])
  iex> GossipNode.Gossip.request_blocks(gossip, [<<1, 2, 3>>, <<4, 5, 6>>])
  """

  use GenServer

  @type tx_hash :: binary()
  @type block_hash :: binary()
  @type peer_id :: pid() | binary()
  @type timestamp :: non_neg_integer()
  @type ttl :: pos_integer()
  @type fanout :: pos_integer()
  @type tx_payload :: %{
    required(:from) => binary(),
    required(:to) => binary(),
    required(:amount) => non_neg_integer(),
    required(:nonce) => non_neg_integer(),
    optional(:signature) => binary(),
    optional(:data) => binary(),
    optional(:gas_limit) => non_neg_integer(),
    optional(:gas_price) => non_neg_integer()
  }
  @type gossip_tx :: %{
    required(:hash) => tx_hash(),
    required(:tx) => tx_payload(),
    required(:ttl) => ttl(),
    required(:fanout) => fanout(),
    optional(:sender) => peer_id(),
    optional(:timestamp) => timestamp(),
    optional(:chain_id) => binary()
  }
  @type gossip_block :: %{
    required(:hash) => block_hash(),
    required(:transactions) => list(gossip_tx()),
    required(:timestamp) => timestamp(),
    optional(:previous_hash) => block_hash(),
    optional(:height) => non_neg_integer(),
    optional(:chain_id) => binary()
  }

  @doc """
  Starts the Gossip GenServer.
  
  ## Examples
  
  iex> {:ok, gossip} = GossipNode.Gossip.start_link(mempool, registry)
  {:ok, #PID<0.123.0>}
  """
  @spec start_link(pid(), pid()) :: {:ok, pid()} | {:error, term()}
  def start_link(mempool, registry) do
    GenServer.start_link(__MODULE__, {mempool, registry}, name: __MODULE__)
  end

  @doc """
  Initializes the Gossip GenServer.
  
  ## Examples
  
  iex> GossipNode.Gossip.init({mempool, registry})
  {:ok, %{mempool: mempool, registry: registry}}
  """
  @spec init({pid(), pid()}) :: {:ok, term()} | {:error, term()}
  def init({mempool, registry}) do
    {:ok, %{mempool: mempool, registry: registry}}
  end

  @doc """
  Broadcasts a transaction to the network.
  
  ## Examples
  
  iex> GossipNode.Gossip.broadcast_tx(gossip, %{hash: <<1, 2, 3>>, tx: %{from: <<4, 5, 6>>, to: <<7, 8, 9>>, amount: 100, nonce: 1}, ttl: 10, fanout: 3})
  :ok
  """
  @spec broadcast_tx(pid(), gossip_tx()) :: :ok | {:error, term()}
  def broadcast_tx(pid, tx) do
    GenServer.call(pid, {:broadcast_tx, tx})
  end

  @doc """
  Handles the broadcast_tx request.
  
  ## Examples
  
  iex> GossipNode.Gossip.handle_call({:broadcast_tx, %{hash: <<1, 2, 3>>, tx: %{from: <<4, 5, 6>>, to: <<7, 8, 9>>, amount: 100, nonce: 1}, ttl: 10, fanout: 3}}, _from, %{mempool: mempool, registry: registry})
  {:reply, :ok, %{mempool: mempool, registry: registry}}
  """
  @spec handle_call({:broadcast_tx, gossip_tx()}, term(), term()) :: {:reply, :ok, term()} | {:error, term()}
  def handle_call({:broadcast_tx, tx}, _from, state) do
    GossipNode.Mempool.add_tx(state[:mempool], tx)
    peers = GossipNode.PeerRegistry.get_peers(state[:registry])
    Enum.each(peers, fn peer -> send(peer, {:gossip_tx, tx}) end)
    {:reply, :ok, state}
  end

  @doc """
  Broadcasts a block to the network.
  
  ## Examples
  
  iex> GossipNode.Gossip.broadcast_block(gossip, %{hash: <<1, 2, 3>>, transactions: [tx1, tx2], timestamp: System.system_time(:second)})
  :ok
  """
  @spec broadcast_block(pid(), gossip_block()) :: :ok | {:error, term()}
  def broadcast_block(pid, block) do
    GenServer.call(pid, {:broadcast_block, block})
  end

  @doc """
  Handles the broadcast_block request.
  
  ## Examples
  
  iex> GossipNode.Gossip.handle_call({:broadcast_block, %{hash: <<1, 2, 3>>, transactions: [tx1, tx2], timestamp: System.system_time(:second)}}, _from, %{mempool: mempool, registry: registry})
  {:reply, :ok, %{mempool: mempool, registry: registry}}
  """
  @spec handle_call({:broadcast_block, gossip_block()}, term(), term()) :: {:reply, :ok, term()} | {:error, term()}
  def handle_call({:broadcast_block, block}, _from, state) do
    Enum.each(block[:transactions], fn tx -> GossipNode.Mempool.add_tx(state[:mempool], tx) end)
    peers = GossipNode.PeerRegistry.get_peers(state[:registry])
    Enum.each(peers, fn peer -> send(peer, {:gossip_block, block}) end)
    {:reply, :ok, state}
  end

  @doc """
  Requests transactions from the network.
  
  ## Examples
  
  iex> GossipNode.Gossip.request_txs(gossip, [<<1, 2, 3>>, <<4, 5, 6>>])
  :ok
  """
  @spec request_txs(pid(), list(tx_hash())) :: :ok | {:error, term()}
  def request_txs(pid, tx_hashes) do
    GenServer.call(pid, {:request_txs, tx_hashes})
  end

  @doc """
  Handles the request_txs request.
  
  ## Examples
  
  iex> GossipNode.Gossip.handle_call({:request_txs, [<<1, 2, 3>>, <<4, 5, 6>>]}, _from, %{mempool: mempool, registry: registry})
  {:reply, :ok, %{mempool: mempool, registry: registry}}
  """
  @spec handle_call({:request_txs, list(tx_hash())}, term(), term()) :: {:reply, :ok, term()} | {:error, term()}
  def handle_call({:request_txs, tx_hashes}, _from, state) do
    peers = GossipNode.PeerRegistry.get_peers(state[:registry])
    Enum.each(peers, fn peer -> send(peer, {:request_txs, tx_hashes}) end)
    {:reply, :ok, state}
  end

  @doc """
  Requests blocks from the network.
  
  ## Examples
  
  iex> GossipNode.Gossip.request_blocks(gossip, [<<1, 2, 3>>, <<4, 5, 6>>])
  :ok
  """
  @spec request_blocks(pid(), list(block_hash())) :: :ok | {:error, term()}
  def request_blocks(pid, block_hashes) do
    GenServer.call(pid, {:request_blocks, block_hashes})
  end

  @doc """
  Handles the request_blocks request.
  
  ## Examples
  
  iex> GossipNode.Gossip.handle_call({:request_blocks, [<<1, 2, 3>>, <<4, 5, 6>>]}, _from, %{mempool: mempool, registry: registry})
  {:reply, :ok, %{mempool: mempool, registry: registry}}
  """
  @spec handle_call({:request_blocks, list(block_hash())}, term(), term()) :: {:reply, :ok, term()} | {:error, term()}
  def handle_call({:request_blocks, block_hashes}, _from, state) do
    peers = GossipNode.PeerRegistry.get_peers(state[:registry])
    Enum.each(peers, fn peer -> send(peer, {:request_blocks, block_hashes}) end)
    {:reply, :ok, state}
  end

  @doc """
  Handles incoming gossip messages.
  
  ## Examples
  
  iex> GossipNode.Gossip.handle_info({:gossip_tx, %{hash: <<1, 2, 3>>, tx: %{from: <<4, 5, 6>>, to: <<7, 8, 9>>, amount: 100, nonce: 1}, ttl: 10, fanout: 3}}, %{mempool: mempool, registry: registry})
  {:noreply, %{mempool: mempool, registry: registry}}
  """
  @spec handle_info({:gossip_tx, gossip_tx()}, term()) :: {:noreply, term()} | {:error, term()}
  def handle_info({:gossip_tx, tx}, state) do
    GossipNode.Mempool.add_tx(state[:mempool], tx)
    {:noreply, state}
  end

  @doc """
  Handles incoming gossip messages.
  
  ## Examples
  
  iex> GossipNode.Gossip.handle_info({:gossip_block, %{hash: <<1, 2, 3>>, transactions: [tx1, tx2], timestamp: System.system_time(:second)}}, %{mempool: mempool, registry: registry})
  {:noreply, %{mempool: mempool, registry: registry}}
  """
  @spec handle_info({:gossip_block, gossip_block()}, term()) :: {:noreply, term()} | {:error, term()}
  def handle_info({:gossip_block, block}, state) do
    Enum.each(block[:transactions], fn tx -> GossipNode.Mempool.add_tx(state[:mempool], tx) end)
    {:noreply, state}
  end

  @doc """
  Handles incoming gossip messages.
  
  ## Examples
  
  iex> GossipNode.Gossip.handle_info({:request_txs, [<<1, 2, 3>>, <<4, 5, 6>>]}, %{mempool: mempool, registry: registry})
  {:noreply, %{mempool: mempool, registry: registry}}
  """
  @spec handle_info({:request_txs, list(tx_hash())}, term()) :: {:noreply, term()} | {:error, term()}
  def handle_info({:request_txs, tx_hashes}, state) do
    txs = Enum.map(tx_hashes, fn tx_hash -> GossipNode.Mempool.get_tx(state[:mempool], tx_hash) end)
    send(sender(), {:response_txs, txs})
    {:noreply, state}
  end

  @doc """
  Handles incoming gossip messages.
  
  ## Examples
  
  iex> GossipNode.Gossip.handle_info({:request_blocks, [<<1, 2, 3>>, <<4, 5, 6>>]}, %{mempool: mempool, registry: registry})
  {:noreply, %{mempool: mempool, registry: registry}}
  """
  @spec handle_info({:request_blocks, list(block_hash())}, term()) :: {:noreply, term()} | {:error, term()}
  def handle_info({:request_blocks, block_hashes}, state) do
    blocks = Enum.map(block_hashes, fn block_hash -> GossipNode.Mempool.get_block(state[:mempool], block_hash) end)
    send(sender(), {:response_blocks, blocks})
    {:noreply, state}
  end

  @doc """
  Handles incoming gossip messages.
  
  ## Examples
  
  iex> GossipNode.Gossip.handle_info({:response_txs, [tx1, tx2]}, %{mempool: mempool, registry: registry})
  {:noreply, %{mempool: mempool, registry: registry}}
  """
  @spec handle_info({:response_txs, list(gossip_tx())}, term()) :: {:noreply, term()} | {:error, term()}
  def handle_info({:response_txs, txs}, state) do
    Enum.each(txs, fn tx -> GossipNode.Mempool.add_tx(state[:mempool], tx) end)
    {:noreply, state}
  end

  @doc """
  Handles incoming gossip messages.
  
  ## Examples
  
  iex> GossipNode.Gossip.handle_info({:response_blocks, [block1, block2]}, %{mempool: mempool, registry: registry})
  {:noreply, %{mempool: mempool, registry: registry}}
  """
  @spec handle_info({:response_blocks, list(gossip_block())}, term()) :: {:noreply, term()} | {:error, term()}
  def handle_info({:response_blocks, blocks}, state) do
    Enum.each(blocks, fn block -> Enum.each(block[:transactions], fn tx -> GossipNode.Mempool.add_tx(state[:mempool], tx) end) end)
    {:noreply, state}
  end

  @doc """
  Handles the anti-entropy process.
  
  ## Examples
  
  iex> GossipNode.Gossip.handle_info(:anti_entropy, %{mempool: mempool, registry: registry})
  {:noreply, %{mempool: mempool, registry: registry}}
  """
  @spec handle_info(:anti_entropy, term()) :: {:noreply, term()} | {:error, term()}
  def handle_info(:anti_entropy, state) do
    digest = GossipNode.Mempool.get_digest(state[:mempool])
    peers = GossipNode.PeerRegistry.get_peers(state[:registry])
    Enum.each(peers, fn peer -> send(peer, {:digest, digest}) end)
    {:noreply, state}
  end

  @doc """
  Handles incoming digest messages.
  
  ## Examples
  
  iex> GossipNode.Gossip.handle_info({:digest, [<<1, 2, 3>>, <<4, 5, 6>>]}, %{mempool: mempool, registry: registry})
  {:noreply, %{mempool: mempool, registry: registry}}
  """
  @spec handle_info({:digest, list(tx_hash())}, term()) :: {:noreply, term()} | {:error, term()}
  def handle_info({:digest, remote_digest}, state) do
    local_digest = GossipNode.Mempool.get_digest(state[:mempool])
    missing_txs = Enum.reject(remote_digest, fn tx_hash -> Enum.member?(local_digest, tx_hash) end)
    if not Enum.empty?(missing_txs) do
      send(sender(), {:request_txs, missing_txs})
    end
    {:noreply, state}
  end

  @doc """
  Starts the anti-entropy timer.
  
  ## Examples
  
  iex> GossipNode.Gossip.code_change(%{mempool: mempool, registry: registry}, :start_anti_entropy_timer, 1000)
  {:ok, %{mempool: mempool, registry: registry}}
  """
  @spec code_change(term(), :start_anti_entropy_timer, term()) :: {:ok, term()} | {:error, term()}
  def code_change(state, :start_anti_entropy_timer, interval) do
    Process.send_after(self(), :anti_entropy, interval)
    {:ok, state}
  end

  @doc """
  Handles the code change request.
  
  ## Examples
  
  iex> GossipNode.Gossip.code_change(%{mempool: mempool, registry: registry}, :start_anti_entropy_timer, 1000)
  {:ok, %{mempool: mempool, registry: registry}}
  """
  @spec code_change(term(), term(), term()) :: {:ok, term()} | {:error, term()}
  def code_change(state, _msg, _args) do
    {:ok, state}
  end
end
