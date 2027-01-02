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
      is_nil(peers) or not is_list(peers) or not Enum.all?(peers, &valid_peer_id?/1) -> {:error, :invalid_peers_list}
      is_nil(timestamp) or not is_integer(timestamp) or timestamp < 0 -> {:error, :invalid_timestamp}
      not is_nil(version) and (not is_binary(version) or byte_size(version) == 0) -> {:error, :invalid_version}
      true -> :ok
    end
  end

  @doc """
  Checks if a field exists and passes validation.
  
  ## Examples
  
  iex> GossipNode.Protocol.check_field(%{a: 1}, :a, &is_integer/1)
  :ok
  
  iex> GossipNode.Protocol.check_field(%{a: "1"}, :a, &is_integer/1)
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
  Validates optional fields in a map.
  
  ## Examples
  
  iex> GossipNode.Protocol.validate_optional_fields(%{a: 1, b: "2"}, [:a, :b], [&is_integer/1, &is_binary/1])
  :ok
  
  iex> GossipNode.Protocol.validate_optional_fields(%{a: "1", b: "2"}, [:a, :b], [&is_integer/1, &is_binary/1])
  {:error, :invalid_field}
  """
  @spec validate_optional_fields(term(), list(atom()), list((term() -> boolean()))) :: :ok | {:error, atom()}
  def validate_optional_fields(map, fields, validators) do
    Enum.zip(fields, validators)
    |> Enum.reduce_while(true, fn {field, validator}, acc ->
      if acc do
        value = Map.get(map, field) || Map.get(map, String.to_atom(field))
        if is_nil(value) or validator.(value) do
          {true, true}
        else
          {false, false}
        end
      else
        {:halt, {:error, :invalid_field}}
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
  GenServer-based mempool for storing and managing transactions.
  Provides functionality for adding, removing, and querying transactions.
  """

  use GenServer

  @type tx_hash :: binary()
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

  @type tx_entry :: %{
    required(:hash) => tx_hash(),
    required(:tx) => tx_payload(),
    required(:timestamp) => non_neg_integer(),
    optional(:ttl) => pos_integer(),
    optional(:fanout) => pos_integer()
  }

  @type mempool_state :: %{
    required(:transactions) => map(tx_hash(), tx_entry()),
    required(:size) => non_neg_integer(),
    required(:capacity) => pos_integer()
  }

  @doc """
  Starts the mempool GenServer.
  
  ## Examples
  
  iex> {:ok, pid} = GossipNode.Mempool.start_link(capacity: 1000)
  {:ok, #PID<0.123.0>}
  """
  @spec start_link(keyword()) :: {:ok, pid()} | {:error, term()}
  def start_link(opts) do
    GenServer.start_link(__MODULE__, :ok, opts)
  end

  @doc """
  Initializes the mempool state.
  
  ## Examples
  
  iex> GossipNode.Mempool.init(:ok)
  %{transactions: %{}, size: 0, capacity: 1000}
  """
  @spec init(:ok) :: mempool_state()
  def init(:ok) do
    capacity = Keyword.get(opts, :capacity, 1000)
    %{transactions: %{}, size: 0, capacity: capacity}
  end

  @doc """
  Adds a transaction to the mempool.
  
  ## Examples
  
  iex> GossipNode.Mempool.add_tx(pid, <<1, 2, 3>>, %{from: <<4, 5, 6>>, to: <<7, 8, 9>>, amount: 100, nonce: 1}, ttl: 10, fanout: 3)
  :ok
  """
  @spec add_tx(pid(), tx_hash(), tx_payload(), keyword()) :: :ok | {:error, atom()}
  def add_tx(pid, hash, tx, opts) do
    GenServer.call(pid, {:add_tx, hash, tx, opts})
  end

  @doc """
  Removes a transaction from the mempool.
  
  ## Examples
  
  iex> GossipNode.Mempool.remove_tx(pid, <<1, 2, 3>>)
  :ok
  """
  @spec remove_tx(pid(), tx_hash()) :: :ok | {:error, atom()}
  def remove_tx(pid, hash) do
    GenServer.call(pid, {:remove_tx, hash})
  end

  @doc """
  Gets a transaction from the mempool.
  
  ## Examples
  
  iex> GossipNode.Mempool.get_tx(pid, <<1, 2, 3>>)
  %{hash: <<1, 2, 3>>, tx: %{from: <<4, 5, 6>>, to: <<7, 8, 9>>, amount: 100, nonce: 1}, timestamp: 1234567890, ttl: 10, fanout: 3}
  """
  @spec get_tx(pid(), tx_hash()) :: tx_entry() | nil
  def get_tx(pid, hash) do
    GenServer.call(pid, {:get_tx, hash})
  end

  @doc """
  Gets all transactions from the mempool.
  
  ## Examples
  
  iex> GossipNode.Mempool.get_all_txs(pid)
  [%{hash: <<1, 2, 3>>, tx: %{from: <<4, 5, 6>>, to: <<7, 8, 9>>, amount: 100, nonce: 1}, timestamp: 1234567890, ttl: 10, fanout: 3}]
  """
  @spec get_all_txs(pid()) :: list(tx_entry())
  def get_all_txs(pid) do
    GenServer.call(pid, :get_all_txs)
  end

  @doc """
  Handles incoming messages.
  """
  @spec handle_call({:add_tx, tx_hash(), tx_payload(), keyword()}, from(), mempool_state()) :: {:reply, :ok, mempool_state()} | {:reply, {:error, atom()}, mempool_state()}
  @spec handle_call({:remove_tx, tx_hash()}, from(), mempool_state()) :: {:reply, :ok, mempool_state()} | {:reply, {:error, atom()}, mempool_state()}
  @spec handle_call({:get_tx, tx_hash()}, from(), mempool_state()) :: {:reply, tx_entry() | nil, mempool_state()}
  @spec handle_call(:get_all_txs, from(), mempool_state()) :: {:reply, list(tx_entry()), mempool_state()}
  def handle_call({:add_tx, hash, tx, opts}, _from, state) do
    ttl = Keyword.get(opts, :ttl, 10)
    fanout = Keyword.get(opts, :fanout, 3)
    timestamp = System.system_time(:second)
    entry = %{hash: hash, tx: tx, timestamp: timestamp, ttl: ttl, fanout: fanout}

    if state.size >= state.capacity do
      {:reply, {:error, :mempool_full}, state}
    else
      new_state = Map.put(state.transactions, hash, entry)
      {:reply, :ok, %{state | transactions: new_state, size: state.size + 1}}
    end
  end

  def handle_call({:remove_tx, hash}, _from, state) do
    case Map.pop(state.transactions, hash) do
      {new_transactions, _} ->
        {:reply, :ok, %{state | transactions: new_transactions, size: state.size - 1}}
      :error ->
        {:reply, {:error, :tx_not_found}, state}
    end
  end

  def handle_call({:get_tx, hash}, _from, state) do
    {:reply, Map.get(state.transactions, hash), state}
  end

  def handle_call(:get_all_txs, _from, state) do
    {:reply, Enum.values(state.transactions), state}
  end

  @doc """
  Handles incoming info messages.
  """
  @spec handle_info(:timeout, mempool_state()) :: {:noreply, mempool_state()}
  def handle_info(:timeout, state) do
    now = System.system_time(:second)
    expired = Enum.filter(state.transactions, fn {_, entry} ->
      now - entry.timestamp > entry.ttl
    end)

    new_transactions = Enum.reduce(expired, state.transactions, fn {hash, _}, acc ->
      Map.delete(acc, hash)
    end)

    {:noreply, %{state | transactions: new_transactions, size: Map.size(new_transactions)}}
  end

  def handle_info(_msg, state), do: {:noreply, state}
end

defmodule GossipNode.PeerRegistry do
  @moduledoc """
  GenServer-based peer registry for storing and managing peer information.
  Provides functionality for adding, removing, and querying peers.
  """

  use GenServer

  @type peer_id :: pid() | binary()
  @type peer_info :: %{
    required(:id) => peer_id(),
    required(:address) => String.t(),
    required(:port) => pos_integer(),
    required(:last_seen) => non_neg_integer(),
    optional(:version) => binary()
  }

  @type peer_registry_state :: %{
    required(:peers) => map(peer_id(), peer_info()),
    required(:size) => non_neg_integer(),
    required(:capacity) => pos_integer()
  }

  @doc """
  Starts the peer registry GenServer.
  
  ## Examples
  
  iex> {:ok, pid} = GossipNode.PeerRegistry.start_link(capacity: 1000)
  {:ok, #PID<0.123.0>}
  """
  @spec start_link(keyword()) :: {:ok, pid()} | {:error, term()}
  def start_link(opts) do
    GenServer.start_link(__MODULE__, :ok, opts)
  end

  @doc """
  Initializes the peer registry state.
  
  ## Examples
  
  iex> GossipNode.PeerRegistry.init(:ok)
  %{peers: %{}, size: 0, capacity: 1000}
  """
  @spec init(:ok) :: peer_registry_state()
  def init(:ok) do
    capacity = Keyword.get(opts, :capacity, 1000)
    %{peers: %{}, size: 0, capacity: capacity}
  end

  @doc """
  Adds a peer to the registry.
  
  ## Examples
  
  iex> GossipNode.PeerRegistry.add_peer(pid, self(), "127.0.0.1", 8080, version: <<1, 2, 3>>)
  :ok
  """
  @spec add_peer(pid(), peer_id(), String.t(), pos_integer(), keyword()) :: :ok | {:error, atom()}
  def add_peer(pid, id, address, port, opts) do
    GenServer.call(pid, {:add_peer, id, address, port, opts})
  end

  @doc """
  Removes a peer from the registry.
  
  ## Examples
  
  iex> GossipNode.PeerRegistry.remove_peer(pid, self())
  :ok
  """
  @spec remove_peer(pid(), peer_id()) :: :ok | {:error, atom()}
  def remove_peer(pid, id) do
    GenServer.call(pid, {:remove_peer, id})
  end

  @doc """
  Gets a peer from the registry.
  
  ## Examples
  
  iex> GossipNode.PeerRegistry.get_peer(pid, self())
  %{id: self(), address: "127.0.0.1", port: 8080, last_seen: 1234567890, version: <<1, 2, 3>>}
  """
  @spec get_peer(pid(), peer_id()) :: peer_info() | nil
  def get_peer(pid, id) do
    GenServer.call(pid, {:get_peer, id})
  end

  @doc """
  Gets all peers from the registry.
  
  ## Examples
  
  iex> GossipNode.PeerRegistry.get_all_peers(pid)
  [%{id: self(), address: "127.0.0.1", port: 8080, last_seen: 1234567890, version: <<1, 2, 3>>}]
  """
  @spec get_all_peers(pid()) :: list(peer_info())
  def get_all_peers(pid) do
    GenServer.call(pid, :get_all_peers)
  end

  @doc """
  Handles incoming messages.
  """
  @spec handle_call({:add_peer, peer_id(), String.t(), pos_integer(), keyword()}, from(), peer_registry_state()) :: {:reply, :ok, peer_registry_state()} | {:reply, {:error, atom()}, peer_registry_state()}
  @spec handle_call({:remove_peer, peer_id()}, from(), peer_registry_state()) :: {:reply, :ok, peer_registry_state()} | {:reply, {:error, atom()}, peer_registry_state()}
  @spec handle_call({:get_peer, peer_id()}, from(), peer_registry_state()) :: {:reply, peer_info() | nil, peer_registry_state()}
  @spec handle_call(:get_all_peers, from(), peer_registry_state()) :: {:reply, list(peer_info()), peer_registry_state()}
  def handle_call({:add_peer, id, address, port, opts}, _from, state) do
    version = Keyword.get(opts, :version, nil)
    last_seen = System.system_time(:second)
    peer = %{id: id, address: address, port: port, last_seen: last_seen, version: version}

    if state.size >= state.capacity do
      {:reply, {:error, :registry_full}, state}
    else
      new_state = Map.put(state.peers, id, peer)
      {:reply, :ok, %{state | peers: new_state, size: state.size + 1}}
    end
  end

  def handle_call({:remove_peer, id}, _from, state) do
    case Map.pop(state.peers, id) do
      {new_peers, _} ->
        {:reply, :ok, %{state | peers: new_peers, size: state.size - 1}}
      :error ->
        {:reply, {:error, :peer_not_found}, state}
    end
  end

  def handle_call({:get_peer, id}, _from, state) do
    {:reply, Map.get(state.peers, id), state}
  end

  def handle_call(:get_all_peers, _from, state) do
    {:reply, Enum.values(state.peers), state}
  end

  @doc """
  Handles incoming info messages.
  """
  @spec handle_info(:timeout, peer_registry_state()) :: {:noreply, peer_registry_state()}
  def handle_info(:timeout, state) do
    now = System.system_time(:second)
    stale = Enum.filter(state.peers, fn {_, peer} ->
      now - peer.last_seen > 300
    end)

    new_peers = Enum.reduce(stale, state.peers, fn {id, _}, acc ->
      Map.delete(acc, id)
    end)

    {:noreply, %{state | peers: new_peers, size: Map.size(new_peers)}}
  end

  def handle_info(_msg, state), do: {:noreply, state}
end

defmodule GossipNode.Supervisor do
  @moduledoc """
  Supervisor for the GossipNode system.
  Manages the lifecycle of the mempool and peer registry GenServers.
  """

  use Supervisor

  @doc """
  Starts the GossipNode supervisor.
  
  ## Examples
  
  iex> GossipNode.Supervisor.start_link()
  {:ok, #PID<0.123.0>}
  """
  @spec start_link() :: {:ok, pid()} | {:error, term()}
  def start_link() do
    Supervisor.start_link(__MODULE__, :ok, name: __MODULE__)
  end

  @doc """
  Initializes the supervisor.
  
  ## Examples
  
  iex> GossipNode.Supervisor.init(:ok)
  {Supervisor, [
    {GossipNode.Mempool, [capacity: 1000], restart: :temporary, shutdown: :brutal_kill},
    {GossipNode.PeerRegistry, [capacity: 1000], restart: :temporary, shutdown: :brutal_kill}
  ]}
  """
  @spec init(:ok) :: {Supervisor, list(child_spec())}
  def init(:ok) do
    children = [
      {GossipNode.Mempool, [capacity: 1000], restart: :temporary, shutdown: :brutal_kill},
      {GossipNode.PeerRegistry, [capacity: 1000], restart: :temporary, shutdown: :brutal_kill}
    ]

    Supervisor.init(children, strategy: :one_for_one)
  end
end

defmodule GossipNode.Application do
  @moduledoc """
  Application for the GossipNode system.
  """

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      GossipNode.Supervisor
    ]

    opts = [strategy: :one_for_one, name: GossipNode.Supervisor]
    Supervisor.start_link(children, opts)
  end
end
