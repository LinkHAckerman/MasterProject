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
  and rate limiting for incoming transactions.
  """
  use GenServer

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

  @type mempool_state :: %{
          required(:transactions) => map(tx_hash(), msg_tx()),
          required(:seen_cache) => map(tx_hash(), timestamp()),
          required(:peer_rates) => map(peer_id(), {:ok, timestamp()} | {:error, timestamp()})
        }

  @impl true
  @spec init(term()) :: {:ok, mempool_state()} | {:error, term()}
  def init(_) do
    {:ok, %{
      transactions: %{
      },
      seen_cache: %{
      },
      peer_rates: %{
      }
    }}
  end

  @impl true
  @spec handle_call({:add_tx, msg_tx(), peer_id()}, from(), mempool_state()) :: {:reply, {:ok, msg_tx()} | {:error, atom()}, mempool_state()} | {:noreply, mempool_state()}
  def handle_call({:add_tx, msg, peer_id}, _from, state) do
    case validate_msg(msg) do
      {:ok, valid_msg} ->
        case check_duplicate(valid_msg.hash, state) do
          :ok ->
            case check_rate_limit(peer_id, state) do
              :ok ->
                new_state = update_state(valid_msg, peer_id, state)
                {:reply, {:ok, valid_msg}, new_state}
              {:error, reason} ->
                {:reply, {:error, reason}, state}
            end
          {:error, :duplicate} ->
            {:reply, {:error, :duplicate}, state}
        end
      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  @impl true
  @spec handle_call({:get_tx, tx_hash()}, from(), mempool_state()) :: {:reply, {:ok, msg_tx()} | {:error, atom()}, mempool_state()} | {:noreply, mempool_state()}
  def handle_call({:get_tx, hash}, _from, state) do
    case Map.fetch(state.transactions, hash) do
      {:ok, tx} ->
        {:reply, {:ok, tx}, state}
      :error ->
        {:reply, {:error, :not_found}, state}
    end
  end

  @impl true
  @spec handle_call({:remove_tx, tx_hash()}, from(), mempool_state()) :: {:reply, {:ok, msg_tx()} | {:error, atom()}, mempool_state()} | {:noreply, mempool_state()}
  def handle_call({:remove_tx, hash}, _from, state) do
    case Map.pop(state.transactions, hash) do
      {:ok, tx, new_transactions} ->
        new_state = Map.put(state, :transactions, new_transactions)
        {:reply, {:ok, tx}, new_state}
      :error ->
        {:reply, {:error, :not_found}, state}
    end
  end

  @impl true
  @spec handle_call({:get_all_txs}, from(), mempool_state()) :: {:reply, {:ok, list(msg_tx())}, mempool_state()} | {:noreply, mempool_state()}
  def handle_call({:get_all_txs}, _from, state) do
    {:reply, {:ok, Map.values(state.transactions)}, state}
  end

  @impl true
  @spec handle_info(:cleanup, mempool_state()) :: {:noreply, mempool_state()}
  def handle_info(:cleanup, state) do
    now = System.system_time(:second)
    max_age = 3600 # 1 hour in seconds

    new_seen_cache = Enum.reduce(state.seen_cache, %{}, fn {hash, timestamp}, acc ->
      if timestamp >= now - max_age do
        Map.put(acc, hash, timestamp)
      else
        acc
      end
    end)

    new_state = Map.put(state, :seen_cache, new_seen_cache)
    {:noreply, new_state}
  end

  @impl true
  @spec handle_info(:rate_limit_cleanup, mempool_state()) :: {:noreply, mempool_state()}
  def handle_info(:rate_limit_cleanup, state) do
    now = System.system_time(:second)
    rate_limit_window = 60 # 1 minute in seconds

    new_peer_rates = Enum.reduce(state.peer_rates, %{}, fn {peer_id, {:ok, timestamp}}, acc ->
      if timestamp >= now - rate_limit_window do
        Map.put(acc, peer_id, {:ok, timestamp})
      else
        acc
      end
    end)

    new_state = Map.put(state, :peer_rates, new_peer_rates)
    {:noreply, new_state}
  end

  @doc """
  Checks if a transaction is a duplicate.
  
  ## Examples

      iex> GossipNode.Mempool.check_duplicate("abc123", state)
      :ok

      iex> GossipNode.Mempool.check_duplicate("abc123", state)
      {:error, :duplicate}
  """
  @spec check_duplicate(tx_hash(), mempool_state()) :: :ok | {:error, :duplicate}
  def check_duplicate(hash, state) do
    if Map.has_key?(state.seen_cache, hash) do
      {:error, :duplicate}
    else
      :ok
    end
  end

  @doc """
  Checks if a peer is rate limited.
  
  ## Examples

      iex> GossipNode.Mempool.check_rate_limit("peer_id", state)
      :ok

      iex> GossipNode.Mempool.check_rate_limit("peer_id", state)
      {:error, :rate_limited}
  """
  @spec check_rate_limit(peer_id(), mempool_state()) :: :ok | {:error, :rate_limited}
  def check_rate_limit(peer_id, state) do
    case Map.fetch(state.peer_rates, peer_id) do
      {:ok, {:ok, timestamp}} ->
        now = System.system_time(:second)
        rate_limit_window = 60 # 1 minute in seconds
        rate_limit_count = 10 # Max 10 transactions per minute

        if timestamp >= now - rate_limit_window do
          {:error, :rate_limited}
        else
          :ok
        end
      _ ->
        :ok
    end
  end

  @doc """
  Updates the mempool state with a new transaction.
  
  ## Examples

      iex> GossipNode.Mempool.update_state(msg, "peer_id", state)
      new_state
  """
  @spec update_state(msg_tx(), peer_id(), mempool_state()) :: mempool_state()
  def update_state(msg, peer_id, state) do
    now = System.system_time(:second)

    new_transactions = Map.put(state.transactions, msg.hash, msg)
    new_seen_cache = Map.put(state.seen_cache, msg.hash, now)
    new_peer_rates = Map.put(state.peer_rates, peer_id, {:ok, now})

    %{
      transactions: new_transactions,
      seen_cache: new_seen_cache,
      peer_rates: new_peer_rates
    }
  end

  @doc """
  Validates a gossip message.
  
  ## Examples

      iex> GossipNode.Mempool.validate_msg(msg)
      {:ok, msg}

      iex> GossipNode.Mempool.validate_msg(msg)
      {:error, :invalid_msg}
  """
  @spec validate_msg(term()) :: {:ok, msg_tx()} | {:error, atom()}
  def validate_msg(msg) do
    GossipNode.Protocol.validate_msg(msg)
  end
end

defmodule GossipNode.GossipServer do
  @moduledoc """
  The GossipNode GossipServer module.
  Handles incoming and outgoing gossip messages.
  """
  use GenServer

  @type peer_id :: pid() | binary()

  @impl true
  @spec init(term()) :: {:ok, %{
          required(:peers) => map(peer_id(), {:ok, timestamp()} | {:error, timestamp()})
        }} | {:error, term()}
  def init(_) do
    {:ok, %{
      peers: %{
      }
    }}
  end

  @impl true
  @spec handle_call({:add_peer, peer_id()}, from(), %{
          required(:peers) => map(peer_id(), {:ok, timestamp()} | {:error, timestamp()})
        }) :: {:reply, {:ok, peer_id()} | {:error, atom()}, %{
          required(:peers) => map(peer_id(), {:ok, timestamp()} | {:error, timestamp()})
        }} | {:noreply, %{
          required(:peers) => map(peer_id(), {:ok, timestamp()} | {:error, timestamp()})
        }}
  def handle_call({:add_peer, peer_id}, _from, state) do
    now = System.system_time(:second)
    new_peers = Map.put(state.peers, peer_id, {:ok, now})
    new_state = Map.put(state, :peers, new_peers)
    {:reply, {:ok, peer_id}, new_state}
  end

  @impl true
  @spec handle_call({:remove_peer, peer_id()}, from(), %{
          required(:peers) => map(peer_id(), {:ok, timestamp()} | {:error, timestamp()})
        }) :: {:reply, {:ok, peer_id()} | {:error, atom()}, %{
          required(:peers) => map(peer_id(), {:ok, timestamp()} | {:error, timestamp()})
        }} | {:noreply, %{
          required(:peers) => map(peer_id(), {:ok, timestamp()} | {:error, timestamp()})
        }}
  def handle_call({:remove_peer, peer_id}, _from, state) do
    case Map.pop(state.peers, peer_id) do
      {:ok, _, new_peers} ->
        new_state = Map.put(state, :peers, new_peers)
        {:reply, {:ok, peer_id}, new_state}
      :error ->
        {:reply, {:error, :not_found}, state}
    end
  end

  @impl true
  @spec handle_call({:get_peers}, from(), %{
          required(:peers) => map(peer_id(), {:ok, timestamp()} | {:error, timestamp()})
        }) :: {:reply, {:ok, list(peer_id())}, %{
          required(:peers) => map(peer_id(), {:ok, timestamp()} | {:error, timestamp()})
        }} | {:noreply, %{
          required(:peers) => map(peer_id(), {:ok, timestamp()} | {:error, timestamp()})
        }}
  def handle_call({:get_peers}, _from, state) do
    {:reply, {:ok, Map.keys(state.peers)}, state}
  end

  @impl true
  @spec handle_info(:cleanup, %{
          required(:peers) => map(peer_id(), {:ok, timestamp()} | {:error, timestamp()})
        }) :: {:noreply, %{
          required(:peers) => map(peer_id(), {:ok, timestamp()} | {:error, timestamp()})
        }}
  def handle_info(:cleanup, state) do
    now = System.system_time(:second)
    max_age = 3600 # 1 hour in seconds

    new_peers = Enum.reduce(state.peers, %{}, fn {peer_id, {:ok, timestamp}}, acc ->
      if timestamp >= now - max_age do
        Map.put(acc, peer_id, {:ok, timestamp})
      else
        acc
      end
    end)

    new_state = Map.put(state, :peers, new_peers)
    {:noreply, new_state}
  end
end
