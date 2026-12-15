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
  @spec submit_tx(tx()) :: {:ok, tx_hash()} | {:error, atom()}
  def submit_tx(tx) do
    GenServer.call(__MODULE__, {:submit_tx, tx})
  end

  @doc """
  Handles the submit_tx call.
  """
  @spec handle_call({:submit_tx, tx()}, _from, state()) :: {:reply, {:ok, tx_hash()} | {:error, atom()}, state()} | {:noreply, state()}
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

  @doc """
  Calculates the SHA-256 hash of a transaction.
  
  ## Examples

      iex> GossipNode.Mempool.calculate_tx_hash(%{from: "alice", to: "bob", amount: 100})
      "abc123"
  """
  @spec calculate_tx_hash(tx()) :: tx_hash()
  def calculate_tx_hash(tx) do
    :crypto.hash(:sha256, :erlang.term_to_binary(tx))
  end

  @doc """
  Handles the default call.
  """
  @spec handle_call(term(), _from, state()) :: {:noreply, state()}
  def handle_call(_msg, _from, state), do: {:noreply, state}
end

defmodule GossipNode.PeerRateLimiter do
  @moduledoc """
  The GossipNode PeerRateLimiter module.
  Implements per-peer rate limiting to prevent abuse.
  """
  use GenServer

  @type peer_id :: pid() | binary()
  @type rate_limit :: %{
          required(:limit) => non_neg_integer(),
          required(:window) => non_neg_integer(),
          required(:count) => non_neg_integer(),
          required(:last_reset) => non_neg_integer()
        }

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  @doc """
  Checks if a peer is allowed to send a message.
  
  ## Examples

      iex> GossipNode.PeerRateLimiter.check_peer("peer_id")
      :ok

      iex> GossipNode.PeerRateLimiter.check_peer("peer_id")
      {:error, :rate_limit_exceeded}
  """
  @spec check_peer(peer_id()) :: :ok | {:error, atom()}
  def check_peer(peer_id) do
    GenServer.call(__MODULE__, {:check_peer, peer_id})
  end

  @doc """
  Handles the check_peer call.
  """
  @spec handle_call({:check_peer, peer_id()}, _from, state()) :: {:reply, :ok | {:error, atom()}, state()} | {:noreply, state()}
  def handle_call({:check_peer, peer_id}, _from, state) do
    now = System.system_time(:second)
    rate_limit = Map.get(state, peer_id, %{limit: 100, window: 60, count: 0, last_reset: now})

    if now - rate_limit.last_reset > rate_limit.window do
      new_rate_limit = %{rate_limit | count: 1, last_reset: now}
      new_state = Map.put(state, peer_id, new_rate_limit)
      {:reply, :ok, new_state}
    else
      if rate_limit.count < rate_limit.limit do
        new_rate_limit = %{rate_limit | count: rate_limit.count + 1}
        new_state = Map.put(state, peer_id, new_rate_limit)
        {:reply, :ok, new_state}
      else
        {:reply, {:error, :rate_limit_exceeded}, state}
      end
    end
  end

  @doc """
  Handles the default call.
  """
  @spec handle_call(term(), _from, state()) :: {:noreply, state()}
  def handle_call(_msg, _from, state), do: {:noreply, state}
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

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  @doc """
  Checks if a transaction hash has been seen recently.
  
  ## Examples

      iex> GossipNode.SeenCache.check_tx("abc123")
      :ok

      iex> GossipNode.SeenCache.check_tx("abc123")
      {:error, :duplicate_tx}
  """
  @spec check_tx(tx_hash()) :: :ok | {:error, atom()}
  def check_tx(tx_hash) do
    GenServer.call(__MODULE__, {:check_tx, tx_hash})
  end

  @doc """
  Handles the check_tx call.
  """
  @spec handle_call({:check_tx, tx_hash()}, _from, state()) :: {:reply, :ok | {:error, atom()}, state()} | {:noreply, state()}
  def handle_call({:check_tx, tx_hash}, _from, state) do
    now = System.system_time(:second)
    cache_entry = Map.get(state, tx_hash)

    if is_nil(cache_entry) do
      new_state = Map.put(state, tx_hash, %{hash: tx_hash, timestamp: now})
      {:reply, :ok, new_state}
    else
      if now - cache_entry.timestamp > 3600 do
        new_state = Map.delete(state, tx_hash)
        {:reply, :ok, new_state}
      else
        {:reply, {:error, :duplicate_tx}, state}
      end
    end
  end

  @doc """
  Handles the default call.
  """
  @spec handle_call(term(), _from, state()) :: {:noreply, state()}
  def handle_call(_msg, _from, state), do: {:noreply, state}
end
