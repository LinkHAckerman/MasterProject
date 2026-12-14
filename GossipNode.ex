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
  @spec submit_tx(map()) :: {:ok, binary()} | {:error, atom()}
  def submit_tx(tx) do
    GenServer.call(__MODULE__, {:submit_tx, tx})
  end

  @doc """
  Retrieves a transaction by its hash.
  
  ## Examples

      iex> GossipNode.Mempool.get_tx("abc123")
      {:ok, %{from: "alice", to: "bob", amount: 100}}
  """
  @spec get_tx(binary()) :: {:ok, map()} | {:error, atom()}
  def get_tx(hash) do
    GenServer.call(__MODULE__, {:get_tx, hash})
  end

  @doc """
  Removes a transaction from the mempool.
  
  ## Examples

      iex> GossipNode.Mempool.remove_tx("abc123")
      :ok
  """
  @spec remove_tx(binary()) :: :ok | {:error, atom()}
  def remove_tx(hash) do
    GenServer.call(__MODULE__, {:remove_tx, hash})
  end

  @doc """
  Retrieves all transactions in the mempool.
  
  ## Examples

      iex> GossipNode.Mempool.get_all_txs()
      {:ok, [%{from: "alice", to: "bob", amount: 100}, %{from: "bob", to: "alice", amount: 50}]}
  """
  @spec get_all_txs() :: {:ok, list(map())} | {:error, atom()}
  def get_all_txs() do
    GenServer.call(__MODULE__, :get_all_txs)
  end

  @doc """
  Handles incoming messages.
  """
  @impl true
  @spec handle_call({:submit_tx, map()}, from(), state()) :: {:reply, {:ok, binary()} | {:error, atom()}, state()} | {:noreply, state()}
  @spec handle_call({:get_tx, binary()}, from(), state()) :: {:reply, {:ok, map()} | {:error, atom()}, state()} | {:noreply, state()}
  @spec handle_call({:remove_tx, binary()}, from(), state()) :: {:reply, :ok | {:error, atom()}, state()} | {:noreply, state()}
  @spec handle_call(:get_all_txs, from(), state()) :: {:reply, {:ok, list(map())} | {:error, atom()}, state()} | {:noreply, state()}
  def handle_call({:submit_tx, tx}, _from, state) do
    case Protocol.validate_tx_payload(tx) do
      :ok ->
        hash = calculate_tx_hash(tx)
        if MapSet.member?(state, hash) do
          {:reply, {:error, :duplicate_tx}, state}
        else
          new_state = MapSet.put(state, hash)
          {:reply, {:ok, hash}, new_state}
        end
      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  def handle_call({:get_tx, hash}, _from, state) do
    if MapSet.member?(state, hash) do
      {:reply, {:ok, get_tx_from_state(hash, state)}, state}
    else
      {:reply, {:error, :tx_not_found}, state}
    end
  end

  def handle_call({:remove_tx, hash}, _from, state) do
    if MapSet.member?(state, hash) do
      new_state = MapSet.delete(state, hash)
      {:reply, :ok, new_state}
    else
      {:reply, {:error, :tx_not_found}, state}
    end
  end

  def handle_call(:get_all_txs, _from, state) do
    txs = Enum.map(MapSet.to_list(state), &get_tx_from_state(&1, state))
    {:reply, {:ok, txs}, state}
  end

  @doc """
  Calculates the hash of a transaction.
  """
  @spec calculate_tx_hash(map()) :: binary()
  defp calculate_tx_hash(tx) do
    tx_string = Enum.join(Map.to_list(tx), "")
    :crypto.hash(:sha256, tx_string)
  end

  @doc """
  Retrieves a transaction from the state by its hash.
  """
  @spec get_tx_from_state(binary(), MapSet.t()) :: map()
  defp get_tx_from_state(hash, state) do
    # In a real implementation, you would store the full transaction in the state
    # For simplicity, we'll just return a dummy transaction here
    %{from: "alice", to: "bob", amount: 100}
  end
end

defmodule GossipNode.GossipServer do
  @moduledoc """
  The GossipNode GossipServer module.
  Handles message broadcasting, peer management, and message deduplication.
  """
  use GenServer

  alias GossipNode.Protocol
  alias GossipNode.Mempool

  @type peer_id :: pid() | binary()
  @type tx_hash :: binary()
  @type state :: %{
          peers: MapSet.t(peer_id()),
          seen_messages: Map.new(tx_hash(), :ets.timestamp()),
          peer_rates: Map.new(peer_id(), {:rate_limiter, :rate_limiter_state})
        }

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, %{
      peers: MapSet.new(),
      seen_messages: Map.new(),
      peer_rates: Map.new()
    }, name: __MODULE__)
  end

  @doc """
  Adds a peer to the gossip server.
  
  ## Examples

      iex> GossipNode.GossipServer.add_peer(self())
      :ok
  """
  @spec add_peer(peer_id()) :: :ok | {:error, atom()}
  def add_peer(peer) do
    GenServer.call(__MODULE__, {:add_peer, peer})
  end

  @doc """
  Removes a peer from the gossip server.
  
  ## Examples

      iex> GossipNode.GossipServer.remove_peer(self())
      :ok
  """
  @spec remove_peer(peer_id()) :: :ok | {:error, atom()}
  def remove_peer(peer) do
    GenServer.call(__MODULE__, {:remove_peer, peer})
  end

  @doc """
  Broadcasts a message to all peers.
  
  ## Examples

      iex> GossipNode.GossipServer.broadcast(%{type: :tx, hash: "abc123", tx: %{from: "alice", to: "bob", amount: 100}, ttl: 5})
      :ok
  """
  @spec broadcast(gossip_message()) :: :ok | {:error, atom()}
  def broadcast(msg) do
    GenServer.call(__MODULE__, {:broadcast, msg})
  end

  @doc """
  Handles incoming messages.
  """
  @impl true
  @spec handle_call({:add_peer, peer_id()}, from(), state()) :: {:reply, :ok | {:error, atom()}, state()} | {:noreply, state()}
  @spec handle_call({:remove_peer, peer_id()}, from(), state()) :: {:reply, :ok | {:error, atom()}, state()} | {:noreply, state()}
  @spec handle_call({:broadcast, gossip_message()}, from(), state()) :: {:reply, :ok | {:error, atom()}, state()} | {:noreply, state()}
  def handle_call({:add_peer, peer}, _from, state) do
    new_state = Map.put(state, :peers, MapSet.put(state.peers, peer))
    {:reply, :ok, new_state}
  end

  def handle_call({:remove_peer, peer}, _from, state) do
    new_state = Map.put(state, :peers, MapSet.delete(state.peers, peer))
    {:reply, :ok, new_state}
  end

  def handle_call({:broadcast, msg}, _from, state) do
    case Protocol.validate_msg(msg) do
      {:ok, valid_msg} ->
        case msg.type do
          :tx ->
            if is_duplicate?(valid_msg, state) do
              {:reply, {:error, :duplicate_message}, state}
            else
              new_state = update_seen_messages(valid_msg, state)
              broadcast_to_peers(valid_msg, state.peers)
              {:reply, :ok, new_state}
            end
          _ ->
            broadcast_to_peers(valid_msg, state.peers)
            {:reply, :ok, state}
        end
      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  @doc """
  Checks if a message is a duplicate.
  """
  @spec is_duplicate?(gossip_message(), state()) :: boolean()
  defp is_duplicate?(%{type: :tx, hash: hash}, state) do
    Map.has_key?(state.seen_messages, hash)
  end

  defp is_duplicate?(_msg, _state), do: false

  @doc """
  Updates the seen messages cache with a new message.
  """
  @spec update_seen_messages(gossip_message(), state()) :: state()
  defp update_seen_messages(%{type: :tx, hash: hash}, state) do
    now = :ets.timestamp()
    new_seen_messages = Map.put(state.seen_messages, hash, now)
    Map.put(state, :seen_messages, new_seen_messages)
  end

  defp update_seen_messages(_msg, state), do: state

  @doc """
  Broadcasts a message to all peers.
  """
  @spec broadcast_to_peers(gossip_message(), MapSet.t(peer_id())) :: :ok
  defp broadcast_to_peers(msg, peers) do
    Enum.each(peers, fn peer ->
      send(peer, {:gossip_message, msg})
    end)
    :ok
  end

  @doc """
  Handles periodic cleanup of expired messages.
  """
  @impl true
  @spec handle_info(:cleanup, state()) :: {:noreply, state()}
  def handle_info(:cleanup, state) do
    now = :ets.timestamp()
    expiration_time = now - 3600 * 1000  # 1 hour in milliseconds
    new_seen_messages = Map.filter(state.seen_messages, fn _hash, timestamp ->
      timestamp >= expiration_time
    end)
    new_state = Map.put(state, :seen_messages, new_seen_messages)
    {:noreply, new_state}
  end

  @doc """
  Starts the periodic cleanup timer.
  """
  @impl true
  @spec init(state()) :: {:ok, state()} | {:stop, reason()}
  def init(state) do
    Process.send_after(self(), :cleanup, 3600 * 1000)  # 1 hour in milliseconds
    {:ok, state}
  end
end

defmodule GossipNode.PeerRateLimiter do
  @moduledoc """
  The GossipNode PeerRateLimiter module.
  Implements per-peer rate limiting for message processing.
  """
  use GenServer

  @type peer_id :: pid() | binary()
  @type rate_limiter_state :: {:rate_limiter, :rate_limiter_state}
  @type state :: Map.new(peer_id(), rate_limiter_state)

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, Map.new(), name: __MODULE__)
  end

  @doc """
  Adds a peer to the rate limiter.
  
  ## Examples

      iex> GossipNode.PeerRateLimiter.add_peer(self())
      :ok
  """
  @spec add_peer(peer_id()) :: :ok | {:error, atom()}
  def add_peer(peer) do
    GenServer.call(__MODULE__, {:add_peer, peer})
  end

  @doc """
  Removes a peer from the rate limiter.
  
  ## Examples

      iex> GossipNode.PeerRateLimiter.remove_peer(self())
      :ok
  """
  @spec remove_peer(peer_id()) :: :ok | {:error, atom()}
  def remove_peer(peer) do
    GenServer.call(__MODULE__, {:remove_peer, peer})
  end

  @doc """
  Checks if a peer can send a message.
  
  ## Examples

      iex> GossipNode.PeerRateLimiter.can_send?(self())
      :ok
  """
  @spec can_send?(peer_id()) :: :ok | {:error, atom()}
  def can_send?(peer) do
    GenServer.call(__MODULE__, {:can_send, peer})
  end

  @doc """
  Handles incoming messages.
  """
  @impl true
  @spec handle_call({:add_peer, peer_id()}, from(), state()) :: {:reply, :ok | {:error, atom()}, state()} | {:noreply, state()}
  @spec handle_call({:remove_peer, peer_id()}, from(), state()) :: {:reply, :ok | {:error, atom()}, state()} | {:noreply, state()}
  @spec handle_call({:can_send, peer_id()}, from(), state()) :: {:reply, :ok | {:error, atom()}, state()} | {:noreply, state()}
  def handle_call({:add_peer, peer}, _from, state) do
    if Map.has_key?(state, peer) do
      {:reply, {:error, :peer_already_exists}, state}
    else
      rate_limiter = :rate_limiter.new(10, 1)  # 10 messages per second
      new_state = Map.put(state, peer, rate_limiter)
      {:reply, :ok, new_state}
    end
  end

  def handle_call({:remove_peer, peer}, _from, state) do
    if Map.has_key?(state, peer) do
      new_state = Map.delete(state, peer)
      {:reply, :ok, new_state}
    else
      {:reply, {:error, :peer_not_found}, state}
    end
  end

  def handle_call({:can_send, peer}, _from, state) do
    case Map.get(state, peer) do
      nil ->
        {:reply, {:error, :peer_not_found}, state}
      rate_limiter ->
        case :rate_limiter.check(rate_limiter) do
          :ok ->
            new_rate_limiter = :rate_limiter.update(rate_limiter)
            new_state = Map.put(state, peer, new_rate_limiter)
            {:reply, :ok, new_state}
          :error ->
            {:reply, {:error, :rate_limit_exceeded}, state}
        end
    end
  end
end
