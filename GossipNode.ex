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

  @type msg_request :: %{
          required(:type) => :request,
          required(:sender) => peer_id(),
          required(:tx_hashes) => list(tx_hash())
        }

  @type gossip_message :: msg_tx() | msg_ping() | msg_pong() | msg_peers() | msg_digest() | msg_request()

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

  def validate_msg(%{type: :request} = msg) do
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
  Handles transaction validation, deduplication, 
  """
  use GenServer

  @type tx_hash :: binary()
  @type tx_payload :: %{
          required(:from) => binary(),
          required(:to) => binary(),
          required(:amount) => non_neg_integer(),
          required(:nonce) => non_neg_integer(),
          optional(:signature) => binary(),
          optional(:data) => binary()
        }

  @type tx_entry :: %{
          required(:hash) => tx_hash(),
          required(:tx) => tx_payload(),
          required(:ttl) => pos_integer(),
          required(:timestamp) => non_neg_integer()
        }

  @type mempool_state :: %{
          required(:transactions) => map(tx_hash(), tx_entry()),
          required(:count) => non_neg_integer()
        }

  @impl true
  def init(_args) do
    {:ok, %{transactions: %{}, count: 0}}
  end

  @impl true
  def handle_call(:add_tx, from, state = %{transactions: txs, count: count}) do
    case GossipNode.Protocol.validate_msg(from) do
      {:ok, %{type: :tx, hash: hash, tx: tx, ttl: ttl}} ->
        if Map.has_key?(txs, hash) do
          {:reply, :already_exists, state}
        else
          new_txs = Map.put(txs, hash, %{hash: hash, tx: tx, ttl: ttl, timestamp: System.system_time(:second)})
          new_state = %{transactions: new_txs, count: count + 1}
          {:reply, :ok, new_state}
        end
      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  def handle_call(:get_tx, hash, state = %{transactions: txs}) do
    case Map.fetch(txs, hash) do
      {:ok, tx} ->
        {:reply, tx, state}
      :error ->
        {:reply, nil, state}
    end
  end

  def handle_call(:get_txs, _from, state = %{transactions: txs}) do
    {:reply, Map.values(txs), state}
  end

  def handle_call(:remove_tx, hash, state = %{transactions: txs, count: count}) do
    case Map.pop(txs, hash) do
      {:ok, new_txs} ->
        new_state = %{transactions: new_txs, count: count - 1}
        {:reply, :ok, new_state}
      :error ->
        {:reply, :not_found, state}
    end
  end

  def handle_info(:timeout, state = %{transactions: txs, count: count}) do
    now = System.system_time(:second)
    expired = Map.filter(txs, fn {_, %{ttl: ttl, timestamp: timestamp}} ->
      now - timestamp > ttl
    end)

    new_txs = Map.reject(txs, fn {_, %{ttl: ttl, timestamp: timestamp}} ->
      now - timestamp > ttl
    end)

    new_state = %{transactions: new_txs, count: count - Map.size(expired)}
    {:noreply, new_state}
  end

  def handle_info(:gc, state = %{transactions: txs, count: count}) do
    now = System.system_time(:second)
    expired = Map.filter(txs, fn {_, %{ttl: ttl, timestamp: timestamp}} ->
      now - timestamp > ttl
    end)

    new_txs = Map.reject(txs, fn {_, %{ttl: ttl, timestamp: timestamp}} ->
      now - timestamp > ttl
    end)

    new_state = %{transactions: new_txs, count: count - Map.size(expired)}
    {:noreply, new_state}
  end
end

defmodule GossipNode.GossipServer do
  @moduledoc """
  The GossipNode GossipServer module.
  Handles peer-to-peer gossip communication, message broadcasting, and peer management.
  """
  use GenServer

  @type peer_id :: pid() | binary()
  @type gossip_message :: GossipNode.Protocol.gossip_message()

  @impl true
  def init(_args) do
    {:ok, %{peers: %{}, connections: %{}}}
  end

  @impl true
  def handle_call(:connect, peer_id, state = %{peers: peers, connections: connections}) do
    if Map.has_key?(peers, peer_id) do
      {:reply, :already_connected, state}
    else
      new_peers = Map.put(peers, peer_id, peer_id)
      new_connections = Map.put(connections, peer_id, :connected)
      new_state = %{peers: new_peers, connections: new_connections}
      {:reply, :ok, new_state}
    end
  end

  def handle_call(:disconnect, peer_id, state = %{peers: peers, connections: connections}) do
    case Map.pop(peers, peer_id) do
      {:ok, new_peers} ->
        new_connections = Map.delete(connections, peer_id)
        new_state = %{peers: new_peers, connections: new_connections}
        {:reply, :ok, new_state}
      :error ->
        {:reply, :not_connected, state}
    end
  end

  def handle_call(:broadcast, msg, state = %{peers: peers}) do
    case GossipNode.Protocol.validate_msg(msg) do
      {:ok, valid_msg} ->
        Enum.each(peers, fn peer_id ->
          send(peer_id, {:gossip, valid_msg})
        end)
        {:reply, :ok, state}
      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  def handle_info({:gossip, msg}, state) do
    case GossipNode.Protocol.validate_msg(msg) do
      {:ok, valid_msg} ->
        {:noreply, state}
      {:error, reason} ->
        {:noreply, state}
    end
  end
end

defmodule GossipNode.PeerDiscovery do
  @moduledoc """
  The GossipNode PeerDiscovery module.
  Handles peer discovery and connection management.
  """
  use GenServer

  @type peer_id :: pid() | binary()

  @impl true
  def init(_args) do
    {:ok, %{peers: %{}}}
  end

  @impl true
  def handle_call(:add_peer, peer_id, state = %{peers: peers}) do
    if Map.has_key?(peers, peer_id) do
      {:reply, :already_exists, state}
    else
      new_peers = Map.put(peers, peer_id, peer_id)
      new_state = %{peers: new_peers}
      {:reply, :ok, new_state}
    end
  end

  def handle_call(:remove_peer, peer_id, state = %{peers: peers}) do
    case Map.pop(peers, peer_id) do
      {:ok, new_peers} ->
        new_state = %{peers: new_peers}
        {:reply, :ok, new_state}
      :error ->
        {:reply, :not_found, state}
    end
  end

  def handle_call(:get_peers, _from, state = %{peers: peers}) do
    {:reply, Map.values(peers), state}
  end
end

defmodule GossipNode.PeerConnectionManager do
  @moduledoc """
  The GossipNode PeerConnectionManager module.
  Handles peer connection management and monitoring.
  """
  use GenServer

  @type peer_id :: pid() | binary()

  @impl true
  def init(_args) do
    {:ok, %{connections: %{}}}
  end

  @impl true
  def handle_call(:connect, peer_id, state = %{connections: connections}) do
    if Map.has_key?(connections, peer_id) do
      {:reply, :already_connected, state}
    else
      new_connections = Map.put(connections, peer_id, :connected)
      new_state = %{connections: new_connections}
      {:reply, :ok, new_state}
    end
  end

  def handle_call(:disconnect, peer_id, state = %{connections: connections}) do
    case Map.pop(connections, peer_id) do
      {:ok, new_connections} ->
        new_state = %{connections: new_connections}
        {:reply, :ok, new_state}
      :error ->
        {:reply, :not_connected, state}
    end
  end

  def handle_call(:get_connections, _from, state = %{connections: connections}) do
    {:reply, Map.keys(connections), state}
  end
end

defmodule GossipNode.PeerSampling do
  @moduledoc """
  The GossipNode PeerSampling module.
  Handles peer sampling and selection for gossip propagation.
  """
  use GenServer

  @type peer_id :: pid() | binary()

  @impl true
  def init(_args) do
    {:ok, %{peers: %{}}}
  end

  @impl true
  def handle_call(:add_peer, peer_id, state = %{peers: peers}) do
    if Map.has_key?(peers, peer_id) do
      {:reply, :already_exists, state}
    else
      new_peers = Map.put(peers, peer_id, peer_id)
      new_state = %{peers: new_peers}
      {:reply, :ok, new_state}
    end
  end

  def handle_call(:remove_peer, peer_id, state = %{peers: peers}) do
    case Map.pop(peers, peer_id) do
      {:ok, new_peers} ->
        new_state = %{peers: new_peers}
        {:reply, :ok, new_state}
      :error ->
        {:reply, :not_found, state}
    end
  end

  def handle_call(:sample_peers, count, state = %{peers: peers}) do
    sampled_peers = Enum.take(Map.values(peers), count)
    {:reply, sampled_peers, state}
  end
end

defmodule GossipNode.AntiEntropy do
  @moduledoc """
  The GossipNode AntiEntropy module.
  Handles anti-entropy mechanisms to ensure consistent state across peers.
  """
  use GenServer

  @type peer_id :: pid() | binary()
  @type tx_hash :: binary()

  @impl true
  def init(_args) do
    {:ok, %{peers: %{}}}
  end

  @impl true
  def handle_call(:add_peer, peer_id, state = %{peers: peers}) do
    if Map.has_key?(peers, peer_id) do
      {:reply, :already_exists, state}
    else
      new_peers = Map.put(peers, peer_id, peer_id)
      new_state = %{peers: new_peers}
      {:reply, :ok, new_state}
    end
  end

  def handle_call(:remove_peer, peer_id, state = %{peers: peers}) do
    case Map.pop(peers, peer_id) do
      {:ok, new_peers} ->
        new_state = %{peers: new_peers}
        {:reply, :ok, new_state}
      :error ->
        {:reply, :not_found, state}
    end
  end

  def handle_call(:sync, peer_id, state) do
    if Map.has_key?(state.peers, peer_id) do
      send(peer_id, {:sync_request, self()})
      {:reply, :ok, state}
    else
      {:reply, :not_connected, state}
    end
  end

  def handle_info({:sync_request, from}, state) do
    send(from, {:sync_response, self(), Map.keys(state.peers)})
    {:noreply, state}
  end

  def handle_info({:sync_response, from, tx_hashes}, state) do
    {:noreply, state}
  end
end

defmodule GossipNode.PeerScoring do
  @moduledoc """
  The GossipNode PeerScoring module.
  Handles peer scoring and reputation management.
  """
  use GenServer

  @type peer_id :: pid() | binary()
  @type score :: non_neg_integer()

  @impl true
  def init(_args) do
    {:ok, %{scores: %{}}}
  end

  @impl true
  def handle_call(:add_peer, peer_id, state = %{scores: scores}) do
    if Map.has_key?(scores, peer_id) do
      {:reply, :already_exists, state}
    else
      new_scores = Map.put(scores, peer_id, 0)
      new_state = %{scores: new_scores}
      {:reply, :ok, new_state}
    end
  end

  def handle_call(:remove_peer, peer_id, state = %{scores: scores}) do
    case Map.pop(scores, peer_id) do
      {:ok, new_scores} ->
        new_state = %{scores: new_scores}
        {:reply, :ok, new_state}
      :error ->
        {:reply, :not_found, state}
    end
  end

  def handle_call(:update_score, {peer_id, delta}, state = %{scores: scores}) do
    case Map.fetch(scores, peer_id) do
      {:ok, current_score} ->
        new_score = current_score + delta
        new_scores = Map.put(scores, peer_id, new_score)
        new_state = %{scores: new_scores}
        {:reply, :ok, new_state}
      :error ->
        {:reply, :not_found, state}
    end
  end

  def handle_call(:get_score, peer_id, state = %{scores: scores}) do
    case Map.fetch(scores, peer_id) do
      {:ok, score} ->
        {:reply, score, state}
      :error ->
        {:reply, nil, state}
    end
  end
end

defmodule GossipNode.Supervisor do
  @moduledoc """
  The GossipNode Supervisor module.
  Handles supervision of all GossipNode processes with appropriate restart strategies.
  """
  use Supervisor

  @impl true
  def init(_args) do
    children = [
      {GossipNode.Mempool, [], restart: :temporary, shutdown: 5000, type: :worker},
      {GossipNode.GossipServer, [], restart: :temporary, shutdown: 5000, type: :worker},
      {GossipNode.PeerDiscovery, [], restart: :temporary, shutdown: 5000, type: :worker},
      {GossipNode.PeerConnectionManager, [], restart: :temporary, shutdown: 5000, type: :worker},
      {GossipNode.PeerSampling, [], restart: :temporary, shutdown: 5000, type: :worker},
      {GossipNode.AntiEntropy, [], restart: :temporary, shutdown: 5000, type: :worker},
      {GossipNode.PeerScoring, [], restart: :temporary, shutdown: 5000, type: :worker}
    ]

    Supervisor.init(children, strategy: :one_for_one)
  end
end

defmodule GossipNode.DynamicSupervisor do
  @moduledoc """
  The GossipNode DynamicSupervisor module.
  Handles dynamic supervision of GossipNode processes with appropriate restart strategies.
  """
  use DynamicSupervisor

  @impl true
  def init(_args) do
    children = [
      {GossipNode.Mempool, [], restart: :temporary, shutdown: 5000, type: :worker},
      {GossipNode.GossipServer, [], restart: :temporary, shutdown: 5000, type: :worker},
      {GossipNode.PeerDiscovery, [], restart: :temporary, shutdown: 5000, type: :worker},
      {GossipNode.PeerConnectionManager, [], restart: :temporary, shutdown: 5000, type: :worker},
      {GossipNode.PeerSampling, [], restart: :temporary, shutdown: 5000, type: :worker},
      {GossipNode.AntiEntropy, [], restart: :temporary, shutdown: 5000, type: :worker},
      {GossipNode.PeerScoring, [], restart: :temporary, shutdown: 5000, type: :worker}
    ]

    DynamicSupervisor.init(children, strategy: :one_for_one)
  end

  @impl true
  def start_link(_args) do
    DynamicSupervisor.start_link(__MODULE__, :ok, name: __MODULE__)
  end

  @impl true
  def start_child(module, args) do
    DynamicSupervisor.start_child(__MODULE__, {module, args})
  end

  @impl true
  def terminate_child(pid, reason) do
    DynamicSupervisor.terminate_child(__MODULE__, pid, reason)
  end

  @impl true
  def delete_child(pid) do
    DynamicSupervisor.delete_child(__MODULE__, pid)
  end
end
