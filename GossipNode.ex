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
          required(:address) => binary(),
          required(:port) => non_neg_integer(),
          required(:last_seen) => non_neg_integer(),
          required(:version) => binary()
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
  Updates the last seen timestamp for a peer.
  """
  @spec update_peer_last_seen(peer_id()) :: :ok | {:error, :not_found}
  def update_peer_last_seen(peer_id) do
    GenServer.call(__MODULE__, {:update_peer_last_seen, peer_id})
  end

  @doc """
  Retrieves a peer's information by ID.
  """
  @spec get_peer(peer_id()) :: {:ok, peer_info()} | {:error, :not_found}
  def get_peer(peer_id) do
    GenServer.call(__MODULE__, {:get_peer, peer_id})
  end

  @doc """
  Retrieves a list of all known peers.
  """
  @spec get_peers() :: list(peer_info())
  def get_peers do
    GenServer.call(__MODULE__, :get_peers)
  end

  @doc """
  Removes a peer from the registry.
  """
  @spec remove_peer(peer_id()) :: :ok | {:error, :not_found}
  def remove_peer(peer_id) do
    GenServer.call(__MODULE__, {:remove_peer, peer_id})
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

  @impl true
  def handle_call({:update_peer_last_seen, peer_id}, _from, state) do
    case Map.get(state, peer_id) do
      nil -> {:reply, {:error, :not_found}, state}
      peer_info ->
        updated_info = Map.put(peer_info, :last_seen, System.system_time(:second))
        new_state = Map.put(state, peer_id, updated_info)
        {:reply, :ok, new_state}
    end
  end

  @impl true
  def handle_call({:get_peer, peer_id}, _from, state) do
    case Map.get(state, peer_id) do
      nil -> {:reply, {:error, :not_found}, state}
      peer_info -> {:reply, {:ok, peer_info}, state}
    end
  end

  @impl true
  def handle_call(:get_peers, _from, state) do
    {:reply, Map.values(state), state}
  end

  @impl true
  def handle_call({:remove_peer, peer_id}, _from, state) do
    case Map.pop(state, peer_id) do
      {new_state, _} -> {:reply, :ok, new_state}
      _ -> {:reply, {:error, :not_found}, state}
    end
  end
end

defmodule GossipNode.GossipServer do
  @moduledoc """
  The GossipNode GossipServer module.
  Handles message broadcasting, peer communication, and message validation.
  """
  use GenServer

  alias GossipNode.Protocol

  @type peer_id :: pid() | binary()
  @type gossip_message :: Protocol.gossip_message()
  @type state :: %{
          required(:metrics) => %{
            required(:messages_sent) => non_neg_integer(),
            required(:messages_received) => non_neg_integer(),
            required(:messages_dropped) => non_neg_integer()
          }
        }

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, %{metrics: %{messages_sent: 0, messages_received: 0, messages_dropped: 0}}, name: __MODULE__)
  end

  @doc """
  Broadcasts a message to all known peers.
  """
  @spec broadcast(gossip_message()) :: :ok | {:error, term()}
  def broadcast(msg) do
    GenServer.cast(__MODULE__, {:broadcast, msg})
  end

  @doc """
  Handles an incoming message from a peer.
  """
  @spec receive_message(peer_id(), gossip_message()) :: :ok | {:error, term()}
  def receive_message(peer_id, msg) do
    GenServer.cast(__MODULE__, {:receive_message, peer_id, msg})
  end

  @doc """
  Retrieves the current telemetry metrics.
  """
  @spec metrics() :: map()
  def metrics do
    GenServer.call(__MODULE__, :metrics)
  end

  @doc """
  Retrieves the current status of the GossipServer.
  """
  @spec status() :: map()
  def status do
    GenServer.call(__MODULE__, :status)
  end

  @impl true
  @spec init(state()) :: {:ok, state()}
  def init(state) do
    {:ok, state}
  end

  @impl true
  def handle_cast({:broadcast, msg}, state) do
    case Protocol.validate_msg(msg) do
      {:ok, valid_msg} ->
        peers = GossipNode.PeerRegistry.get_peers()
        Enum.each(peers, fn peer ->
          send_message(peer.id, valid_msg)
        end)
        new_state = Map.update!(state, :metrics, fn metrics ->
          Map.update!(metrics, :messages_sent, &(&1 + 1))
        end)
        {:noreply, new_state}
      {:error, reason} ->
        new_state = Map.update!(state, :metrics, fn metrics ->
          Map.update!(metrics, :messages_dropped, &(&1 + 1))
        end)
        {:noreply, new_state}
    end
  end

  @impl true
  def handle_cast({:receive_message, peer_id, msg}, state) do
    case Protocol.validate_msg(msg) do
      {:ok, valid_msg} ->
        GossipNode.PeerRegistry.update_peer_last_seen(peer_id)
        handle_valid_message(valid_msg)
        new_state = Map.update!(state, :metrics, fn metrics ->
          Map.update!(metrics, :messages_received, &(&1 + 1))
        end)
        {:noreply, new_state}
      {:error, reason} ->
        new_state = Map.update!(state, :metrics, fn metrics ->
          Map.update!(metrics, :messages_dropped, &(&1 + 1))
        end)
        {:noreply, new_state}
    end
  end

  @impl true
  def handle_call(:metrics, _from, state) do
    {:reply, state.metrics, state}
  end

  @impl true
  def handle_call(:status, _from, state) do
    {:reply, %{metrics: state.metrics, peers: GossipNode.PeerRegistry.get_peers(), txs: GossipNode.Mempool.get_txs()}, state}
  end

  @spec send_message(peer_id(), gossip_message()) :: :ok
  defp send_message(peer_id, msg) do
    # Implementation for sending a message to a peer
    :ok
  end

  @spec handle_valid_message(gossip_message()) :: :ok
  defp handle_valid_message(%{type: :tx, hash: hash, tx: tx}) do
    GossipNode.Mempool.receive_tx(hash, tx)
    :ok
  end

  defp handle_valid_message(%{type: :ping, sender: sender}) do
    pong_msg = %{type: :pong, sender: self(), timestamp: System.system_time(:second)}
    send_message(sender, pong_msg)
    :ok
  end

  defp handle_valid_message(%{type: :peers, peers: peers}) do
    Enum.each(peers, fn peer ->
      GossipNode.PeerRegistry.register_peer(peer)
    end)
    :ok
  end

  defp handle_valid_message(%{type: :digest, tx_hashes: tx_hashes}) do
    Enum.each(tx_hashes, fn hash ->
      case GossipNode.Mempool.get_tx(hash) do
        {:ok, tx} -> send_message(sender, %{type: :tx, hash: hash, tx: tx, ttl: 3})
        :error -> :ok
      end
    end)
    :ok
  end

  defp handle_valid_message(_), do: :ok
end
