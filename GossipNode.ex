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
  Retrieves all transaction hashes currently in the mempool.
  
  ## Examples

      iex> GossipNode.Mempool.get_all_tx_hashes()
      ["abc123", "def456"]
  """
  @spec get_all_tx_hashes() :: list(tx_hash)
  def get_all_tx_hashes() do
    GenServer.call(__MODULE__, :get_all_tx_hashes)
  end

  @doc """
  Retrieves all transactions currently in the mempool.
  
  ## Examples

      iex> GossipNode.Mempool.get_all_txs()
      [%{from: "alice", to: "bob", amount: 100}, %{from: "bob", to: "alice", amount: 50}]
  """
  @spec get_all_txs() :: list(tx)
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
  @spec handle_call({:submit_tx, tx}, _from, state) :: {:reply, {:ok, tx_hash} | {:error, atom()}, state}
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
  @spec handle_call({:get_tx, tx_hash}, _from, state) :: {:reply, {:ok, tx} | {:error, atom()}, state}
  def handle_call({:get_tx, hash}, _from, state) do
    if MapSet.member?(state, hash) do
      {:reply, {:ok, tx}, state}
    else
      {:reply, {:error, :tx_not_found}, state}
    end
  end

  @impl true
  @spec handle_call({:remove_tx, tx_hash}, _from, state) :: {:reply, :ok | {:error, atom()}, state}
  def handle_call({:remove_tx, hash}, _from, state) do
    if MapSet.member?(state, hash) do
      new_state = MapSet.delete(state, hash)
      {:reply, :ok, new_state}
    else
      {:reply, {:error, :tx_not_found}, state}
    end
  end

  @impl true
  @spec handle_call(:get_all_tx_hashes, _from, state) :: {:reply, list(tx_hash), state}
  def handle_call(:get_all_tx_hashes, _from, state) do
    {:reply, MapSet.to_list(state), state}
  end

  @impl true
  @spec handle_call(:get_all_txs, _from, state) :: {:reply, list(tx), state}
  def handle_call(:get_all_txs, _from, state) do
    {:reply, Enum.map(MapSet.to_list(state), &get_tx/1), state}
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

defmodule GossipNode.GossipServer do
  @moduledoc """
  The GossipNode GossipServer module.
  Handles peer-to-peer gossip communication, including message broadcasting and rumor spreading.
  """
  use GenServer

  alias GossipNode.Protocol
  alias GossipNode.Mempool

  @type peer_id :: pid() | binary()
  @type tx_hash :: binary()
  @type tx :: map()
  @type state :: %{
          peers: MapSet.t(peer_id),
          config: %{
            fanout: non_neg_integer(),
            ttl: pos_integer(),
            backoff: non_neg_integer()
          }
        }

  @default_config %{
                fanout: 3,
                ttl: 5,
                backoff: 1000
              }

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, %{
      peers: MapSet.new(),
      config: @default_config
    }, name: __MODULE__)
  end

  @doc """
  Adds a peer to the gossip server.
  
  ## Examples

      iex> GossipNode.GossipServer.add_peer(self())
      :ok
  """
  @spec add_peer(peer_id) :: :ok | {:error, atom()}
  def add_peer(peer) do
    GenServer.call(__MODULE__, {:add_peer, peer})
  end

  @doc """
  Removes a peer from the gossip server.
  
  ## Examples

      iex> GossipNode.GossipServer.remove_peer(self())
      :ok
  """
  @spec remove_peer(peer_id) :: :ok | {:error, atom()}
  def remove_peer(peer) do
    GenServer.call(__MODULE__, {:remove_peer, peer})
  end

  @doc """
  Broadcasts a transaction to a subset of peers.
  
  ## Examples

      iex> GossipNode.GossipServer.broadcast_tx(%{from: "alice", to: "bob", amount: 100})
      :ok
  """
  @spec broadcast_tx(tx) :: :ok | {:error, atom()}
  def broadcast_tx(tx) do
    GenServer.call(__MODULE__, {:broadcast_tx, tx})
  end

  @doc """
  Updates the gossip server configuration.
  
  ## Examples

      iex> GossipNode.GossipServer.update_config(%{fanout: 5, ttl: 10, backoff: 2000})
      :ok
  """
  @spec update_config(%{fanout: non_neg_integer(), ttl: pos_integer(), backoff: non_neg_integer()}) :: :ok | {:error, atom()}
  def update_config(config) do
    GenServer.call(__MODULE__, {:update_config, config})
  end

  @impl true
  @spec init(state) :: {:ok, state}
  def init(state) do
    {:ok, state}
  end

  @impl true
  @spec handle_call({:add_peer, peer_id}, _from, state) :: {:reply, :ok | {:error, atom()}, state}
  def handle_call({:add_peer, peer}, _from, state) do
    if Protocol.valid_peer_id?(peer) do
      new_state = Map.put(state, :peers, MapSet.put(state.peers, peer))
      {:reply, :ok, new_state}
    else
      {:reply, {:error, :invalid_peer_id}, state}
    end
  end

  @impl true
  @spec handle_call({:remove_peer, peer_id}, _from, state) :: {:reply, :ok | {:error, atom()}, state}
  def handle_call({:remove_peer, peer}, _from, state) do
    if MapSet.member?(state.peers, peer) do
      new_state = Map.put(state, :peers, MapSet.delete(state.peers, peer))
      {:reply, :ok, new_state}
    else
      {:reply, {:error, :peer_not_found}, state}
    end
  end

  @impl true
  @spec handle_call({:broadcast_tx, tx}, _from, state) :: {:reply, :ok | {:error, atom()}, state}
  def handle_call({:broadcast_tx, tx}, _from, state) do
    case Protocol.validate_tx_payload(tx) do
      :ok ->
        hash = Mempool.calculate_tx_hash(tx)
        msg = %{type: :tx, hash: hash, tx: tx, ttl: state.config.ttl}
        peers = MapSet.to_list(state.peers)
        selected_peers = Enum.take(peers, state.config.fanout)
        Task.start(fn -> broadcast_to_peers(selected_peers, msg, state.config.backoff) end)
        {:reply, :ok, state}
      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  @impl true
  @spec handle_call({:update_config, %{fanout: non_neg_integer(), ttl: pos_integer(), backoff: non_neg_integer()}}, _from, state) :: {:reply, :ok | {:error, atom()}, state}
  def handle_call({:update_config, config}, _from, state) do
    if is_integer(config.fanout) and config.fanout >= 0 and
       is_integer(config.ttl) and config.ttl > 0 and
       is_integer(config.backoff) and config.backoff >= 0 do
      new_state = Map.put(state, :config, config)
      {:reply, :ok, new_state}
    else
      {:reply, {:error, :invalid_config}, state}
    end
  end

  @doc """
  Broadcasts a message to a list of peers with backoff on failure.
  
  ## Examples

      iex> GossipNode.GossipServer.broadcast_to_peers([self()], %{type: :tx, hash: "abc123", tx: %{from: "alice", to: "bob", amount: 100}, ttl: 5}, 1000)
      :ok
  """
  @spec broadcast_to_peers(list(peer_id), gossip_message, non_neg_integer) :: :ok
  def broadcast_to_peers([], _msg, _backoff), do: :ok
  def broadcast_to_peers([peer | rest], msg, backoff) do
    case send_message(peer, msg) do
      :ok ->
        broadcast_to_peers(rest, msg, backoff)
      {:error, :peer_unreachable} ->
        :timer.sleep(backoff)
        broadcast_to_peers(rest, msg, backoff)
      _ ->
        broadcast_to_peers(rest, msg, backoff)
    end
  end

  @doc """
  Sends a message to a peer.
  
  ## Examples

      iex> GossipNode.GossipServer.send_message(self(), %{type: :tx, hash: "abc123", tx: %{from: "alice", to: "bob", amount: 100}, ttl: 5})
      :ok
  """
  @spec send_message(peer_id, gossip_message) :: :ok | {:error, atom()}
  def send_message(peer, msg) do
    case Protocol.encode(msg) do
      {:ok, binary} ->
        if is_pid(peer) do
          send(peer, {:gossip_message, binary})
          :ok
        else
          {:error, :peer_unreachable}
        end
      {:error, reason} ->
        {:error, reason}
    end
  end
end

defmodule GossipNode.PeerDiscovery do
  @moduledoc """
  The GossipNode PeerDiscovery module.
  Handles peer discovery and connection management.
  """
  use GenServer

  alias GossipNode.GossipServer

  @type peer_id :: pid() | binary()
  @type state :: %{
          known_peers: MapSet.t(peer_id),
          active_peers: MapSet.t(peer_id)
        }

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, %{
      known_peers: MapSet.new(),
      active_peers: MapSet.new()
    }, name: __MODULE__)
  end

  @doc """
  Adds a known peer to the discovery service.
  
  ## Examples

      iex> GossipNode.PeerDiscovery.add_known_peer(self())
      :ok
  """
  @spec add_known_peer(peer_id) :: :ok | {:error, atom()}
  def add_known_peer(peer) do
    GenServer.call(__MODULE__, {:add_known_peer, peer})
  end

  @doc """
  Adds an active peer to the discovery service.
  
  ## Examples

      iex> GossipNode.PeerDiscovery.add_active_peer(self())
      :ok
  """
  @spec add_active_peer(peer_id) :: :ok | {:error, atom()}
  def add_active_peer(peer) do
    GenServer.call(__MODULE__, {:add_active_peer, peer})
  end

  @doc """
  Removes a peer from the discovery service.
  
  ## Examples

      iex> GossipNode.PeerDiscovery.remove_peer(self())
      :ok
  """
  @spec remove_peer(peer_id) :: :ok | {:error, atom()}
  def remove_peer(peer) do
    GenServer.call(__MODULE__, {:remove_peer, peer})
  end

  @doc """
  Retrieves all known peers.
  
  ## Examples

      iex> GossipNode.PeerDiscovery.get_known_peers()
      [self()]
  """
  @spec get_known_peers() :: list(peer_id)
  def get_known_peers() do
    GenServer.call(__MODULE__, :get_known_peers)
  end

  @doc """
  Retrieves all active peers.
  
  ## Examples

      iex> GossipNode.PeerDiscovery.get_active_peers()
      [self()]
  """
  @spec get_active_peers() :: list(peer_id)
  def get_active_peers() do
    GenServer.call(__MODULE__, :get_active_peers)
  end

  @impl true
  @spec init(state) :: {:ok, state}
  def init(state) do
    {:ok, state}
  end

  @impl true
  @spec handle_call({:add_known_peer, peer_id}, _from, state) :: {:reply, :ok | {:error, atom()}, state}
  def handle_call({:add_known_peer, peer}, _from, state) do
    if Protocol.valid_peer_id?(peer) do
      new_state = Map.put(state, :known_peers, MapSet.put(state.known_peers, peer))
      {:reply, :ok, new_state}
    else
      {:reply, {:error, :invalid_peer_id}, state}
    end
  end

  @impl true
  @spec handle_call({:add_active_peer, peer_id}, _from, state) :: {:reply, :ok | {:error, atom()}, state}
  def handle_call({:add_active_peer, peer}, _from, state) do
    if Protocol.valid_peer_id?(peer) do
      new_state = Map.put(state, :active_peers, MapSet.put(state.active_peers, peer))
      GossipServer.add_peer(peer)
      {:reply, :ok, new_state}
    else
      {:reply, {:error, :invalid_peer_id}, state}
    end
  end

  @impl true
  @spec handle_call({:remove_peer, peer_id}, _from, state) :: {:reply, :ok | {:error, atom()}, state}
  def handle_call({:remove_peer, peer}, _from, state) do
    if MapSet.member?(state.known_peers, peer) or MapSet.member?(state.active_peers, peer) do
      new_state = %{
        known_peers: MapSet.delete(state.known_peers, peer),
        active_peers: MapSet.delete(state.active_peers, peer)
      }
      GossipServer.remove_peer(peer)
      {:reply, :ok, new_state}
    else
      {:reply, {:error, :peer_not_found}, state}
    end
  end

  @impl true
  @spec handle_call(:get_known_peers, _from, state) :: {:reply, list(peer_id), state}
  def handle_call(:get_known_peers, _from, state) do
    {:reply, MapSet.to_list(state.known_peers), state}
  end

  @impl true
  @spec handle_call(:get_active_peers, _from, state) :: {:reply, list(peer_id), state}
  def handle_call(:get_active_peers, _from, state) do
    {:reply, MapSet.to_list(state.active_peers), state}
  end
end

defmodule GossipNode.PeerConnectionManager do
  @moduledoc """
  The GossipNode PeerConnectionManager module.
  Handles peer connection management and message handling.
  """
  use GenServer

  alias GossipNode.Protocol
  alias GossipNode.Mempool
  alias GossipNode.GossipServer
  alias GossipNode.PeerDiscovery

  @type peer_id :: pid() | binary()
  @type tx_hash :: binary()
  @type tx :: map()
  @type state :: %{
          connections: Map.new(peer_id, pid())
        }

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, %{connections: Map.new()}, name: __MODULE__)
  end

  @doc """
  Adds a peer connection to the connection manager.
  
  ## Examples

      iex> GossipNode.PeerConnectionManager.add_connection(self(), self())
      :ok
  """
  @spec add_connection(peer_id, pid()) :: :ok | {:error, atom()}
  def add_connection(peer, pid) do
    GenServer.call(__MODULE__, {:add_connection, peer, pid})
  end

  @doc """
  Removes a peer connection from the connection manager.
  
  ## Examples

      iex> GossipNode.PeerConnectionManager.remove_connection(self())
      :ok
  """
  @spec remove_connection(peer_id) :: :ok | {:error, atom()}
  def remove_connection(peer) do
    GenServer.call(__MODULE__, {:remove_connection, peer})
  end

  @doc """
  Handles an incoming gossip message.
  
  ## Examples

      iex> GossipNode.PeerConnectionManager.handle_message(self(), %{type: :tx, hash: "abc123", tx: %{from: "alice", to: "bob", amount: 100}, ttl: 5})
      :ok
  """
  @spec handle_message(peer_id, gossip_message) :: :ok | {:error, atom()}
  def handle_message(peer, msg) do
    GenServer.call(__MODULE__, {:handle_message, peer, msg})
  end

  @impl true
  @spec init(state) :: {:ok, state}
  def init(state) do
    {:ok, state}
  end

  @impl true
  @spec handle_call({:add_connection, peer_id, pid()}, _from, state) :: {:reply, :ok | {:error, atom()}, state}
  def handle_call({:add_connection, peer, pid}, _from, state) do
    if Protocol.valid_peer_id?(peer) and is_pid(pid) do
      new_state = Map.put(state, :connections, Map.put(state.connections, peer, pid))
      PeerDiscovery.add_active_peer(peer)
      {:reply, :ok, new_state}
    else
      {:reply, {:error, :invalid_connection}, state}
    end
  end

  @impl true
  @spec handle_call({:remove_connection, peer_id}, _from, state) :: {:reply, :ok | {:error, atom()}, state}
  def handle_call({:remove_connection, peer}, _from, state) do
    if Map.has_key?(state.connections, peer) do
      new_state = Map.put(state, :connections, Map.delete(state.connections, peer))
      PeerDiscovery.remove_peer(peer)
      {:reply, :ok, new_state}
    else
      {:reply, {:error, :connection_not_found}, state}
    end
  end

  @impl true
  @spec handle_call({:handle_message, peer_id, gossip_message}, _from, state) :: {:reply, :ok | {:error, atom()}, state}
  def handle_call({:handle_message, peer, msg}, _from, state) do
    case Protocol.validate_msg(msg) do
      {:ok, valid_msg} ->
        case valid_msg.type do
          :tx ->
            handle_tx_message(peer, valid_msg, state)
          :ping ->
            handle_ping_message(peer, valid_msg, state)
          :pong ->
            handle_pong_message(peer, valid_msg, state)
          :peers ->
            handle_peers_message(peer, valid_msg, state)
          :digest ->
            handle_digest_message(peer, valid_msg, state)
          _ ->
            {:reply, {:error, :unknown_message_type}, state}
        end
      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  @doc """
  Handles an incoming transaction message.
  
  ## Examples

      iex> GossipNode.PeerConnectionManager.handle_tx_message(self(), %{type: :tx, hash: "abc123", tx: %{from: "alice", to: "bob", amount: 100}, ttl: 5}, %{connections: Map.new()})
      {:reply, :ok, %{connections: Map.new()}}
  """
  @spec handle_tx_message(peer_id, msg_tx, state) :: {:reply, :ok | {:error, atom()}, state}
  def handle_tx_message(peer, msg, state) do
    case Mempool.submit_tx(msg.tx) do
      {:ok, _hash} ->
        if msg.ttl > 1 do
          new_msg = Map.put(msg, :ttl, msg.ttl - 1)
          GossipServer.broadcast_tx(new_msg.tx)
        end
        {:reply, :ok, state}
      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  @doc """
  Handles an incoming ping message.
  
  ## Examples

      iex> GossipNode.PeerConnectionManager.handle_ping_message(self(), %{type: :ping, sender: self(), timestamp: 1234567890}, %{connections: Map.new()})
      {:reply, :ok, %{connections: Map.new()}}
  """
  @spec handle_ping_message(peer_id, msg_ping, state) :: {:reply, :ok | {:error, atom()}, state}
  def handle_ping_message(peer, msg, state) do
    pong_msg = %{type: :pong, sender: self(), timestamp: msg.timestamp}
    case GossipServer.send_message(peer, pong_msg) do
      :ok ->
        {:reply, :ok, state}
      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  @doc """
  Handles an incoming pong message.
  
  ## Examples

      iex> GossipNode.PeerConnectionManager.handle_pong_message(self(), %{type: :pong, sender: self(), timestamp: 1234567890}, %{connections: Map.new()})
      {:reply, :ok, %{connections: Map.new()}}
  """
  @spec handle_pong_message(peer_id, msg_pong, state) :: {:reply, :ok | {:error, atom()}, state}
  def handle_pong_message(_peer, _msg, state) do
    {:reply, :ok, state}
  end

  @doc """
  Handles an incoming peers message.
  
  ## Examples

      iex> GossipNode.PeerConnectionManager.handle_peers_message(self(), %{type: :peers, sender: self(), peers: [self()]}, %{connections: Map.new()})
      {:reply, :ok, %{connections: Map.new()}}
  """
  @spec handle_peers_message(peer_id, msg_peers, state) :: {:reply, :ok | {:error, atom()}, state}
  def handle_peers_message(_peer, msg, state) do
    Enum.each(msg.peers, &PeerDiscovery.add_known_peer/1)
    {:reply, :ok, state}
  end

  @doc """
  Handles an incoming digest message.
  
  ## Examples

      iex> GossipNode.PeerConnectionManager.handle_digest_message(self(), %{type: :digest, sender: self(), tx_hashes: ["abc123"]}, %{connections: Map.new()})
      {:reply, :ok, %{connections: Map.new()}}
  """
  @spec handle_digest_message(peer_id, msg_digest, state) :: {:reply, :ok | {:error, atom()}, state}
  def handle_digest_message(peer, msg, state) do
    missing_hashes = Enum.filter(msg.tx_hashes, fn hash -> not Mempool.get_tx(hash) end)
    if not Enum.empty?(missing_hashes) do
      digest_msg = %{type: :digest, sender: self(), tx_hashes: missing_hashes}
      GossipServer.send_message(peer, digest_msg)
    end
    {:reply, :ok, state}
  end
end

defmodule GossipNode.PeerSampling do
  @moduledoc """
  The GossipNode PeerSampling module.
  Handles peer sampling and selection for gossip communication.
  """
  use GenServer

  alias GossipNode.PeerDiscovery

  @type peer_id :: pid() | binary()
  @type state :: %{
          sample_size: non_neg_integer()
        }

  @default_sample_size 3

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, %{sample_size: @default_sample_size}, name: __MODULE__)
  end

  @doc """
  Updates the sample size for peer sampling.
  
  ## Examples

      iex> GossipNode.PeerSampling.update_sample_size(5)
      :ok
  """
  @spec update_sample_size(non_neg_integer()) :: :ok | {:error, atom()}
  def update_sample_size(size) do
    GenServer.call(__MODULE__, {:update_sample_size, size})
  end

  @doc """
  Retrieves a random sample of active peers.
  
  ## Examples

      iex> GossipNode.PeerSampling.get_peer_sample()
      [self()]
  """
  @spec get_peer_sample() :: list(peer_id)
  def get_peer_sample() do
    GenServer.call(__MODULE__, :get_peer_sample)
  end

  @impl true
  @spec init(state) :: {:ok, state}
  def init(state) do
    {:ok, state}
  end

  @impl true
  @spec handle_call({:update_sample_size, non_neg_integer()}, _from, state) :: {:reply, :ok | {:error, atom()}, state}
  def handle_call({:update_sample_size, size}, _from, state) do
    if is_integer(size) and size >= 0 do
      new_state = Map.put(state, :sample_size, size)
      {:reply, :ok, new_state}
    else
      {:reply, {:error, :invalid_sample_size}, state}
    end
  end

  @impl true
  @spec handle_call(:get_peer_sample, _from, state) :: {:reply, list(peer_id), state}
  def handle_call(:get_peer_sample, _from, state) do
    peers = PeerDiscovery.get_active_peers()
    sample = Enum.take(peers, state.sample_size)
    {:reply, sample, state}
  end
end

defmodule GossipNode.AntiEntropy do
  @moduledoc """
  The GossipNode AntiEntropy module.
  Handles periodic anti-entropy checks to ensure consistent state across the network.
  """
  use GenServer

  alias GossipNode.Mempool
  alias GossipNode.GossipServer
  alias GossipNode.PeerSampling

  @type peer_id :: pid() | binary()
  @type tx_hash :: binary()
  @type state :: %{
          interval: non_neg_integer()
        }

  @default_interval 60000

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, %{interval: @default_interval}, name: __MODULE__)
  end

  @doc """
  Updates the anti-entropy interval.
  
  ## Examples

      iex> GossipNode.AntiEntropy.update_interval(120000)
      :ok
  """
  @spec update_interval(non_neg_integer()) :: :ok | {:error, atom()}
  def update_interval(interval) do
    GenServer.call(__MODULE__, {:update_interval, interval})
  end

  @doc """
  Starts the anti-entropy process.
  
  ## Examples

      iex> GossipNode.AntiEntropy.start_anti_entropy()
      :ok
  """
  @spec start_anti_entropy() :: :ok
  def start_anti_entropy() do
    GenServer.call(__MODULE__, :start_anti_entropy)
  end

  @impl true
  @spec init(state) :: {:ok, state}
  def init(state) do
    {:ok, state}
  end

  @impl true
  @spec handle_call({:update_interval, non_neg_integer()}, _from, state) :: {:reply, :ok | {:error, atom()}, state}
  def handle_call({:update_interval, interval}, _from, state) do
    if is_integer(interval) and interval >= 0 do
      new_state = Map.put(state, :interval, interval)
      {:reply, :ok, new_state}
    else
      {:reply, {:error, :invalid_interval}, state}
    end
  end

  @impl true
  @spec handle_call(:start_anti_entropy, _from, state) :: {:reply, :ok, state}
  def handle_call(:start_anti_entropy, _from, state) do
    Task.start(fn -> anti_entropy_loop(state.interval) end)
    {:reply, :ok, state}
  end

  @doc """
  The anti-entropy loop that periodically checks for state consistency.
  
  ## Examples

      iex> GossipNode.AntiEntropy.anti_entropy_loop(60000)
      :ok
  """
  @spec anti_entropy_loop(non_neg_integer()) :: :ok
  def anti_entropy_loop(interval) do
    :timer.sleep(interval)
    peers = PeerSampling.get_peer_sample()
    tx_hashes = Mempool.get_all_tx_hashes()
    digest_msg = %{type: :digest, sender: self(), tx_hashes: tx_hashes}
    Enum.each(peers, fn peer -> GossipServer.send_message(peer, digest_msg) end)
    anti_entropy_loop(interval)
  end
end

defmodule GossipNode.PeerScoring do
  @moduledoc """
  The GossipNode PeerScoring module.
  Handles peer scoring and reputation management.
  """
  use GenServer

  alias GossipNode.PeerDiscovery

  @type peer_id :: pid() | binary()
  @type score :: integer()
  @type state :: %{
          scores: Map.new(peer_id, score)
        }

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, %{scores: Map.new()}, name: __MODULE__)
  end

  @doc """
  Updates the score for a peer.
  
  ## Examples

      iex> GossipNode.PeerScoring.update_score(self(), 10)
      :ok
  """
  @spec update_score(peer_id, integer()) :: :ok | {:error, atom()}
  def update_score(peer, score) do
    GenServer.call(__MODULE__, {:update_score, peer, score})
  end

  @doc """
  Retrieves the score for a peer.
  
  ## Examples

      iex> GossipNode.PeerScoring.get_score(self())
      10
  """
  @spec get_score(peer_id) :: integer() | {:error, atom()}
  def get_score(peer) do
    GenServer.call(__MODULE__, {:get_score, peer})
  end

  @doc """
  Retrieves the top-scoring peers.
  
  ## Examples

      iex> GossipNode.PeerScoring.get_top_peers(3)
      [self()]
  """
  @spec get_top_peers(non_neg_integer()) :: list(peer_id)
  def get_top_peers(count) do
    GenServer.call(__MODULE__, {:get_top_peers, count})
  end

  @impl true
  @spec init(state) :: {:ok, state}
  def init(state) do
    {:ok, state}
  end

  @impl true
  @spec handle_call({:update_score, peer_id, integer()}, _from, state) :: {:reply, :ok | {:error, atom()}, state}
  def handle_call({:update_score, peer, score}, _from, state) do
    if Protocol.valid_peer_id?(peer) and is_integer(score) do
      new_state = Map.put(state, :scores, Map.put(state.scores, peer, score))
      {:reply, :ok, new_state}
    else
      {:reply, {:error, :invalid_score}, state}
    end
  end

  @impl true
  @spec handle_call({:get_score, peer_id}, _from, state) :: {:reply, integer() | {:error, atom()}, state}
  def handle_call({:get_score, peer}, _from, state) do
    if Map.has_key?(state.scores, peer) do
      {:reply, Map.get(state.scores, peer), state}
    else
      {:reply, {:error, :peer_not_found}, state}
    end
  end

  @impl true
  @spec handle_call({:get_top_peers, non_neg_integer()}, _from, state) :: {:reply, list(peer_id), state}
  def handle_call({:get_top_peers, count}, _from, state) do
    if is_integer(count) and count >= 0 do
      top_peers = Enum.sort_by(state.scores, fn {_, score} -> -score end) |> Enum.take(count) |> Enum.map(fn {peer, _} -> peer end)
      {:reply, top_peers, state}
    else
      {:reply, [], state}
    end
  end
end