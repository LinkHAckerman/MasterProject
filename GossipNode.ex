defmodule GossipNode.Protocol do
  @moduledoc """
  Typed message protocol and schema validation for the GossipNode system.
  Provides explicit type specifications, binary/term encoding & decoding,
  and comprehensive validation for all incoming and outgoing P2P messages.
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
  """
  @spec valid_peer_id?(term()) :: boolean()
  def valid_peer_id?(pid) when is_pid(pid), do: true
  def valid_peer_id?(bin) when is_binary(bin) and byte_size(bin) > 0, do: true
  def valid_peer_id?(_), do: false

  @doc """
  Encodes a gossip message into binary payload.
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
      {GossipNode.AntiEntropy, []}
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
  """
  @spec submit_tx(tx()) :: {:ok, tx_hash()} | {:error, term()}
  def submit_tx(tx) do
    case Protocol.validate_tx_payload(tx) do
      :ok -> GenServer.call(__MODULE__, {:submit_tx, tx})
      {:error, reason} -> {:error, reason}
    end
  end

  @doc """
  Retrieves all known transaction hashes from the mempool.
  """
  @spec get_txs() :: list(tx_hash())
  def get_txs do
    GenServer.call(__MODULE__, :get_txs)
  end

  @doc """
  Receives an incoming transaction broadcast hash & payload.
  """
  @spec receive_tx(tx_hash(), tx()) :: :ok | {:error, term()}
  def receive_tx(hash, tx) do
    GenServer.cast(__MODULE__, {:receive_tx, hash, tx})
  end

  @doc """
  Retrieves a transaction by its hash.
  """
  @spec get_tx(tx_hash()) :: {:ok, tx()} | {:error, :not_found}
  def get_tx(hash) do
    GenServer.call(__MODULE__, {:get_tx, hash})
  end

  @impl true
  @spec init(state()) :: {:ok, state()}
  def init(state) do
    {:ok, state}
  end

  @impl true
  def handle_call({:submit_tx, tx}, _from, state) do
    hash = tx_hash(tx)
    if MapSet.member?(state, hash) do
      {:reply, {:error, :duplicate}, state}
    else
      new_state = MapSet.put(state, hash)
      GossipNode.GossipServer.new_tx(hash, tx)
      {:reply, {:ok, hash}, new_state}
    end
  end

  def handle_call(:get_txs, _from, state) do
    {:reply, MapSet.to_list(state), state}
  end

  def handle_call({:get_tx, hash}, _from, state) do
    if MapSet.member?(state, hash) do
      {:reply, {:ok, tx}, state}
    else
      {:reply, {:error, :not_found}, state}
    end
  end

  @impl true
  def handle_cast({:receive_tx, hash, tx}, state) do
    if MapSet.member?(state, hash) do
      {:noreply, state}
    else
      new_state = MapSet.put(state, hash)
      GossipNode.GossipServer.new_tx(hash, tx)
      {:noreply, new_state}
    end
  end

  @spec tx_hash(tx()) :: tx_hash()
  defp tx_hash(tx) do
    :crypto.hash(:sha256, :erlang.term_to_binary(tx))
    |> Base.encode16(case: :lower)
  end
end

defmodule GossipNode.PeerRegistry do
  @moduledoc """
  The GossipNode PeerRegistry module.
  Manages peer discovery, connection tracking, and peer sampling.
  """
  use GenServer

  alias GossipNode.Protocol

  @type peer_id :: pid() | binary()
  @type peer_info :: %{
          required(:id) => peer_id(),
          required(:address) => String.t(),
          required(:port) => pos_integer(),
          required(:last_seen) => timestamp(),
          optional(:version) => String.t(),
          optional(:capabilities) => list(atom())
        }
  @type state :: Map.t(peer_id(), peer_info())

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, %Map{}, name: __MODULE__)
  end

  @doc """
  Registers a new peer with the registry.
  """
  @spec register_peer(peer_info()) :: :ok | {:error, term()}
  def register_peer(peer_info) do
    case Protocol.validate_peer_info(peer_info) do
      :ok -> GenServer.cast(__MODULE__, {:register_peer, peer_info})
      {:error, reason} -> {:error, reason}
    end
  end

  @doc """
  Updates the last seen timestamp for a peer.
  """
  @spec update_peer_last_seen(peer_id()) :: :ok | {:error, :peer_not_found}
  def update_peer_last_seen(peer_id) do
    GenServer.cast(__MODULE__, {:update_peer_last_seen, peer_id})
  end

  @doc """
  Retrieves all known peers from the registry.
  """
  @spec get_peers() :: list(peer_info())
  def get_peers do
    GenServer.call(__MODULE__, :get_peers)
  end

  @doc """
  Retrieves a specific peer by ID.
  """
  @spec get_peer(peer_id()) :: {:ok, peer_info()} | {:error, :peer_not_found}
  def get_peer(peer_id) do
    GenServer.call(__MODULE__, {:get_peer, peer_id})
  end

  @doc """
  Removes a peer from the registry.
  """
  @spec remove_peer(peer_id()) :: :ok | {:error, :peer_not_found}
  def remove_peer(peer_id) do
    GenServer.cast(__MODULE__, {:remove_peer, peer_id})
  end

  @impl true
  @spec init(state()) :: {:ok, state()}
  def init(state) do
    {:ok, state}
  end

  @impl true
  def handle_cast({:register_peer, peer_info}, state) do
    new_state = Map.put(state, peer_info.id, peer_info)
    {:noreply, new_state}
  end

  def handle_cast({:update_peer_last_seen, peer_id}, state) do
    case Map.get(state, peer_id) do
      nil -> {:noreply, state}
      peer_info ->
        updated_info = Map.put(peer_info, :last_seen, System.system_time(:second))
        new_state = Map.put(state, peer_id, updated_info)
        {:noreply, new_state}
    end
  end

  def handle_call(:get_peers, _from, state) do
    {:reply, Map.values(state), state}
  end

  def handle_call({:get_peer, peer_id}, _from, state) do
    case Map.get(state, peer_id) do
      nil -> {:reply, {:error, :peer_not_found}, state}
      peer_info -> {:reply, {:ok, peer_info}, state}
    end
  end

  def handle_cast({:remove_peer, peer_id}, state) do
    new_state = Map.delete(state, peer_id)
    {:noreply, new_state}
  end

  @doc """
  Validates peer information structure.
  """
  @spec validate_peer_info(term()) :: :ok | {:error, atom()}
  def validate_peer_info(%{} = peer_info) do
    with :ok <- Protocol.check_field(peer_info, :id, &Protocol.valid_peer_id?/1),
         :ok <- Protocol.check_field(peer_info, :address, &is_binary/1),
         :ok <- Protocol.check_field(peer_info, :port, fn v -> is_integer(v) and v > 0 and v < 65536 end),
         :ok <- Protocol.check_field(peer_info, :last_seen, &is_integer/1) do
      :ok
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def validate_peer_info(_), do: {:error, :invalid_peer_info_format}
end

defmodule GossipNode.GossipServer do
  @moduledoc """
  The GossipNode GossipServer module.
  Handles transaction gossip and broadcast between peers.
  """
  use GenServer

  alias GossipNode.Protocol

  @type tx_hash :: binary()
  @type tx :: map()
  @type peer_id :: pid() | binary()
  @type state :: %{
          required(:txs) => Map.t(tx_hash(), tx()),
          required(:peers) => Map.t(peer_id(), peer_id())
        }

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, %{
      txs: %Map{},
      peers: %Map{}
    }, name: __MODULE__)
  end

  @doc """
  Broadcasts a new transaction to all connected peers.
  """
  @spec new_tx(tx_hash(), tx()) :: :ok | {:error, term()}
  def new_tx(hash, tx) do
    case Protocol.validate_tx_payload(tx) do
      :ok -> GenServer.cast(__MODULE__, {:new_tx, hash, tx})
      {:error, reason} -> {:error, reason}
    end
  end

  @doc """
  Registers a new peer connection.
  """
  @spec register_peer(peer_id()) :: :ok | {:error, term()}
  def register_peer(peer_id) do
    case Protocol.valid_peer_id?(peer_id) do
      true -> GenServer.cast(__MODULE__, {:register_peer, peer_id})
      false -> {:error, :invalid_peer_id}
    end
  end

  @doc """
  Removes a peer connection.
  """
  @spec remove_peer(peer_id()) :: :ok | {:error, term()}
  def remove_peer(peer_id) do
    case Protocol.valid_peer_id?(peer_id) do
      true -> GenServer.cast(__MODULE__, {:remove_peer, peer_id})
      false -> {:error, :invalid_peer_id}
    end
  end

  @impl true
  @spec init(state()) :: {:ok, state()}
  def init(state) do
    {:ok, state}
  end

  @impl true
  def handle_cast({:new_tx, hash, tx}, state) do
    new_state = Map.put(state.txs, hash, tx)
    {:noreply, new_state}
  end

  def handle_cast({:register_peer, peer_id}, state) do
    new_state = Map.put(state.peers, peer_id, peer_id)
    {:noreply, new_state}
  end

  def handle_cast({:remove_peer, peer_id}, state) do
    new_state = Map.delete(state.peers, peer_id)
    {:noreply, new_state}
  end

  @doc """
  Broadcasts a transaction to all connected peers.
  """
  @spec broadcast_tx(tx_hash(), tx()) :: :ok | {:error, term()}
  def broadcast_tx(hash, tx) do
    peers = Map.values(state.peers)
    Enum.each(peers, fn peer_id ->
      GossipNode.PeerConnectionManager.send_tx(peer_id, hash, tx)
    end)
    :ok
  end
end

defmodule GossipNode.PeerDiscovery do
  @moduledoc """
  The GossipNode PeerDiscovery module.
  Handles peer discovery and connection initiation.
  """
  use GenServer

  alias GossipNode.Protocol

  @type peer_id :: pid() | binary()
  @type peer_info :: %{
          required(:id) => peer_id(),
          required(:address) => String.t(),
          required(:port) => pos_integer()
        }
  @type state :: %{
          required(:known_peers) => Map.t(peer_id(), peer_info()),
          required(:discovered_peers) => Map.t(peer_id(), peer_info())
        }

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, %{
      known_peers: %Map{},
      discovered_peers: %Map{}
    }, name: __MODULE__)
  end

  @doc """
  Adds a known peer to the registry.
  """
  @spec add_known_peer(peer_info()) :: :ok | {:error, term()}
  def add_known_peer(peer_info) do
    case Protocol.validate_peer_info(peer_info) do
      :ok -> GenServer.cast(__MODULE__, {:add_known_peer, peer_info})
      {:error, reason} -> {:error, reason}
    end
  end

  @doc """
  Adds a discovered peer to the registry.
  """
  @spec add_discovered_peer(peer_info()) :: :ok | {:error, term()}
  def add_discovered_peer(peer_info) do
    case Protocol.validate_peer_info(peer_info) do
      :ok -> GenServer.cast(__MODULE__, {:add_discovered_peer, peer_info})
      {:error, reason} -> {:error, reason}
    end
  end

  @doc """
  Retrieves all known peers.
  """
  @spec get_known_peers() :: list(peer_info())
  def get_known_peers do
    GenServer.call(__MODULE__, :get_known_peers)
  end

  @doc """
  Retrieves all discovered peers.
  """
  @spec get_discovered_peers() :: list(peer_info())
  def get_discovered_peers do
    GenServer.call(__MODULE__, :get_discovered_peers)
  end

  @impl true
  @spec init(state()) :: {:ok, state()}
  def init(state) do
    {:ok, state}
  end

  @impl true
  def handle_cast({:add_known_peer, peer_info}, state) do
    new_state = Map.put(state.known_peers, peer_info.id, peer_info)
    {:noreply, new_state}
  end

  def handle_cast({:add_discovered_peer, peer_info}, state) do
    new_state = Map.put(state.discovered_peers, peer_info.id, peer_info)
    {:noreply, new_state}
  end

  def handle_call(:get_known_peers, _from, state) do
    {:reply, Map.values(state.known_peers), state}
  end

  def handle_call(:get_discovered_peers, _from, state) do
    {:reply, Map.values(state.discovered_peers), state}
  end
end

defmodule GossipNode.PeerConnectionManager do
  @moduledoc """
  The GossipNode PeerConnectionManager module.
  Manages peer connections and message handling.
  """
  use GenServer

  alias GossipNode.Protocol

  @type peer_id :: pid() | binary()
  @type connection :: %{
          required(:peer_id) => peer_id(),
          required(:socket) => :gen_tcp.tcp_socket(),
          required(:last_activity) => timestamp()
        }
  @type state :: Map.t(peer_id(), connection())

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, %Map{}, name: __MODULE__)
  end

  @doc """
  Establishes a new peer connection.
  """
  @spec connect(peer_id(), String.t(), pos_integer()) :: :ok | {:error, term()}
  def connect(peer_id, address, port) do
    case Protocol.valid_peer_id?(peer_id) do
      true -> GenServer.call(__MODULE__, {:connect, peer_id, address, port})
      false -> {:error, :invalid_peer_id}
    end
  end

  @doc """
  Disconnects a peer.
  """
  @spec disconnect(peer_id()) :: :ok | {:error, term()}
  def disconnect(peer_id) do
    case Protocol.valid_peer_id?(peer_id) do
      true -> GenServer.cast(__MODULE__, {:disconnect, peer_id})
      false -> {:error, :invalid_peer_id}
    end
  end

  @doc """
  Sends a transaction to a peer.
  """
  @spec send_tx(peer_id(), tx_hash(), tx()) :: :ok | {:error, term()}
  def send_tx(peer_id, hash, tx) do
    case Protocol.validate_tx_payload(tx) do
      :ok -> GenServer.cast(__MODULE__, {:send_tx, peer_id, hash, tx})
      {:error, reason} -> {:error, reason}
    end
  end

  @impl true
  @spec init(state()) :: {:ok, state()}
  def init(state) do
    {:ok, state}
  end

  @impl true
  def handle_call({:connect, peer_id, address, port}, _from, state) do
    case :gen_tcp.connect(address, port, [:binary, packet: :line, active: false]) do
      {:ok, socket} ->
        connection = %{
          peer_id: peer_id,
          socket: socket,
          last_activity: System.system_time(:second)
        }
        new_state = Map.put(state, peer_id, connection)
        {:reply, :ok, new_state}
      {:error, reason} -> {:reply, {:error, reason}, state}
    end
  end

  def handle_cast({:disconnect, peer_id}, state) do
    case Map.get(state, peer_id) do
      nil -> {:noreply, state}
      connection ->
        :gen_tcp.close(connection.socket)
        new_state = Map.delete(state, peer_id)
        {:noreply, new_state}
    end
  end

  def handle_cast({:send_tx, peer_id, hash, tx}, state) do
    case Map.get(state, peer_id) do
      nil -> {:noreply, state}
      connection ->
        message = Protocol.encode(%{
          type: :tx,
          hash: hash,
          tx: tx,
          ttl: 5
        })
        case message do
          {:ok, binary} ->
            :gen_tcp.send(connection.socket, binary <> "\n")
            updated_connection = Map.put(connection, :last_activity, System.system_time(:second))
            new_state = Map.put(state, peer_id, updated_connection)
            {:noreply, new_state}
          {:error, reason} -> {:noreply, state}
        end
    end
  end
end

defmodule GossipNode.PeerSampling do
  @moduledoc """
  The GossipNode PeerSampling module.
  Handles peer sampling and selection for gossip propagation.
  """
  use GenServer

  alias GossipNode.Protocol

  @type peer_id :: pid() | binary()
  @type peer_info :: %{
          required(:id) => peer_id(),
          required(:address) => String.t(),
          required(:port) => pos_integer()
        }
  @type state :: %{
          required(:peers) => Map.t(peer_id(), peer_info()),
          required(:sample_size) => pos_integer()
        }

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, %{
      peers: %Map{},
      sample_size: 5
    }, name: __MODULE__)
  end

  @doc """
  Adds a peer to the sampling pool.
  """
  @spec add_peer(peer_info()) :: :ok | {:error, term()}
  def add_peer(peer_info) do
    case Protocol.validate_peer_info(peer_info) do
      :ok -> GenServer.cast(__MODULE__, {:add_peer, peer_info})
      {:error, reason} -> {:error, reason}
    end
  end

  @doc """
  Removes a peer from the sampling pool.
  """
  @spec remove_peer(peer_id()) :: :ok | {:error, term()}
  def remove_peer(peer_id) do
    case Protocol.valid_peer_id?(peer_id) do
      true -> GenServer.cast(__MODULE__, {:remove_peer, peer_id})
      false -> {:error, :invalid_peer_id}
    end
  end

  @doc """
  Samples a subset of peers for gossip propagation.
  """
  @spec sample_peers() :: list(peer_info())
  def sample_peers do
    GenServer.call(__MODULE__, :sample_peers)
  end

  @impl true
  @spec init(state()) :: {:ok, state()}
  def init(state) do
    {:ok, state}
  end

  @impl true
  def handle_cast({:add_peer, peer_info}, state) do
    new_state = Map.put(state.peers, peer_info.id, peer_info)
    {:noreply, new_state}
  end

  def handle_cast({:remove_peer, peer_id}, state) do
    new_state = Map.delete(state.peers, peer_id)
    {:noreply, new_state}
  end

  def handle_call(:sample_peers, _from, state) do
    peers = Map.values(state.peers)
    sample_size = min(state.sample_size, length(peers))
    sampled_peers = Enum.take(peers, sample_size)
    {:reply, sampled_peers, state}
  end
end

defmodule GossipNode.AntiEntropy do
  @moduledoc """
  The GossipNode AntiEntropy module.
  Handles periodic synchronization of transaction hashes between peers.
  """
  use GenServer

  alias GossipNode.Protocol

  @type tx_hash :: binary()
  @type peer_id :: pid() | binary()
  @type state :: %{
          required(:tx_hashes) => MapSet.t(tx_hash()),
          required(:peers) => Map.t(peer_id(), peer_id())
        }

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, %{
      tx_hashes: MapSet.new(),
      peers: %Map{}
    }, name: __MODULE__)
  end

  @doc """
  Adds a transaction hash to the known set.
  """
  @spec add_tx_hash(tx_hash()) :: :ok | {:error, term()}
  def add_tx_hash(hash) do
    case is_binary(hash) do
      true -> GenServer.cast(__MODULE__, {:add_tx_hash, hash})
      false -> {:error, :invalid_tx_hash}
    end
  end

  @doc """
  Adds a peer to the synchronization pool.
  """
  @spec add_peer(peer_id()) :: :ok | {:error, term()}
  def add_peer(peer_id) do
    case Protocol.valid_peer_id?(peer_id) do
      true -> GenServer.cast(__MODULE__, {:add_peer, peer_id})
      false -> {:error, :invalid_peer_id}
    end
  end

  @doc """
  Removes a peer from the synchronization pool.
  """
  @spec remove_peer(peer_id()) :: :ok | {:error, term()}
  def remove_peer(peer_id) do
    case Protocol.valid_peer_id?(peer_id) do
      true -> GenServer.cast(__MODULE__, {:remove_peer, peer_id})
      false -> {:error, :invalid_peer_id}
    end
  end

  @doc """
  Synchronizes transaction hashes with a peer.
  """
  @spec sync_with_peer(peer_id()) :: :ok | {:error, term()}
  def sync_with_peer(peer_id) do
    case Protocol.valid_peer_id?(peer_id) do
      true -> GenServer.call(__MODULE__, {:sync_with_peer, peer_id})
      false -> {:error, :invalid_peer_id}
    end
  end

  @impl true
  @spec init(state()) :: {:ok, state()}
  def init(state) do
    {:ok, state}
  end

  @impl true
  def handle_cast({:add_tx_hash, hash}, state) do
    new_state = Map.put(state, :tx_hashes, MapSet.put(state.tx_hashes, hash))
    {:noreply, new_state}
  end

  def handle_cast({:add_peer, peer_id}, state) do
    new_state = Map.put(state.peers, peer_id, peer_id)
    {:noreply, new_state}
  end

  def handle_cast({:remove_peer, peer_id}, state) do
    new_state = Map.delete(state.peers, peer_id)
    {:noreply, new_state}
  end

  def handle_call({:sync_with_peer, peer_id}, _from, state) do
    case Map.get(state.peers, peer_id) do
      nil -> {:reply, {:error, :peer_not_found}, state}
      _ ->
        message = Protocol.encode(%{
          type: :digest,
          sender: self(),
          tx_hashes: MapSet.to_list(state.tx_hashes)
        })
        case message do
          {:ok, binary} ->
            GossipNode.PeerConnectionManager.send_message(peer_id, binary)
            {:reply, :ok, state}
          {:error, reason} -> {:reply, {:error, reason}, state}
        end
    end
  end
end