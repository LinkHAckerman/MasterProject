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
  Retrieves all transaction hashes from the mempool.
  
  ## Examples

      iex> GossipNode.Mempool.get_all_tx_hashes()
      {:ok, ["abc123", "def456"]}
  """
  @spec get_all_tx_hashes() :: {:ok, list(tx_hash)} | {:error, atom()}
  def get_all_tx_hashes() do
    GenServer.call(__MODULE__, :get_all_tx_hashes)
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
  Handles incoming messages to the mempool.
  """
  @impl true
  @spec handle_call({:submit_tx, tx}, from, state) :: {:reply, {:ok, tx_hash}, state} | {:reply, {:error, atom()}, state}
  @spec handle_call({:get_tx, tx_hash}, from, state) :: {:reply, {:ok, tx} | {:error, atom()}, state}
  @spec handle_call(:get_all_tx_hashes, from, state) :: {:reply, {:ok, list(tx_hash)}, state}
  @spec handle_call({:remove_tx, tx_hash}, from, state) :: {:reply, :ok | {:error, atom()}, state}
  def handle_call({:submit_tx, tx}, _from, state) do
    case Protocol.validate_tx_payload(tx) do
      :ok ->
        hash = calculate_tx_hash(tx)
        new_state = MapSet.put(state, hash)
        {:reply, {:ok, hash}, new_state}
      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  def handle_call({:get_tx, hash}, _from, state) do
    case MapSet.get(state, hash) do
      :ok ->
        {:reply, {:ok, tx}, state}
      :error ->
        {:reply, {:error, :tx_not_found}, state}
    end
  end

  def handle_call(:get_all_tx_hashes, _from, state) do
    {:reply, {:ok, MapSet.to_list(state)}, state}
  end

  def handle_call({:remove_tx, hash}, _from, state) do
    new_state = MapSet.delete(state, hash)
    {:reply, :ok, new_state}
  end

  @doc """
  Calculates the hash of a transaction.
  
  ## Examples

      iex> GossipNode.Mempool.calculate_tx_hash(%{from: "alice", to: "bob", amount: 100})
      "abc123"
  """
  @spec calculate_tx_hash(tx) :: tx_hash
  def calculate_tx_hash(tx) do
    tx_string = Enum.join(Map.to_list(tx) |> Enum.sort(), "")
    :crypto.hash(:sha256, tx_string)
  end
end

defmodule GossipNode.AntiEntropy do
  @moduledoc """
  The GossipNode AntiEntropy module.
  Handles digest exchange between peers to reconcile missing transactions.
  """
  use GenServer

  alias GossipNode.Protocol
  alias GossipNode.Mempool

  @type peer_id :: pid() | binary()
  @type tx_hash :: binary()
  @type state :: Map.new(peer_id, list(tx_hash))

  @spec start_link(list()) :: {:ok, pid()} | {:error, term()}
  def start_link(_args) do
    GenServer.start_link(__MODULE__, Map.new(), name: __MODULE__)
  end

  @doc """
  Initiates a digest exchange with a peer.
  
  ## Examples

      iex> GossipNode.AntiEntropy.exchange_digest(self(), ["abc123", "def456"])
      :ok
  """
  @spec exchange_digest(peer_id, list(tx_hash)) :: :ok | {:error, atom()}
  def exchange_digest(peer_id, tx_hashes) do
    GenServer.call(__MODULE__, {:exchange_digest, peer_id, tx_hashes})
  end

  @doc """
  Handles incoming messages to the anti-entropy module.
  """
  @impl true
  @spec handle_call({:exchange_digest, peer_id, list(tx_hash)}, from, state) :: {:reply, :ok | {:error, atom()}, state}
  def handle_call({:exchange_digest, peer_id, tx_hashes}, _from, state) do
    case Map.get(state, peer_id) do
      nil ->
        new_state = Map.put(state, peer_id, tx_hashes)
        {:reply, :ok, new_state}
      existing_hashes ->
        missing_hashes = Enum.reject(tx_hashes, &Enum.member?(existing_hashes, &1))
        if not Enum.empty?(missing_hashes) do
          request_missing_txs(peer_id, missing_hashes)
        end
        {:reply, :ok, state}
    end
  end

  @doc """
  Requests missing transactions from a peer.
  
  ## Examples

      iex> GossipNode.AntiEntropy.request_missing_txs(self(), ["abc123", "def456"])
      :ok
  """
  @spec request_missing_txs(peer_id, list(tx_hash)) :: :ok | {:error, atom()}
  def request_missing_txs(peer_id, tx_hashes) do
    for hash <- tx_hashes do
      case Mempool.get_tx(hash) do
        {:ok, tx} ->
          send(peer_id, {:tx, hash, tx})
        {:error, _} ->
          send(peer_id, {:request_tx, hash})
      end
    end
    :ok
  end

  @doc """
  Handles incoming transactions from peers.
  
  ## Examples

      iex> GossipNode.AntiEntropy.handle_tx(self(), "abc123", %{from: "alice", to: "bob", amount: 100})
      :ok
  """
  @spec handle_tx(peer_id, tx_hash, tx) :: :ok | {:error, atom()}
  def handle_tx(peer_id, hash, tx) do
    case Mempool.submit_tx(tx) do
      {:ok, _} ->
        GenServer.cast(__MODULE__, {:update_peer_hashes, peer_id, [hash]})
        :ok
      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc """
  Handles incoming transaction requests from peers.
  
  ## Examples

      iex> GossipNode.AntiEntropy.handle_tx_request(self(), "abc123")
      :ok
  """
  @spec handle_tx_request(peer_id, tx_hash) :: :ok | {:error, atom()}
  def handle_tx_request(peer_id, hash) do
    case Mempool.get_tx(hash) do
      {:ok, tx} ->
        send(peer_id, {:tx, hash, tx})
        :ok
      {:error, _} ->
        {:error, :tx_not_found}
    end
  end

  @doc """
  Handles updates to peer transaction hashes.
  
  ## Examples

      iex> GossipNode.AntiEntropy.update_peer_hashes(self(), ["abc123", "def456"])
      :ok
  """
  @spec update_peer_hashes(peer_id, list(tx_hash)) :: :ok
  def update_peer_hashes(peer_id, tx_hashes) do
    GenServer.cast(__MODULE__, {:update_peer_hashes, peer_id, tx_hashes})
  end

  @impl true
  @spec handle_cast({:update_peer_hashes, peer_id, list(tx_hash)}, state) :: {:noreply, state}
  def handle_cast({:update_peer_hashes, peer_id, tx_hashes}, state) do
    case Map.get(state, peer_id) do
      nil ->
        new_state = Map.put(state, peer_id, tx_hashes)
        {:noreply, new_state}
      existing_hashes ->
        new_hashes = Enum.union(existing_hashes, tx_hashes)
        new_state = Map.put(state, peer_id, new_hashes)
        {:noreply, new_state}
    end
  end
end
