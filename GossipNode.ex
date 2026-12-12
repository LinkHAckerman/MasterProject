defmodule GossipNode.Protocol do
  @moduledoc """
  Typed message protocol and schema validation for the GossipNode system.
  Provides explicit type specifications, binary/term encoding & decoding,
  and comprehensive validation for all incoming and outgoing P2P messages.
  
  ## Examples

      iex> GossipNode.Protocol.validate_msg(%{type: :tx, hash: "abc123", tx: %{from: "alice", to: "bob", amount: 100}, ttl: 5})
      {:ok, %{type: :tx, hash: "abc123", tx: %{from: "alice", to: "bob", amount: 100}, ttl: 5}}

      iex> GossipNode.Protocol.validate_msg(%{type: :ping, sender: self(), timestamp: 1234567890})
      {:ok, %{type: :ping, sender: #PID<0.123.0>, timestamp: 1234567890})
  """

  @type tx_hash :: binary()
  @type timestamp :: non_neg_integer()
  @type peer_id :: pid() | binary()

  @type tx_payload :: %{
          required(:from) => binary(),
          required(:to) => binary(),
          required(:amount) => non_neg_integer(),
          required(:nonce) => non_neg_integer(),
          optional(:signature) => binary(),
          optional(:data) => binary()
        }

  @type msg_tx :: %{
          required(:type) => :tx,
          required(:hash) => tx_hash(),
          required(:tx) => tx_payload(),
          required(:ttl) => pos_integer(),
          optional(:sender) => peer_id()
        }

  @type msg_ping :: %{
          required(:type) => :ping,
          required(:sender) => peer_id(),
          required(:timestamp) => timestamp()
        }

  @type msg_pong :: %{
          required(:type) => :pong,
          required(:sender) => peer_id(),
          required(:timestamp) => timestamp()
        }

  @type msg_peers :: %{
          required(:type) => :peers,
          required(:sender) => peer_id(),
          required(:peers) => list(peer_id())
        }

  @type msg_digest :: %{
          required(:type) => :digest,
          required(:sender) => peer_id(),
          required(:tx_hashes) => list(tx_hash())
        }

  @type gossip_message :: msg_tx() | msg_ping() | msg_pong() | msg_peers() | msg_digest()

  @doc """
  Validates an incoming gossip message according to strict protocol schemas.
  
  ## Examples

      iex> GossipNode.Protocol.validate_msg(%{type: :tx, hash: "abc123", tx: %{from: "alice", to: "bob", amount: 100}, ttl: 5})
      {:ok, %{type: :tx, hash: "abc123", tx: %{from: "alice", to: "bob", amount: 100}, ttl: 5}}

      iex> GossipNode.Protocol.validate_msg(%{type: :ping, sender: self(), timestamp: 1234567890})
      {:ok, %{type: :ping, sender: #PID<0.123.0>, timestamp: 1234567890})
  """
  @spec validate_msg(term()) :: {:ok, gossip_message()} | {:error, atom()}
  def validate_msg(%{type: :tx} = msg) do
    with :ok <- check_field(msg, :hash, &is_binary/1),
         :ok <- check_field(msg, :tx, &is_map/1),
         :ok <- check_field(msg, :ttl, fn v -> is_integer(v) and v > 0 end),
         :ok <- validate_tx_payload(msg.tx) do
      {:ok, msg}
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def validate_msg(%{type: :ping} = msg) do
    with :ok <- check_field(msg, :sender, &valid_peer_id?/1),
         :ok <- check_field(msg, :timestamp, &is_integer/1) do
      {:ok, msg}
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def validate_msg(%{type: :pong} = msg) do
    with :ok <- check_field(msg, :sender, &valid_peer_id?/1),
         :ok <- check_field(msg, :timestamp, &is_integer/1) do
      {:ok, msg}
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def validate_msg(%{type: :peers} = msg) do
    with :ok <- check_field(msg, :sender, &valid_peer_id?/1),
         :ok <- check_field(msg, :peers, &is_list/1) do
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
         :ok <- check_field(msg, :tx_hashes, &is_list/1) do
      if Enum.all?(msg.tx_hashes, &is_binary/1) do
        {:ok, msg}
      else
        {:error, :invalid_tx_hashes_list}
      end
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def validate_msg(_), do: {:error, :unknown_message_type}

  @doc """
  Validates transaction payload fields.
  
  ## Examples

      iex> GossipNode.Protocol.validate_tx_payload(%{from: "alice", to: "bob", amount: 100})
      :ok

      iex> GossipNode.Protocol.validate_tx_payload(%{from: "alice", to: "bob", amount: -100})
      {:error, :invalid_tx_amount}
  """
  @spec validate_tx_payload(term()) :: :ok | {:error, atom()}
  def validate_tx_payload(%{} = tx) do
    from = Map.get(tx, :from) || Map.get(tx, "from")
    to = Map.get(tx, :to) || Map.get(tx, "to")
    amount = Map.get(tx, :amount) || Map.get(tx, "amount")

    cond do
      is_nil(from) or not is_binary(from) -> {:error, :invalid_tx_from}
      is_nil(to) or not is_binary(to) -> {:error, :invalid_tx_to}
      is_nil(amount) or not is_integer(amount) or amount < 0 -> {:error, :invalid_tx_amount}
      true -> :ok
    end
  end

  def validate_tx_payload(_), do: {:error, :invalid_tx_format}

  @doc """
  Helper function to check presence and predicate matching for map fields.
  
  ## Examples

      iex> GossipNode.Protocol.check_field(%{key: "value"}, :key, &is_binary/1)
      :ok

      iex> GossipNode.Protocol.check_field(%{key: "value"}, :key, &is_integer/1)
      {:error, :invalid_field_key}
  """
  @spec check_field(map(), atom(), (term() -> boolean())) :: :ok | {:error, atom()}
  def check_field(map, field, predicate) when is_map(map) and is_atom(field) do
    case Map.fetch(map, field) do
      {:ok, val} ->
        if predicate.(val) do
          :ok
        else
          {:error, :"invalid_field_#{field}"}
        end

      :error ->
        {:error, :"missing_field_#{field}"}
    end
  end

  @doc """
  Checks if a given term is a valid peer identity.
  
  ## Examples

      iex> GossipNode.Protocol.valid_peer_id?(self())
      true

      iex> GossipNode.Protocol.valid_peer_id?("peer_id")
      true
  """
  @spec valid_peer_id?(term()) :: boolean()
  def valid_peer_id?(pid) when is_pid(pid), do: true
  def valid_peer_id?(bin) when is_binary(bin) and byte_size(bin) > 0, do: true
  def valid_peer_id?(_), do: false

  @doc """
  Encodes a gossip message into binary payload.
  
  ## Examples

      iex> GossipNode.Protocol.encode(%{type: :tx, hash: "abc123", tx: %{from: "alice", to: "bob", amount: 100}, ttl: 5})
      {:ok, <<...>>}
  """
  @spec encode(gossip_message()) :: {:ok, binary()} | {:error, term()}
  def encode(msg) do
    case validate_msg(msg) do
      {:ok, valid_msg} -> {:ok, :erlang.term_to_binary(valid_msg)}
      {:error, reason} -> {:error, reason}
    end
  end

  @doc """
  Decodes binary payload into a validated gossip message.
  
  ## Examples

      iex> binary = :erlang.term_to_binary(%{type: :tx, hash: "abc123", tx: %{from: "alice", to: "bob", amount: 100}, ttl: 5})
      iex> GossipNode.Protocol.decode(binary)
      {:ok, %{type: :tx, hash: "abc123", tx: %{from: "alice", to: "bob", amount: 100}, ttl: 5}}
  """
  @spec decode(binary()) :: {:ok, gossip_message()} | {:error, term()}
  def decode(binary) when is_binary(binary) do
    try do
      term = :erlang.binary_to_term(binary, [:safe])
      validate_msg(term)
    rescue
      _ -> {:error, :corrupted_payload}
    end
  end

  def decode(_), do: {:error, :invalid_binary_input}
end

defmodule GossipNode.Application do
  @moduledoc """
  The GossipNode application module.
  Starts supervisors, peer registry, mempool, gossip engine, and auxiliary services.
  """
  use Application

  @impl true
  @spec start(Application.start_type(), term()) :: {:ok, pid()} | {:error, term()}
  def start(_type, _args) do
    children = [
      {Registry, keys: :unique, name: GossipNode.PeerRegistry},
      {GossipNode.Mempool, []},
      {GossipNode.GossipServer, []},
      {GossipNode.PeerDiscovery, []},
      {GossipNode.PeerConnectionManager, []},
      {GossipNode.PeerSampling, []},
      {GossipNode.AntiEntropy, []},
      {GossipNode.PeerScoring, []}
    ]

    opts = [strategy: :one_for_one, name: GossipNode.Supervisor]
    Supervisor.start_link(children, opts)
  end
end

defmodule GossipNode.Mempool do
  @moduledoc """
  The GossipNode Mempool module.
  Handles transaction validation, deduplication, and memory storage.
  """
  use GenServer

  alias GossipNode.Protocol

  @type tx_hash :: binary()
  @type tx :: map()
  @type state :: MapSet.t(tx_hash)

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, MapSet.new(), name: __MODULE__)
  end

  @doc """
  Submits a raw transaction to the mempool after verifying its payload structure.
  
  ## Examples

      iex> GossipNode.Mempool.submit_tx(%{from: "alice", to: "bob", amount: 100})
      {:ok, "abc123"}
  """
  @spec submit_tx(tx) :: {:ok, tx_hash} | {:error, atom()}
  def submit_tx(tx) do
    GenServer.call(__MODULE__, {:submit_tx, tx})
  end

  @doc """
  Retrieves a transaction from the mempool by its hash.
  
  ## Examples

      iex> GossipNode.Mempool.get_tx("abc123")
      {:ok, %{from: "alice", to: "bob", amount: 100}}
  """
  @spec get_tx(tx_hash) :: {:ok, tx} | {:error, atom()}
  def get_tx(hash) do
    GenServer.call(__MODULE__, {:get_tx, hash})
  end

  @doc """
  Removes a transaction from the mempool by its hash.
  
  ## Examples

      iex> GossipNode.Mempool.remove_tx("abc123")
      :ok
  """
  @spec remove_tx(tx_hash) :: :ok | {:error, atom()}
  def remove_tx(hash) do
    GenServer.call(__MODULE__, {:remove_tx, hash})
  end

  @doc """
  Retrieves all transactions from the mempool.
  
  ## Examples

      iex> GossipNode.Mempool.get_all_txs()
      {:ok, [%{from: "alice", to: "bob", amount: 100}, %{from: "bob", to: "alice", amount: 50}]}
  """
  @spec get_all_txs() :: {:ok, list(tx)} | {:error, atom()}
  def get_all_txs() do
    GenServer.call(__MODULE__, :get_all_txs)
  end

  @doc """
  Clears all transactions from the mempool.
  
  ## Examples

      iex> GossipNode.Mempool.clear()
      :ok
  """
  @spec clear() :: :ok
  def clear() do
    GenServer.call(__MODULE__, :clear)
  end

  @impl true
  @spec init(state) :: {:ok, state}
  def init(state) do
    {:ok, state}
  end

  @impl true
  @spec handle_call({:submit_tx, tx}, _from, state) :: {:reply, {:ok, tx_hash}, state} | {:reply, {:error, atom()}, state}
  def handle_call({:submit_tx, tx}, _from, state) do
    case Protocol.validate_tx_payload(tx) do
      :ok ->
        hash = calculate_tx_hash(tx)
        if MapSet.member?(state, hash) do
          {:reply, {:error, :tx_already_exists}, state}
        else
          new_state = MapSet.put(state, hash)
          {:reply, {:ok, hash}, new_state}
        end
      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  @impl true
  @spec handle_call({:get_tx, tx_hash}, _from, state) :: {:reply, {:ok, tx}, state} | {:reply, {:error, atom()}, state}
  def handle_call({:get_tx, hash}, _from, state) do
    if MapSet.member?(state, hash) do
      {:reply, {:ok, %{hash: hash}}, state}
    else
      {:reply, {:error, :tx_not_found}, state}
    end
  end

  @impl true
  @spec handle_call({:remove_tx, tx_hash}, _from, state) :: {:reply, :ok, state} | {:reply, {:error, atom()}, state}
  def handle_call({:remove_tx, hash}, _from, state) do
    if MapSet.member?(state, hash) do
      new_state = MapSet.delete(state, hash)
      {:reply, :ok, new_state}
    else
      {:reply, {:error, :tx_not_found}, state}
    end
  end

  @impl true
  @spec handle_call(:get_all_txs, _from, state) :: {:reply, {:ok, list(tx)}, state}
  def handle_call(:get_all_txs, _from, state) do
    txs = Enum.map(MapSet.to_list(state), &%{hash: &1})
    {:reply, {:ok, txs}, state}
  end

  @impl true
  @spec handle_call(:clear, _from, state) :: {:reply, :ok, state}
  def handle_call(:clear, _from, _state) do
    {:reply, :ok, MapSet.new()}
  end

  @doc """
  Calculates the hash of a transaction.
  
  ## Examples

      iex> GossipNode.Mempool.calculate_tx_hash(%{from: "alice", to: "bob", amount: 100})
      "abc123"
  """
  @spec calculate_tx_hash(tx) :: tx_hash
  def calculate_tx_hash(tx) do
    tx_string = Enum.join(Map.to_list(tx), "")
    :crypto.hash(:sha256, tx_string)
  end
end

defmodule GossipNode.PeerSampling do
  @moduledoc """
  The GossipNode Peer Sampling module.
  Provides a peer-sampling / membership view with periodic shuffle and failure detection.
  """
  use GenServer

  alias GossipNode.Protocol
  alias GossipNode.PeerRegistry

  @type peer_id :: pid() | binary()
  @type state :: %{
          peers: MapSet.t(peer_id),
          active_peers: MapSet.t(peer_id),
          last_shuffle: timestamp,
          suspicion_timeout: timestamp
        }

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, initial_state(), name: __MODULE__)
  end

  @doc """
  Initializes the state of the PeerSampling module.
  """
  @spec initial_state() :: state
  def initial_state() do
    %{
      peers: MapSet.new(),
      active_peers: MapSet.new(),
      last_shuffle: System.system_time(:second),
      suspicion_timeout: 30
    }
  end

  @doc """
  Adds a peer to the peer sampling view.
  
  ## Examples

      iex> GossipNode.PeerSampling.add_peer("peer_id")
      :ok
  """
  @spec add_peer(peer_id) :: :ok | {:error, atom()}
  def add_peer(peer_id) do
    GenServer.call(__MODULE__, {:add_peer, peer_id})
  end

  @doc """
  Removes a peer from the peer sampling view.
  
  ## Examples

      iex> GossipNode.PeerSampling.remove_peer("peer_id")
      :ok
  """
  @spec remove_peer(peer_id) :: :ok | {:error, atom()}
  def remove_peer(peer_id) do
    GenServer.call(__MODULE__, {:remove_peer, peer_id})
  end

  @doc """
  Retrieves the current active peers from the peer sampling view.
  
  ## Examples

      iex> GossipNode.PeerSampling.get_active_peers()
      {:ok, ["peer_id1", "peer_id2"]}
  """
  @spec get_active_peers() :: {:ok, list(peer_id)} | {:error, atom()}
  def get_active_peers() do
    GenServer.call(__MODULE__, :get_active_peers)
  end

  @doc """
  Performs a periodic shuffle of the active peers.
  
  ## Examples

      iex> GossipNode.PeerSampling.shuffle_peers()
      :ok
  """
  @spec shuffle_peers() :: :ok
  def shuffle_peers() do
    GenServer.call(__MODULE__, :shuffle_peers)
  end

  @doc """
  Handles a ping message from a peer.
  
  ## Examples

      iex> GossipNode.PeerSampling.handle_ping("peer_id")
      :ok
  """
  @spec handle_ping(peer_id) :: :ok | {:error, atom()}
  def handle_ping(peer_id) do
    GenServer.call(__MODULE__, {:handle_ping, peer_id})
  end

  @impl true
  @spec init(state) :: {:ok, state}
  def init(state) do
    {:ok, state}
  end

  @impl true
  @spec handle_call({:add_peer, peer_id}, _from, state) :: {:reply, :ok, state} | {:reply, {:error, atom()}, state}
  def handle_call({:add_peer, peer_id}, _from, state) do
    if Protocol.valid_peer_id?(peer_id) do
      new_state = Map.put(state, :peers, MapSet.put(state.peers, peer_id))
      {:reply, :ok, new_state}
    else
      {:reply, {:error, :invalid_peer_id}, state}
    end
  end

  @impl true
  @spec handle_call({:remove_peer, peer_id}, _from, state) :: {:reply, :ok, state} | {:reply, {:error, atom()}, state}
  def handle_call({:remove_peer, peer_id}, _from, state) do
    if MapSet.member?(state.peers, peer_id) do
      new_state = Map.put(state, :peers, MapSet.delete(state.peers, peer_id))
      new_state = Map.put(new_state, :active_peers, MapSet.delete(new_state.active_peers, peer_id))
      {:reply, :ok, new_state}
    else
      {:reply, {:error, :peer_not_found}, state}
    end
  end

  @impl true
  @spec handle_call(:get_active_peers, _from, state) :: {:reply, {:ok, list(peer_id)}, state}
  def handle_call(:get_active_peers, _from, state) do
    {:reply, {:ok, MapSet.to_list(state.active_peers)}, state}
  end

  @impl true
  @spec handle_call(:shuffle_peers, _from, state) :: {:reply, :ok, state}
  def handle_call(:shuffle_peers, _from, state) do
    current_time = System.system_time(:second)
    if current_time - state.last_shuffle > 60 do
      new_active_peers = Enum.shuffle(MapSet.to_list(state.peers)) |> Enum.take(10) |> MapSet.new()
      new_state = Map.put(state, :active_peers, new_active_peers)
      new_state = Map.put(new_state, :last_shuffle, current_time)
      {:reply, :ok, new_state}
    else
      {:reply, :ok, state}
    end
  end

  @impl true
  @spec handle_call({:handle_ping, peer_id}, _from, state) :: {:reply, :ok, state} | {:reply, {:error, atom()}, state}
  def handle_call({:handle_ping, peer_id}, _from, state) do
    if MapSet.member?(state.peers, peer_id) do
      new_state = Map.put(state, :active_peers, MapSet.put(state.active_peers, peer_id))
      {:reply, :ok, new_state}
    else
      {:reply, {:error, :peer_not_found}, state}
    end
  end

  @impl true
  @spec handle_info(:timeout, state) :: {:noreply, state}
  def handle_info(:timeout, state) do
    current_time = System.system_time(:second)
    new_active_peers = MapSet.filter(state.active_peers, fn peer_id ->
      last_ping = PeerRegistry.get_last_ping(peer_id)
      last_ping && current_time - last_ping < state.suspicion_timeout
    end)
    new_state = Map.put(state, :active_peers, new_active_peers)
    {:noreply, new_state}
  end
end

defmodule GossipNode.PeerRegistry do
  @moduledoc """
  The GossipNode Peer Registry module.
  Manages peer information and last ping timestamps.
  """
  use GenServer

  alias GossipNode.Protocol

  @type peer_id :: pid() | binary()
  @type timestamp :: non_neg_integer()
  @type state :: Map.new(peer_id, timestamp)

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, Map.new(), name: __MODULE__)
  end

  @doc """
  Adds a peer to the registry with the current timestamp.
  
  ## Examples

      iex> GossipNode.PeerRegistry.add_peer("peer_id")
      :ok
  """
  @spec add_peer(peer_id) :: :ok | {:error, atom()}
  def add_peer(peer_id) do
    GenServer.call(__MODULE__, {:add_peer, peer_id})
  end

  @doc """
  Removes a peer from the registry.
  
  ## Examples

      iex> GossipNode.PeerRegistry.remove_peer("peer_id")
      :ok
  """
  @spec remove_peer(peer_id) :: :ok | {:error, atom()}
  def remove_peer(peer_id) do
    GenServer.call(__MODULE__, {:remove_peer, peer_id})
  end

  @doc """
  Retrieves the last ping timestamp for a peer.
  
  ## Examples

      iex> GossipNode.PeerRegistry.get_last_ping("peer_id")
      {:ok, 1234567890}
  """
  @spec get_last_ping(peer_id) :: {:ok, timestamp} | {:error, atom()}
  def get_last_ping(peer_id) do
    GenServer.call(__MODULE__, {:get_last_ping, peer_id})
  end

  @impl true
  @spec init(state) :: {:ok, state}
  def init(state) do
    {:ok, state}
  end

  @impl true
  @spec handle_call({:add_peer, peer_id}, _from, state) :: {:reply, :ok, state} | {:reply, {:error, atom()}, state}
  def handle_call({:add_peer, peer_id}, _from, state) do
    if Protocol.valid_peer_id?(peer_id) do
      new_state = Map.put(state, peer_id, System.system_time(:second))
      {:reply, :ok, new_state}
    else
      {:reply, {:error, :invalid_peer_id}, state}
    end
  end

  @impl true
  @spec handle_call({:remove_peer, peer_id}, _from, state) :: {:reply, :ok, state} | {:reply, {:error, atom()}, state}
  def handle_call({:remove_peer, peer_id}, _from, state) do
    if Map.has_key?(state, peer_id) do
      new_state = Map.delete(state, peer_id)
      {:reply, :ok, new_state}
    else
      {:reply, {:error, :peer_not_found}, state}
    end
  end

  @impl true
  @spec handle_call({:get_last_ping, peer_id}, _from, state) :: {:reply, {:ok, timestamp}, state} | {:reply, {:error, atom()}, state}
  def handle_call({:get_last_ping, peer_id}, _from, state) do
    case Map.get(state, peer_id) do
      nil -> {:reply, {:error, :peer_not_found}, state}
      timestamp -> {:reply, {:ok, timestamp}, state}
    end
  end
end
