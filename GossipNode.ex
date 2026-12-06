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
          required(:status) => :active | :inactive
        }

  @type state :: Map.new(peer_id(), peer_info())

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, Map.new(), name: __MODULE__)
  end

  @doc """
  Registers a new peer with the registry.
  """
  @spec register_peer(peer_info()) :: :ok | {:error, term()}
  def register_peer(peer_info) do
    GenServer.cast(__MODULE__, {:register_peer, peer_info})
  end

  @doc """
  Updates the status of a peer.
  """
  @spec update_peer_status(peer_id(), :active | :inactive) :: :ok | {:error, :not_found}
  def update_peer_status(id, status) do
    GenServer.call(__MODULE__, {:update_peer_status, id, status})
  end

  @doc """
  Retrieves all active peers.
  """
  @spec get_active_peers() :: list(peer_info())
  def get_active_peers do
    GenServer.call(__MODULE__, :get_active_peers)
  end

  @doc """
  Retrieves a peer by its ID.
  """
  @spec get_peer(peer_id()) :: {:ok, peer_info()} | {:error, :not_found}
  def get_peer(id) do
    GenServer.call(__MODULE__, {:get_peer, id})
  end

  @impl true
  @spec init(state()) :: {:ok, state()}
  def init(state) do
    {:ok, state}
  end

  @impl true
  def handle_call({:update_peer_status, id, status}, _from, state) do
    case Map.get(state, id) do
      nil -> {:reply, {:error, :not_found}, state}
      peer_info ->
        new_peer_info = Map.put(peer_info, :status, status)
        new_state = Map.put(state, id, new_peer_info)
        {:reply, :ok, new_state}
    end
  end

  def handle_call(:get_active_peers, _from, state) do
    active_peers = Map.values(state)
    |> Enum.filter(fn peer_info -> peer_info.status == :active end)
    {:reply, active_peers, state}
  end

  def handle_call({:get_peer, id}, _from, state) do
    case Map.get(state, id) do
      nil -> {:reply, {:error, :not_found}, state}
      peer_info -> {:reply, {:ok, peer_info}, state}
    end
  end

  @impl true
  def handle_cast({:register_peer, peer_info}, state) do
    new_state = Map.put(state, peer_info.id, peer_info)
    {:noreply, new_state}
  end
end

defmodule GossipNode.Supervisor do
  @moduledoc """
  The GossipNode Supervisor module.
  Manages the lifecycle of all GossipNode processes with appropriate restart strategies.
  """
  use Supervisor

  @impl true
  @spec init(term()) :: {:ok, {Supervisor.Spec.t(), term()}}
  def init(_args) do
    children = [
      {GossipNode.PeerRegistry, [], restart: :temporary, shutdown: :brutal_kill},
      {GossipNode.Mempool, [], restart: :temporary, shutdown: :brutal_kill},
      {GossipNode.GossipServer, [], restart: :temporary, shutdown: :brutal_kill},
      {GossipNode.PeerDiscovery, [], restart: :temporary, shutdown: :brutal_kill},
      {GossipNode.PeerConnectionManager, [], restart: :temporary, shutdown: :brutal_kill},
      {GossipNode.PeerSampling, [], restart: :temporary, shutdown: :brutal_kill},
      {GossipNode.AntiEntropy, [], restart: :temporary, shutdown: :brutal_kill}
    ]

    opts = [strategy: :one_for_one, name: __MODULE__]
    Supervisor.init(children, opts)
  end
end

defmodule GossipNode.DynamicSupervisor do
  @moduledoc """
  The GossipNode DynamicSupervisor module.
  Manages dynamically spawned processes with appropriate restart strategies.
  """
  use DynamicSupervisor

  @impl true
  @spec init(term()) :: {:ok, {DynamicSupervisor.Spec.t(), term()}}
  def init(_args) do
    opts = [strategy: :one_for_one, name: __MODULE__]
    DynamicSupervisor.init(opts)
  end

  @doc """
  Starts a new dynamic process with the given module and arguments.
  """
  @spec start_child(module(), list()) :: {:ok, pid()} | {:error, term()}
  def start_child(module, args) do
    DynamicSupervisor.start_child(__MODULE__, {module, args, restart: :temporary, shutdown: :brutal_kill})
  end
end

defmodule GossipNode.GracefulShutdown do
  @moduledoc """
  The GossipNode GracefulShutdown module.
  Handles graceful shutdown of the GossipNode system.
  """
  use GenServer

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, :ok, name: __MODULE__)
  end

  @doc """
  Initiates the graceful shutdown process.
  """
  @spec shutdown() :: :ok
  def shutdown do
    GenServer.call(__MODULE__, :shutdown)
  end

  @impl true
  @spec init(term()) :: {:ok, term()}
  def init(state) do
    {:ok, state}
  end

  @impl true
  def handle_call(:shutdown, _from, _state) do
    :ok = Supervisor.stop(GossipNode.Supervisor)
    :ok = DynamicSupervisor.stop(GossipNode.DynamicSupervisor)
    {:stop, :normal, :ok}
  end
end
