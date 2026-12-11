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
  Handles the submit_tx call.
  """
  @spec handle_call({:submit_tx, tx}, from, state) :: {:reply, {:ok, tx_hash} | {:error, atom()}, state} | {:noreply, state}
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
      "abc123..."
  """
  @spec calculate_tx_hash(tx) :: tx_hash
  def calculate_tx_hash(tx) do
    tx_string = to_string(tx)
    :crypto.hash(:sha256, tx_string)
  end

  @doc """
  Converts a transaction map to a string.
  
  ## Examples

      iex> GossipNode.Mempool.to_string(%{from: "alice", to: "bob", amount: 100})
      "{:from, \"alice\", :to, \"bob\", :amount, 100}"
  """
  @spec to_string(tx) :: String.t
  def to_string(tx) do
    tx
    |> Enum.sort_by(fn {k, _} -> k end)
    |> Enum.map(fn {k, v} -> "#{k}:#{v}" end)
    |> Enum.join(",")
  end
end

defmodule GossipNode.GossipServer do
  @moduledoc """
  The GossipNode GossipServer module.
  Handles peer-to-peer message exchange and rumor spreading.
  """
  use GenServer

  alias GossipNode.Protocol
  alias GossipNode.Mempool

  @type peer_id :: pid() | binary()
  @type gossip_message :: Protocol.gossip_message()
  @type state :: %{
          peers: MapSet.t(peer_id),
          fanout: non_neg_integer,
          ttl: non_neg_integer,
          backoff: non_neg_integer
        }

  @default_fanout 3
  @default_ttl 5
  @default_backoff 1000

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, %{
      peers: MapSet.new(),
      fanout: @default_fanout,
      ttl: @default_ttl,
      backoff: @default_backoff
    }, name: __MODULE__)
  end

  @doc """
  Adds a peer to the known peers set.
  
  ## Examples

      iex> GossipNode.GossipServer.add_peer(self())
      :ok
  """
  @spec add_peer(peer_id) :: :ok
  def add_peer(peer) do
    GenServer.call(__MODULE__, {:add_peer, peer})
  end

  @doc """
  Handles the add_peer call.
  """
  @spec handle_call({:add_peer, peer_id}, from, state) :: {:reply, :ok, state} | {:noreply, state}
  def handle_call({:add_peer, peer}, _from, state) do
    new_state = Map.put(state, :peers, MapSet.put(state.peers, peer))
    {:reply, :ok, new_state}
  end

  @doc """
  Spreads a message to a configurable number of peers with configurable TTL and backoff.
  
  ## Examples

      iex> GossipNode.GossipServer.spread_message(%{type: :tx, hash: "abc123", tx: %{from: "alice", to: "bob", amount: 100}, ttl: 5})
      :ok
  """
  @spec spread_message(gossip_message) :: :ok
  def spread_message(msg) do
    GenServer.call(__MODULE__, {:spread_message, msg})
  end

  @doc """
  Handles the spread_message call.
  """
  @spec handle_call({:spread_message, gossip_message}, from, state) :: {:reply, :ok, state} | {:noreply, state}
  def handle_call({:spread_message, msg}, _from, state) do
    case Protocol.validate_msg(msg) do
      {:ok, valid_msg} ->
        spread(valid_msg, state)
        {:reply, :ok, state}
      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  @doc """
  Spreads a message to a configurable number of peers with configurable TTL and backoff.
  """
  @spec spread(gossip_message, state) :: :ok
  def spread(msg, state) do
    peers = MapSet.to_list(state.peers)
    selected_peers = Enum.take(peers, state.fanout)
    new_msg = Map.put(msg, :ttl, msg.ttl - 1)

    Enum.each(selected_peers, fn peer ->
      case send_message(peer, new_msg) do
        :ok ->
          :ok
        :error ->
          Process.send_after(self(), {:retry_message, peer, new_msg}, state.backoff)
      end
    end)

    :ok
  end

  @doc """
  Sends a message to a peer.
  """
  @spec send_message(peer_id, gossip_message) :: :ok | :error
  def send_message(peer, msg) do
    case GenServer.call(peer, {:send_message, msg}) do
      :ok ->
        :ok
      _ ->
        :error
    end
  end

  @doc """
  Handles the retry_message message.
  """
  @spec handle_info({:retry_message, peer_id, gossip_message}, state) :: {:noreply, state}
  def handle_info({:retry_message, peer, msg}, state) do
    case send_message(peer, msg) do
      :ok ->
        {:noreply, state}
      :error ->
        Process.send_after(self(), {:retry_message, peer, msg}, state.backoff)
        {:noreply, state}
    end
  end
end
