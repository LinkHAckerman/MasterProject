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
  Manages peer identities, connection states, and rate limiting.
  """
  use Registry

  @type peer_id :: pid() | binary()
  @type peer_info :: %{
          required(:id) => peer_id(),
          required(:address) => String.t(),
          required(:port) => integer(),
          required(:last_seen) => :calendar.datetime(),
          required(:rate_limit) => %{
            required(:tokens) => float(),
            required(:last_refill) => :calendar.datetime()
          }
        }

  @doc """
  Registers a new peer with the registry.
  """
  @spec register_peer(peer_info()) :: {:ok, peer_id()} | {:error, term()}
  def register_peer(peer_info) do
    Registry.create(__MODULE__, peer_info)
  end

  @doc """
  Updates peer information in the registry.
  """
  @spec update_peer(peer_id(), peer_info()) :: :ok | {:error, term()}
  def update_peer(id, peer_info) do
    Registry.update(__MODULE__, id, fn _ -> peer_info end)
  end

  @doc """
  Retrieves peer information from the registry.
  """
  @spec get_peer(peer_id()) :: {:ok, peer_info()} | {:error, :not_found}
  def get_peer(id) do
    Registry.get(__MODULE__, id)
  end

  @doc """
  Removes a peer from the registry.
  """
  @spec remove_peer(peer_id()) :: :ok | {:error, :not_found}
  def remove_peer(id) do
    Registry.delete(__MODULE__, id)
  end

  @doc """
  Checks if a peer exists in the registry.
  """
  @spec peer_exists?(peer_id()) :: boolean()
  def peer_exists?(id) do
    Registry.has_key?(__MODULE__, id)
  end

  @doc """
  Refills rate limit tokens for a peer.
  """
  @spec refill_rate_limit(peer_id(), float()) :: :ok | {:error, term()}
  def refill_rate_limit(id, rate) do
    Registry.update(__MODULE__, id, fn peer_info ->
      %{peer_info | rate_limit: %{tokens: rate, last_refill: :calendar.universal_time()}}
    end)
  end

  @doc """
  Consumes rate limit tokens for a peer.
  """
  @spec consume_rate_limit(peer_id(), float()) :: {:ok, float()} | {:error, :rate_limit_exceeded}
  def consume_rate_limit(id, tokens) do
    Registry.update(__MODULE__, id, fn peer_info ->
      current_tokens = peer_info.rate_limit.tokens
      if current_tokens >= tokens do
        new_tokens = current_tokens - tokens
        %{peer_info | rate_limit: %{tokens: new_tokens, last_refill: peer_info.rate_limit.last_refill}}
      else
        {:error, :rate_limit_exceeded}
      end
    end)
  end
end

defmodule GossipNode.SeenCache do
  @moduledoc """
  The GossipNode SeenCache module.
  Implements a bounded, time-expiring cache for message de-duplication.
  """
  use GenServer

  @type tx_hash :: binary()
  @type timestamp :: non_neg_integer()
  @type cache_entry :: %{
          required(:hash) => tx_hash(),
          required(:timestamp) => timestamp()
        }
  @type state :: Map.new(tx_hash(), cache_entry())

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, Map.new(), name: __MODULE__)
  end

  @doc """
  Adds a transaction hash to the seen cache.
  """
  @spec add(tx_hash()) :: :ok
  def add(hash) do
    GenServer.cast(__MODULE__, {:add, hash})
  end

  @doc """
  Checks if a transaction hash exists in the seen cache.
  """
  @spec contains?(tx_hash()) :: boolean()
  def contains?(hash) do
    GenServer.call(__MODULE__, {:contains?, hash})
  end

  @doc """
  Cleans up expired entries from the seen cache.
  """
  @spec cleanup() :: :ok
  def cleanup do
    GenServer.cast(__MODULE__, :cleanup)
  end

  @impl true
  @spec init(state()) :: {:ok, state()}
  def init(state) do
    {:ok, state}
  end

  @impl true
  def handle_cast({:add, hash}, state) do
    timestamp = :erlang.system_time(:second)
    new_state = Map.put(state, hash, %{hash: hash, timestamp: timestamp})
    {:noreply, new_state}
  end

  @impl true
  def handle_call({:contains?, hash}, _from, state) do
    {:reply, Map.has_key?(state, hash), state}
  end

  @impl true
  def handle_cast(:cleanup, state) do
    current_time = :erlang.system_time(:second)
    expiration_time = current_time - 3600 # 1 hour expiration
    new_state = Map.filter(state, fn _hash, %{timestamp: timestamp} -> timestamp >= expiration_time end)
    {:noreply, new_state}
  end
end

defmodule GossipNode.GossipServer do
  @moduledoc """
  The GossipNode GossipServer module.
  Handles message broadcasting, de-duplication, and rate limiting.
  """
  use GenServer

  alias GossipNode.Protocol
  alias GossipNode.SeenCache
  alias GossipNode.PeerRegistry

  @type peer_id :: pid() | binary()
  @type tx_hash :: binary()
  @type tx :: map()
  @type state :: %{
          required(:peers) => Map.new(peer_id(), peer_id()),
          required(:seen_cache) => SeenCache.pid()
        }

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    seen_cache = SeenCache.start_link([])
    GenServer.start_link(__MODULE__, %{peers: Map.new(), seen_cache: seen_cache}, name: __MODULE__)
  end

  @doc """
  Adds a peer to the gossip server.
  """
  @spec add_peer(peer_id()) :: :ok
  def add_peer(peer_id) do
    GenServer.cast(__MODULE__, {:add_peer, peer_id})
  end

  @doc """
  Removes a peer from the gossip server.
  """
  @spec remove_peer(peer_id()) :: :ok
  def remove_peer(peer_id) do
    GenServer.cast(__MODULE__, {:remove_peer, peer_id})
  end

  @doc """
  Broadcasts a transaction to all peers.
  """
  @spec broadcast_tx(tx_hash(), tx()) :: :ok | {:error, term()}
  def broadcast_tx(hash, tx) do
    GenServer.cast(__MODULE__, {:broadcast_tx, hash, tx})
  end

  @doc """
  Handles a new transaction from a peer.
  """
  @spec new_tx(tx_hash(), tx()) :: :ok | {:error, term()}
  def new_tx(hash, tx) do
    GenServer.cast(__MODULE__, {:new_tx, hash, tx})
  end

  @impl true
  @spec init(state()) :: {:ok, state()}
  def init(state) do
    {:ok, state}
  end

  @impl true
  def handle_cast({:add_peer, peer_id}, state) do
    new_state = Map.put(state.peers, peer_id, peer_id)
    {:noreply, %{state | peers: new_state}}
  end

  @impl true
  def handle_cast({:remove_peer, peer_id}, state) do
    new_state = Map.delete(state.peers, peer_id)
    {:noreply, %{state | peers: new_state}}
  end

  @impl true
  def handle_cast({:broadcast_tx, hash, tx}, state) do
    SeenCache.add(state.seen_cache, hash)
    Enum.each(state.peers, fn peer_id ->
      PeerRegistry.consume_rate_limit(peer_id, 1.0)
      send(peer_id, {:tx, hash, tx})
    end)
    {:noreply, state}
  end

  @impl true
  def handle_cast({:new_tx, hash, tx}, state) do
    case SeenCache.contains?(state.seen_cache, hash) do
      true -> {:noreply, state}
      false ->
        SeenCache.add(state.seen_cache, hash)
        GossipNode.Mempool.receive_tx(hash, tx)
        {:noreply, state}
    end
  end
end
