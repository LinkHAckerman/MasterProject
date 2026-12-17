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
  Returns the current number of transactions in the mempool.
  
  ## Examples

      iex> GossipNode.Mempool.size()
      100
  """
  @spec size() :: non_neg_integer()
  def size() do
    GenServer.call(__MODULE__, :size)
  end

  @doc """
  Returns a list of all transaction hashes in the mempool.
  
  ## Examples

      iex> GossipNode.Mempool.tx_hashes()
      ["abc123", "def456", "ghi789"]
  """
  @spec tx_hashes() :: list(tx_hash)
  def tx_hashes() do
    GenServer.call(__MODULE__, :tx_hashes)
  end

  @doc """
  Returns a list of all transactions in the mempool.
  
  ## Examples

      iex> GossipNode.Mempool.txs()
      [%{from: "alice", to: "bob", amount: 100}, %{from: "bob", to: "alice", amount: 50}]
  """
  @spec txs() :: list(tx)
  def txs() do
    GenServer.call(__MODULE__, :txs)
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
        hash = :crypto.hash(:sha256, :erlang.term_to_binary(tx))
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
      tx = :erlang.binary_to_term(hash)
      {:reply, {:ok, tx}, state}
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
  @spec handle_call(:size, _from, state) :: {:reply, non_neg_integer(), state}
  def handle_call(:size, _from, state) do
    {:reply, MapSet.size(state), state}
  end

  @impl true
  @spec handle_call(:tx_hashes, _from, state) :: {:reply, list(tx_hash), state}
  def handle_call(:tx_hashes, _from, state) do
    {:reply, MapSet.to_list(state), state}
  end

  @impl true
  @spec handle_call(:txs, _from, state) :: {:reply, list(tx), state}
  def handle_call(:txs, _from, state) do
    txs = Enum.map(MapSet.to_list(state), fn hash -> :erlang.binary_to_term(hash) end)
    {:reply, txs, state}
  end

  @impl true
  @spec handle_call(:clear, _from, state) :: {:reply, :ok, state}
  def handle_call(:clear, _from, _state) do
    {:reply, :ok, MapSet.new()}
  end
end

defmodule GossipNode.GossipServer do
  @moduledoc """
  The GossipNode GossipServer module.
  Handles message broadcasting, peer communication, and message validation.
  """
  use GenServer

  alias GossipNode.Protocol
  alias GossipNode.Mempool

  @type peer_id :: pid() | binary()
  @type gossip_message :: Protocol.gossip_message()
  @type state :: %{
          peers: MapSet.t(peer_id),
          metrics: %{
            messages_sent: non_neg_integer(),
            messages_received: non_neg_integer(),
            messages_dropped: non_neg_integer()
          }
        }

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, %{
      peers: MapSet.new(),
      metrics: %{
        messages_sent: 0,
        messages_received: 0,
        messages_dropped: 0
      }
    }, name: __MODULE__)
  end

  @doc """
  Registers a new peer with the gossip server.
  
  ## Examples

      iex> GossipNode.GossipServer.register_peer(self())
      :ok
  """
  @spec register_peer(peer_id) :: :ok | {:error, atom()}
  def register_peer(peer) do
    GenServer.call(__MODULE__, {:register_peer, peer})
  end

  @doc """
  Unregisters a peer from the gossip server.
  
  ## Examples

      iex> GossipNode.GossipServer.unregister_peer(self())
      :ok
  """
  @spec unregister_peer(peer_id) :: :ok | {:error, atom()}
  def unregister_peer(peer) do
    GenServer.call(__MODULE__, {:unregister_peer, peer})
  end

  @doc """
  Broadcasts a gossip message to all registered peers.
  
  ## Examples

      iex> GossipNode.GossipServer.broadcast(%{type: :tx, hash: "abc123", tx: %{from: "alice", to: "bob", amount: 100}, ttl: 5})
      :ok
  """
  @spec broadcast(gossip_message) :: :ok | {:error, atom()}
  def broadcast(msg) do
    GenServer.call(__MODULE__, {:broadcast, msg})
  end

  @doc """
  Sends a gossip message to a specific peer.
  
  ## Examples

      iex> GossipNode.GossipServer.send_to(self(), %{type: :tx, hash: "abc123", tx: %{from: "alice", to: "bob", amount: 100}, ttl: 5})
      :ok
  """
  @spec send_to(peer_id, gossip_message) :: :ok | {:error, atom()}
  def send_to(peer, msg) do
    GenServer.call(__MODULE__, {:send_to, peer, msg})
  end

  @doc """
  Returns the current list of registered peers.
  
  ## Examples

      iex> GossipNode.GossipServer.peers()
      [self(), "peer1", "peer2"]
  """
  @spec peers() :: list(peer_id)
  def peers() do
    GenServer.call(__MODULE__, :peers)
  end

  @doc """
  Returns the current gossip server metrics.
  
  ## Examples

      iex> GossipNode.GossipServer.metrics()
      %{messages_sent: 100, messages_received: 200, messages_dropped: 5}
  """
  @spec metrics() :: %{
          messages_sent: non_neg_integer(),
          messages_received: non_neg_integer(),
          messages_dropped: non_neg_integer()
        }
  def metrics() do
    GenServer.call(__MODULE__, :metrics)
  end

  @doc """
  Returns the current status of the gossip server.
  
  ## Examples

      iex> GossipNode.GossipServer.status()
      %{peers: [self(), "peer1", "peer2"], metrics: %{messages_sent: 100, messages_received: 200, messages_dropped: 5}}
  """
  @spec status() :: %{
          peers: list(peer_id),
          metrics: %{
            messages_sent: non_neg_integer(),
            messages_received: non_neg_integer(),
            messages_dropped: non_neg_integer()
          }
        }
  def status() do
    GenServer.call(__MODULE__, :status)
  end

  @impl true
  @spec init(state) :: {:ok, state}
  def init(state) do
    {:ok, state}
  end

  @impl true
  @spec handle_call({:register_peer, peer_id}, _from, state) :: {:reply, :ok, state} | {:reply, {:error, atom()}, state}
  def handle_call({:register_peer, peer}, _from, state) do
    if Protocol.valid_peer_id?(peer) do
      new_state = Map.put(state, :peers, MapSet.put(state.peers, peer))
      {:reply, :ok, new_state}
    else
      {:reply, {:error, :invalid_peer_id}, state}
    end
  end

  @impl true
  @spec handle_call({:unregister_peer, peer_id}, _from, state) :: {:reply, :ok, state} | {:reply, {:error, atom()}, state}
  def handle_call({:unregister_peer, peer}, _from, state) do
    if MapSet.member?(state.peers, peer) do
      new_state = Map.put(state, :peers, MapSet.delete(state.peers, peer))
      {:reply, :ok, new_state}
    else
      {:reply, {:error, :peer_not_found}, state}
    end
  end

  @impl true
  @spec handle_call({:broadcast, gossip_message}, _from, state) :: {:reply, :ok, state} | {:reply, {:error, atom()}, state}
  def handle_call({:broadcast, msg}, _from, state) do
    case Protocol.validate_msg(msg) do
      {:ok, valid_msg} ->
        Enum.each(MapSet.to_list(state.peers), fn peer ->
          send(peer, {:gossip_message, valid_msg})
        end)
        new_state = Map.put(state, :metrics, Map.update(state.metrics, :messages_sent, &(&1 + 1)))
        {:reply, :ok, new_state}
      {:error, reason} ->
        new_state = Map.put(state, :metrics, Map.update(state.metrics, :messages_dropped, &(&1 + 1)))
        {:reply, {:error, reason}, new_state}
    end
  end

  @impl true
  @spec handle_call({:send_to, peer_id, gossip_message}, _from, state) :: {:reply, :ok, state} | {:reply, {:error, atom()}, state}
  def handle_call({:send_to, peer, msg}, _from, state) do
    if MapSet.member?(state.peers, peer) do
      case Protocol.validate_msg(msg) do
        {:ok, valid_msg} ->
          send(peer, {:gossip_message, valid_msg})
          new_state = Map.put(state, :metrics, Map.update(state.metrics, :messages_sent, &(&1 + 1)))
          {:reply, :ok, new_state}
        {:error, reason} ->
          new_state = Map.put(state, :metrics, Map.update(state.metrics, :messages_dropped, &(&1 + 1)))
          {:reply, {:error, reason}, new_state}
      end
    else
      {:reply, {:error, :peer_not_found}, state}
    end
  end

  @impl true
  @spec handle_call(:peers, _from, state) :: {:reply, list(peer_id), state}
  def handle_call(:peers, _from, state) do
    {:reply, MapSet.to_list(state.peers), state}
  end

  @impl true
  @spec handle_call(:metrics, _from, state) :: {:reply, %{
          messages_sent: non_neg_integer(),
          messages_received: non_neg_integer(),
          messages_dropped: non_neg_integer()
        }, state}
  def handle_call(:metrics, _from, state) do
    {:reply, state.metrics, state}
  end

  @impl true
  @spec handle_call(:status, _from, state) :: {:reply, %{
          peers: list(peer_id),
          metrics: %{
            messages_sent: non_neg_integer(),
            messages_received: non_neg_integer(),
            messages_dropped: non_neg_integer()
          }
        }, state}
  def handle_call(:status, _from, state) do
    {:reply, %{peers: MapSet.to_list(state.peers), metrics: state.metrics}, state}
  end

  @impl true
  @spec handle_info({:gossip_message, gossip_message}, state) :: {:noreply, state}
  def handle_info({:gossip_message, msg}, state) do
    case Protocol.validate_msg(msg) do
      {:ok, valid_msg} ->
        case valid_msg.type do
          :tx ->
            Mempool.submit_tx(valid_msg.tx)
            new_state = Map.put(state, :metrics, Map.update(state.metrics, :messages_received, &(&1 + 1)))
            {:noreply, new_state}
          _ ->
            new_state = Map.put(state, :metrics, Map.update(state.metrics, :messages_received, &(&1 + 1)))
            {:noreply, new_state}
        end
      {:error, _reason} ->
        new_state = Map.put(state, :metrics, Map.update(state.metrics, :messages_dropped, &(&1 + 1)))
        {:noreply, new_state}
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
          discovered_peers: MapSet.t(peer_id)
        }

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, %{discovered_peers: MapSet.new()}, name: __MODULE__)
  end

  @doc """
  Discovers new peers and adds them to the gossip server.
  
  ## Examples

      iex> GossipNode.PeerDiscovery.discover_peers()
      :ok
  """
  @spec discover_peers() :: :ok | {:error, atom()}
  def discover_peers() do
    GenServer.call(__MODULE__, :discover_peers)
  end

  @doc """
  Returns the current list of discovered peers.
  
  ## Examples

      iex> GossipNode.PeerDiscovery.discovered_peers()
      ["peer1", "peer2", "peer3"]
  """
  @spec discovered_peers() :: list(peer_id)
  def discovered_peers() do
    GenServer.call(__MODULE__, :discovered_peers)
  end

  @impl true
  @spec init(state) :: {:ok, state}
  def init(state) do
    {:ok, state}
  end

  @impl true
  @spec handle_call(:discover_peers, _from, state) :: {:reply, :ok, state}
  def handle_call(:discover_peers, _from, state) do
    # Simulate peer discovery
    new_peers = ["peer1", "peer2", "peer3"]
    Enum.each(new_peers, fn peer ->
      GossipServer.register_peer(peer)
    end)
    new_state = Map.put(state, :discovered_peers, MapSet.new(new_peers))
    {:reply, :ok, new_state}
  end

  @impl true
  @spec handle_call(:discovered_peers, _from, state) :: {:reply, list(peer_id), state}
  def handle_call(:discovered_peers, _from, state) do
    {:reply, MapSet.to_list(state.discovered_peers), state}
  end
end

defmodule GossipNode.PeerConnectionManager do
  @moduledoc """
  The GossipNode PeerConnectionManager module.
  Handles peer connection management and message routing.
  """
  use GenServer

  alias GossipNode.GossipServer

  @type peer_id :: pid() | binary()
  @type gossip_message :: Protocol.gossip_message()
  @type state :: %{
          active_connections: MapSet.t(peer_id)
        }

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, %{active_connections: MapSet.new()}, name: __MODULE__)
  end

  @doc """
  Establishes a connection with a peer.
  
  ## Examples

      iex> GossipNode.PeerConnectionManager.connect("peer1")
      :ok
  """
  @spec connect(peer_id) :: :ok | {:error, atom()}
  def connect(peer) do
    GenServer.call(__MODULE__, {:connect, peer})
  end

  @doc """
  Disconnects from a peer.
  
  ## Examples

      iex> GossipNode.PeerConnectionManager.disconnect("peer1")
      :ok
  """
  @spec disconnect(peer_id) :: :ok | {:error, atom()}
  def disconnect(peer) do
    GenServer.call(__MODULE__, {:disconnect, peer})
  end

  @doc """
  Sends a gossip message to a specific peer.
  
  ## Examples

      iex> GossipNode.PeerConnectionManager.send_to("peer1", %{type: :tx, hash: "abc123", tx: %{from: "alice", to: "bob", amount: 100}, ttl: 5})
      :ok
  """
  @spec send_to(peer_id, gossip_message) :: :ok | {:error, atom()}
  def send_to(peer, msg) do
    GenServer.call(__MODULE__, {:send_to, peer, msg})
  end

  @doc """
  Returns the current list of active connections.
  
  ## Examples

      iex> GossipNode.PeerConnectionManager.active_connections()
      ["peer1", "peer2", "peer3"]
  """
  @spec active_connections() :: list(peer_id)
  def active_connections() do
    GenServer.call(__MODULE__, :active_connections)
  end

  @impl true
  @spec init(state) :: {:ok, state}
  def init(state) do
    {:ok, state}
  end

  @impl true
  @spec handle_call({:connect, peer_id}, _from, state) :: {:reply, :ok, state} | {:reply, {:error, atom()}, state}
  def handle_call({:connect, peer}, _from, state) do
    if MapSet.member?(state.active_connections, peer) do
      {:reply, {:error, :connection_already_exists}, state}
    else
      new_state = Map.put(state, :active_connections, MapSet.put(state.active_connections, peer))
      {:reply, :ok, new_state}
    end
  end

  @impl true
  @spec handle_call({:disconnect, peer_id}, _from, state) :: {:reply, :ok, state} | {:reply, {:error, atom()}, state}
  def handle_call({:disconnect, peer}, _from, state) do
    if MapSet.member?(state.active_connections, peer) do
      new_state = Map.put(state, :active_connections, MapSet.delete(state.active_connections, peer))
      {:reply, :ok, new_state}
    else
      {:reply, {:error, :connection_not_found}, state}
    end
  end

  @impl true
  @spec handle_call({:send_to, peer_id, gossip_message}, _from, state) :: {:reply, :ok, state} | {:reply, {:error, atom()}, state}
  def handle_call({:send_to, peer, msg}, _from, state) do
    if MapSet.member?(state.active_connections, peer) do
      GossipServer.send_to(peer, msg)
      {:reply, :ok, state}
    else
      {:reply, {:error, :connection_not_found}, state}
    end
  end

  @impl true
  @spec handle_call(:active_connections, _from, state) :: {:reply, list(peer_id), state}
  def handle_call(:active_connections, _from, state) do
    {:reply, MapSet.to_list(state.active_connections), state}
  end
end

defmodule GossipNode.PeerSampling do
  @moduledoc """
  The GossipNode PeerSampling module.
  Handles peer sampling and selection for message broadcasting.
  """
  use GenServer

  alias GossipNode.GossipServer

  @type peer_id :: pid() | binary()
  @type state :: %{
          sample_size: non_neg_integer()
        }

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, %{sample_size: 3}, name: __MODULE__)
  end

  @doc """
  Samples a subset of peers for message broadcasting.
  
  ## Examples

      iex> GossipNode.PeerSampling.sample_peers()
      ["peer1", "peer2", "peer3"]
  """
  @spec sample_peers() :: list(peer_id)
  def sample_peers() do
    GenServer.call(__MODULE__, :sample_peers)
  end

  @doc """
  Sets the sample size for peer sampling.
  
  ## Examples

      iex> GossipNode.PeerSampling.set_sample_size(5)
      :ok
  """
  @spec set_sample_size(non_neg_integer()) :: :ok | {:error, atom()}
  def set_sample_size(size) do
    GenServer.call(__MODULE__, {:set_sample_size, size})
  end

  @doc """
  Returns the current sample size.
  
  ## Examples

      iex> GossipNode.PeerSampling.sample_size()
      3
  """
  @spec sample_size() :: non_neg_integer()
  def sample_size() do
    GenServer.call(__MODULE__, :sample_size)
  end

  @impl true
  @spec init(state) :: {:ok, state}
  def init(state) do
    {:ok, state}
  end

  @impl true
  @spec handle_call(:sample_peers, _from, state) :: {:reply, list(peer_id), state}
  def handle_call(:sample_peers, _from, state) do
    peers = GossipServer.peers()
    sample = Enum.take(peers, state.sample_size)
    {:reply, sample, state}
  end

  @impl true
  @spec handle_call({:set_sample_size, non_neg_integer()}, _from, state) :: {:reply, :ok, state} | {:reply, {:error, atom()}, state}
  def handle_call({:set_sample_size, size}, _from, state) do
    if size >= 0 do
      new_state = Map.put(state, :sample_size, size)
      {:reply, :ok, new_state}
    else
      {:reply, {:error, :invalid_sample_size}, state}
    end
  end

  @impl true
  @spec handle_call(:sample_size, _from, state) :: {:reply, non_neg_integer(), state}
  def handle_call(:sample_size, _from, state) do
    {:reply, state.sample_size, state}
  end
end

defmodule GossipNode.AntiEntropy do
  @moduledoc """
  The GossipNode AntiEntropy module.
  Handles periodic synchronization of transaction mempools between peers.
  """
  use GenServer

  alias GossipNode.GossipServer
  alias GossipNode.Mempool

  @type peer_id :: pid() | binary()
  @type tx_hash :: binary()
  @type state :: %{
          sync_interval: non_neg_integer()
        }

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, %{sync_interval: 60000}, name: __MODULE__)
  end

  @doc """
  Starts the anti-entropy synchronization process.
  
  ## Examples

      iex> GossipNode.AntiEntropy.start_sync()
      :ok
  """
  @spec start_sync() :: :ok | {:error, atom()}
  def start_sync() do
    GenServer.call(__MODULE__, :start_sync)
  end

  @doc """
  Stops the anti-entropy synchronization process.
  
  ## Examples

      iex> GossipNode.AntiEntropy.stop_sync()
      :ok
  """
  @spec stop_sync() :: :ok | {:error, atom()}
  def stop_sync() do
    GenServer.call(__MODULE__, :stop_sync)
  end

  @doc """
  Sets the synchronization interval.
  
  ## Examples

      iex> GossipNode.AntiEntropy.set_sync_interval(30000)
      :ok
  """
  @spec set_sync_interval(non_neg_integer()) :: :ok | {:error, atom()}
  def set_sync_interval(interval) do
    GenServer.call(__MODULE__, {:set_sync_interval, interval})
  end

  @doc """
  Returns the current synchronization interval.
  
  ## Examples

      iex> GossipNode.AntiEntropy.sync_interval()
      60000
  """
  @spec sync_interval() :: non_neg_integer()
  def sync_interval() do
    GenServer.call(__MODULE__, :sync_interval)
  end

  @impl true
  @spec init(state) :: {:ok, state}
  def init(state) do
    {:ok, state}
  end

  @impl true
  @spec handle_call(:start_sync, _from, state) :: {:reply, :ok, state}
  def handle_call(:start_sync, _from, state) do
    Process.send_after(self(), :sync, state.sync_interval)
    {:reply, :ok, state}
  end

  @impl true
  @spec handle_call(:stop_sync, _from, state) :: {:reply, :ok, state}
  def handle_call(:stop_sync, _from, state) do
    Process.cancel_timer(:sync)
    {:reply, :ok, state}
  end

  @impl true
  @spec handle_call({:set_sync_interval, non_neg_integer()}, _from, state) :: {:reply, :ok, state} | {:reply, {:error, atom()}, state}
  def handle_call({:set_sync_interval, interval}, _from, state) do
    if interval >= 0 do
      new_state = Map.put(state, :sync_interval, interval)
      {:reply, :ok, new_state}
    else
      {:reply, {:error, :invalid_sync_interval}, state}
    end
  end

  @impl true
  @spec handle_call(:sync_interval, _from, state) :: {:reply, non_neg_integer(), state}
  def handle_call(:sync_interval, _from, state) do
    {:reply, state.sync_interval, state}
  end

  @impl true
  @spec handle_info(:sync, state) :: {:noreply, state}
  def handle_info(:sync, state) do
    peers = GossipServer.peers()
    local_hashes = Mempool.tx_hashes()

    Enum.each(peers, fn peer ->
      remote_hashes = GossipServer.send_to(peer, %{type: :digest, sender: self(), tx_hashes: local_hashes})
      missing_hashes = Enum.reject(local_hashes, fn hash -> Enum.member?(remote_hashes, hash) end)
      Enum.each(missing_hashes, fn hash ->
        tx = GossipServer.send_to(peer, %{type: :tx_request, sender: self(), hash: hash})
        Mempool.submit_tx(tx)
      end)
    end)

    Process.send_after(self(), :sync, state.sync_interval)
    {:noreply, state}
  end
end

defmodule GossipNode.PeerScoring do
  @moduledoc """
  The GossipNode PeerScoring module.
  Handles peer scoring and reputation management.
  """
  use GenServer

  alias GossipNode.GossipServer

  @type peer_id :: pid() | binary()
  @type score :: integer()
  @type state :: %{
          peer_scores: Map.new(peer_id, score)
        }

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, %{peer_scores: Map.new()}, name: __MODULE__)
  end

  @doc """
  Increases the score of a peer.
  
  ## Examples

      iex> GossipNode.PeerScoring.increase_score("peer1")
      :ok
  """
  @spec increase_score(peer_id) :: :ok | {:error, atom()}
  def increase_score(peer) do
    GenServer.call(__MODULE__, {:increase_score, peer})
  end

  @doc """
  Decreases the score of a peer.
  
  ## Examples

      iex> GossipNode.PeerScoring.decrease_score("peer1")
      :ok
  """
  @spec decrease_score(peer_id) :: :ok | {:error, atom()}
  def decrease_score(peer) do
    GenServer.call(__MODULE__, {:decrease_score, peer})
  end

  @doc """
  Returns the score of a peer.
  
  ## Examples

      iex> GossipNode.PeerScoring.get_score("peer1")
      10
  """
  @spec get_score(peer_id) :: integer() | {:error, atom()}
  def get_score(peer) do
    GenServer.call(__MODULE__, {:get_score, peer})
  end

  @doc """
  Returns the scores of all peers.
  
  ## Examples

      iex> GossipNode.PeerScoring.get_scores()
      %{"peer1" => 10, "peer2" => 5, "peer3" => 8}
  """
  @spec get_scores() :: Map.t(peer_id, score)
  def get_scores() do
    GenServer.call(__MODULE__, :get_scores)
  end

  @impl true
  @spec init(state) :: {:ok, state}
  def init(state) do
    {:ok, state}
  end

  @impl true
  @spec handle_call({:increase_score, peer_id}, _from, state) :: {:reply, :ok, state} | {:reply, {:error, atom()}, state}
  def handle_call({:increase_score, peer}, _from, state) do
    if Map.has_key?(state.peer_scores, peer) do
      new_score = Map.get(state.peer_scores, peer) + 1
      new_state = Map.put(state, :peer_scores, Map.put(state.peer_scores, peer, new_score))
      {:reply, :ok, new_state}
    else
      {:reply, {:error, :peer_not_found}, state}
    end
  end

  @impl true
  @spec handle_call({:decrease_score, peer_id}, _from, state) :: {:reply, :ok, state} | {:reply, {:error, atom()}, state}
  def handle_call({:decrease_score, peer}, _from, state) do
    if Map.has_key?(state.peer_scores, peer) do
      new_score = Map.get(state.peer_scores, peer) - 1
      new_state = Map.put(state, :peer_scores, Map.put(state.peer_scores, peer, new_score))
      {:reply, :ok, new_state}
    else
      {:reply, {:error, :peer_not_found}, state}
    end
  end

  @impl true
  @spec handle_call({:get_score, peer_id}, _from, state) :: {:reply, integer(), state} | {:reply, {:error, atom()}, state}
  def handle_call({:get_score, peer}, _from, state) do
    if Map.has_key?(state.peer_scores, peer) do
      {:reply, Map.get(state.peer_scores, peer), state}
    else
      {:reply, {:error, :peer_not_found}, state}
    end
  end

  @impl true
  @spec handle_call(:get_scores, _from, state) :: {:reply, Map.t(peer_id, score), state}
  def handle_call(:get_scores, _from, state) do
    {:reply, state.peer_scores, state}
  end
end
