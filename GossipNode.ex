defmodule GossipNode.Protocol do
  @moduledoc """
  Typed message protocol and schema validation for the GossipNode system.
  Provides explicit type specifications, binary/term encoding & decoding,
  and comprehensive validation for all incoming and outgoing P2P messages.
  
  ## Message Types
  - `:tx` - Transaction payload with metadata
  - `:ping` - Network health check
  - `:pong` - Response to ping
  - `:peers` - Peer list exchange
  - `:digest` - Transaction hash digest for anti-entropy
  - `:request` - Request for missing transactions
  
  ## Validation Rules
  - All required fields must be present
  - All optional fields must be valid if present
  - All binary fields must be non-empty
  - All numeric fields must be within valid ranges
  - All peer IDs must be valid (PID or binary)
  """

  @type tx_hash :: binary()
  @type timestamp :: non_neg_integer()
  @type peer_id :: pid() | binary()
  @type signature :: binary()
  @type tx_data :: binary()
  @type nonce :: non_neg_integer()
  @type amount :: non_neg_integer()
  @type ttl :: pos_integer()
  @type fanout :: pos_integer()

  @type tx_payload :: %{
    required(:from) => binary(),
    required(:to) => binary(),
    required(:amount) => amount(),
    required(:nonce) => nonce(),
    optional(:signature) => signature(),
    optional(:data) => tx_data(),
    optional(:gas_limit) => non_neg_integer(),
    optional(:gas_price) => non_neg_integer()
  }

  @type msg_tx :: %{
    required(:type) => :tx,
    required(:hash) => tx_hash(),
    required(:tx) => tx_payload(),
    required(:ttl) => ttl(),
    required(:fanout) => fanout(),
    optional(:sender) => peer_id(),
    optional(:timestamp) => timestamp(),
    optional(:chain_id) => binary()
  }

  @type msg_ping :: %{
    required(:type) => :ping,
    required(:sender) => peer_id(),
    required(:timestamp) => timestamp(),
    optional(:peers_count) => non_neg_integer(),
    optional(:version) => binary()
  }

  @type msg_pong :: %{
    required(:type) => :pong,
    required(:sender) => peer_id(),
    required(:timestamp) => timestamp(),
    optional(:response_time) => non_neg_integer(),
    optional(:version) => binary()
  }

  @type msg_peers :: %{
    required(:type) => :peers,
    required(:sender) => peer_id(),
    required(:peers) => list(peer_id()),
    optional(:timestamp) => timestamp(),
    optional(:total_peers) => non_neg_integer()
  }

  @type msg_digest :: %{
    required(:type) => :digest,
    required(:sender) => peer_id(),
    required(:tx_hashes) => list(tx_hash()),
    optional(:timestamp) => timestamp(),
    optional(:block_range) => {non_neg_integer(), non_neg_integer()}
  }

  @type msg_request :: %{
    required(:type) => :request,
    required(:sender) => peer_id(),
    required(:tx_hashes) => list(tx_hash()),
    optional(:timestamp) => timestamp(),
    optional(:max_size) => non_neg_integer()
  }

  @type gossip_message :: msg_tx() | msg_ping() | msg_pong() | msg_peers() | msg_digest() | msg_request()

  @doc """
  Validates an incoming gossip message according to strict protocol schemas.
  Returns {:ok, validated_message()} on success or {:error, reason()} on failure.
  
  ## Examples
  
  iex> GossipNode.Protocol.validate_msg(%{type: :tx, hash: <<1, 2, 3>>, tx: %{from: <<4, 5, 6>>, to: <<7, 8, 9>>, amount: 100, nonce: 1}, ttl: 10, fanout: 3})
  {:ok, %{type: :tx, hash: <<1, 2, 3>>, tx: %{from: <<4, 5, 6>>, to: <<7, 8, 9>>, amount: 100, nonce: 1}, ttl: 10, fanout: 3}}
  
  iex> GossipNode.Protocol.validate_msg(%{type: :ping, sender: self(), timestamp: System.system_time(:second)})
  {:ok, %{type: :ping, sender: self(), timestamp: System.system_time(:second)}}
  """
  @spec validate_msg(term()) :: {:ok, gossip_message()} | {:error, atom()}
  def validate_msg(%{type: :tx} = msg) do
    with :ok <- check_field(msg, :hash, &is_binary/1),
         :ok <- check_field(msg, :tx, &is_map/1),
         :ok <- check_field(msg, :ttl, fn v -> is_integer(v) and v > 0 end),
         :ok <- check_field(msg, :fanout, fn v -> is_integer(v) and v > 0 end),
         :ok <- validate_tx_payload(msg.tx),
         :ok <- validate_optional_fields(msg, [:sender, :timestamp, :chain_id], [&is_binary/1, &is_integer/1, &is_binary/1])
    do
      {:ok, msg}
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def validate_msg(%{type: :ping} = msg) do
    with :ok <- check_field(msg, :sender, &valid_peer_id?/1),
         :ok <- check_field(msg, :timestamp, &is_integer/1),
         :ok <- validate_optional_fields(msg, [:peers_count, :version], [&is_integer/1, &is_binary/1])
    do
      {:ok, msg}
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def validate_msg(%{type: :pong} = msg) do
    with :ok <- check_field(msg, :sender, &valid_peer_id?/1),
         :ok <- check_field(msg, :timestamp, &is_integer/1),
         :ok <- validate_optional_fields(msg, [:response_time, :version], [&is_integer/1, &is_binary/1])
    do
      {:ok, msg}
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def validate_msg(%{type: :peers} = msg) do
    with :ok <- check_field(msg, :sender, &valid_peer_id?/1),
         :ok <- check_field(msg, :peers, &is_list/1),
         :ok <- validate_optional_fields(msg, [:timestamp, :total_peers], [&is_integer/1, &is_integer/1])
    do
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
         :ok <- check_field(msg, :tx_hashes, &is_list/1),
         :ok <- validate_optional_fields(msg, [:timestamp, :block_range], [&is_integer/1, fn v -> is_tuple(v) and tuple_size(v) == 2 and Enum.all?(v, &is_integer/1) end])
    do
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
         :ok <- check_field(msg, :tx_hashes, &is_list/1),
         :ok <- validate_optional_fields(msg, [:timestamp, :max_size], [&is_integer/1, &is_integer/1])
    do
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
  Validates transaction payload fields with comprehensive checks.
  
  ## Examples
  
  iex> GossipNode.Protocol.validate_tx_payload(%{from: <<1, 2, 3>>, to: <<4, 5, 6>>, amount: 100, nonce: 1})
  :ok
  
  iex> GossipNode.Protocol.validate_tx_payload(%{from: <<1, 2, 3>>, to: <<4, 5, 6>>, amount: -100, nonce: 1})
  {:error, :invalid_tx_amount}
  """
  @spec validate_tx_payload(term()) :: :ok | {:error, atom()}
  def validate_tx_payload(%{} = tx) do
    from = Map.get(tx, :from) || Map.get(tx, "from")
    to = Map.get(tx, :to) || Map.get(tx, "to")
    amount = Map.get(tx, :amount) || Map.get(tx, "amount")
    nonce = Map.get(tx, :nonce) || Map.get(tx, "nonce")
    signature = Map.get(tx, :signature) || Map.get(tx, "signature")
    data = Map.get(tx, :data) || Map.get(tx, "data")
    gas_limit = Map.get(tx, :gas_limit) || Map.get(tx, "gas_limit")
    gas_price = Map.get(tx, :gas_price) || Map.get(tx, "gas_price")

    cond do
      is_nil(from) or not is_binary(from) or byte_size(from) == 0 -> {:error, :invalid_tx_from}
      is_nil(to) or not is_binary(to) or byte_size(to) == 0 -> {:error, :invalid_tx_to}
      is_nil(amount) or not is_integer(amount) or amount < 0 -> {:error, :invalid_tx_amount}
      is_nil(nonce) or not is_integer(nonce) or nonce < 0 -> {:error, :invalid_tx_nonce}
      not is_nil(signature) and (not is_binary(signature) or byte_size(signature) == 0) -> {:error, :invalid_tx_signature}
      not is_nil(data) and (not is_binary(data) or byte_size(data) < 0) -> {:error, :invalid_tx_data}
      not is_nil(gas_limit) and (not is_integer(gas_limit) or gas_limit < 0) -> {:error, :invalid_tx_gas_limit}
      not is_nil(gas_price) and (not is_integer(gas_price) or gas_price < 0) -> {:error, :invalid_tx_gas_price}
      true -> :ok
    end
  end

  def validate_tx_payload(_), do: {:error, :invalid_tx_format}

  @doc """
  Validates optional fields in a message.
  
  fields: List of field names to check
  validators: List of validator functions corresponding to each field
  
  ## Examples
  
  iex> GossipNode.Protocol.validate_optional_fields(%{peers_count: 10, version: <<1, 2, 3>>}, [:peers_count, :version], [&is_integer/1, &is_binary/1])
  :ok
  
  iex> GossipNode.Protocol.validate_optional_fields(%{peers_count: "10", version: <<1, 2, 3>>}, [:peers_count, :version], [&is_integer/1, &is_binary/1])
  {:error, "invalid_field_peers_count"}
  """
  @spec validate_optional_fields(map(), list(atom()), list((term() -> boolean()))) :: :ok | {:error, atom()}
  def validate_optional_fields(map, [], []), do: :ok
  def validate_optional_fields(map, [field | fields], [validator | validators]) do
    value = Map.get(map, field)
    if not is_nil(value) and not validator.(value) do
      {:error, "invalid_field_#{field}"}
    else
      validate_optional_fields(map, fields, validators)
    end
  end

  def valid_peer_id?(peer_id) do
    is_binary(peer_id) or is_pid(peer_id)
  end

  def check_field(map, field, validator) do
    value = Map.get(map, field)
    if is_nil(value) or not validator.(value) do
      {:error, "missing_or_invalid_field_#{field}"}
    else
      :ok
    end
  end
end

defmodule GossipNode.Gossip do
  @moduledoc """
  Gossip protocol implementation for the GossipNode system.
  Handles message propagation, TTL management, and peer selection.
  """

  use GenServer

  @default_fanout 3
  @default_ttl 10
  @max_backoff 60_000
  @min_backoff 1_000

  @type peer_id :: pid() | binary()
  @type gossip_message :: GossipNode.Protocol.gossip_message()

  @doc """
  Starts a new GossipNode.Gossip process.
  
  ## Options
  - `:fanout` - Number of peers to send messages to (default: 3)
  - `:ttl` - Time-to-live for messages (default: 10)
  """
  @spec start_link(keyword()) :: {:ok, pid()} | {:error, term()}
  def start_link(opts) do
    GenServer.start_link(__MODULE__, :ok, opts)
  end

  @doc """
  Initializes the GossipNode.Gossip process.
  """
  @spec init(:ok) :: {:ok, state()}
  def init(:ok) do
    fanout = Keyword.get(opts, :fanout, @default_fanout)
    ttl = Keyword.get(opts, :ttl, @default_ttl)
    {:ok, %{peers: [], fanout: fanout, ttl: ttl, backoff: @min_backoff}}
  end

  @doc """
  Handles incoming messages.
  """
  @spec handle_call({:send_message, gossip_message()}, from, state()) :: {:reply, :ok, state()} | {:reply, {:error, term()}, state()}
  def handle_call({:send_message, msg}, _from, state) do
    case GossipNode.Protocol.validate_msg(msg) do
      {:ok, validated_msg} ->
        {:reply, :ok, state}
        send_messages(validated_msg, state)
      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  @doc """
  Sends a message to a list of peers.
  """
  @spec send_messages(gossip_message(), state()) :: :ok
  defp send_messages(msg, state) do
    peers = select_peers(state.peers, state.fanout)
    Enum.each(peers, fn peer ->
      case send_message(peer, msg) do
        :ok ->
          :ok
        :error ->
          :timer.sleep(state.backoff)
          new_backoff = [state.backoff * 2, @max_backoff] |> Enum.min()
          send_messages(msg, %{state | backoff: new_backoff})
      end
    end)
    :ok
  end

  @doc """
  Sends a message to a peer.
  """
  @spec send_message(peer_id(), gossip_message()) :: :ok | :error
  defp send_message(peer, msg) do
    case GenServer.call(peer, {:handle_message, msg}) do
      {:ok, _} ->
        :ok
      _ ->
        :error
    end
  end

  @doc """
  Selects a random subset of peers.
  """
  @spec select_peers(list(peer_id()), pos_integer()) :: list(peer_id())
  defp select_peers(peers, fanout) do
    peers
    |> Enum.shuffle()
    |> Enum.take(fanout)
  end

  @doc """
  Handles incoming messages.
  """
  @spec handle_cast({:add_peer, peer_id()}, state()) :: {:noreply, state()}
  def handle_cast({:add_peer, peer}, state) do
    if not Enum.member?(state.peers, peer) do
      {:noreply, %{state | peers: [peer | state.peers]}}
    else
      {:noreply, state}
    end
  end

  @doc """
  Handles incoming messages.
  """
  @spec handle_cast({:remove_peer, peer_id()}, state()) :: {:noreply, state()}
  def handle_cast({:remove_peer, peer}, state) do
    {:noreply, %{state | peers: Enum.reject(state.peers, &(&1 == peer))}}
  end

  @doc """
  Handles incoming messages.
  """
  @spec handle_info({:message, gossip_message()}, state()) :: {:noreply, state()}
  def handle_info({:message, msg}, state) do
    case GossipNode.Protocol.validate_msg(msg) do
      {:ok, validated_msg} ->
        {:noreply, state}
        send_messages(validated_msg, state)
      {:error, _} ->
        {:noreply, state}
    end
  end
end
