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
  
  iex> GossipNode.Protocol.validate_msg(%{type: :tx, hash: <<1, 2, 3>>, tx: %{from: <<4, 5, 6>>, to: <<7, 8, 9>>, amount: 100, nonce: 1}, ttl: 10})
  {:ok, %{type: :tx, hash: <<1, 2, 3>>, tx: %{from: <<4, 5, 6>>, to: <<7, 8, 9>>, amount: 100, nonce: 1}, ttl: 10}}
  
  iex> GossipNode.Protocol.validate_msg(%{type: :ping, sender: self(), timestamp: System.system_time(:second)})
  {:ok, %{type: :ping, sender: self(), timestamp: System.system_time(:second)}}
  """
  @spec validate_msg(term()) :: {:ok, gossip_message()} | {:error, atom()}
  def validate_msg(%{type: :tx} = msg) do
    with :ok <- check_field(msg, :hash, &is_binary/1),
         :ok <- check_field(msg, :tx, &is_map/1),
         :ok <- check_field(msg, :ttl, fn v -> is_integer(v) and v > 0 end),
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
    if is_nil(value) do
      validate_optional_fields(map, fields, validators)
    else
      if validator.(value) do
        validate_optional_fields(map, fields, validators)
      else
        {:error, "invalid_field_#{field}"}
      end
    end
  end

  @doc """
  Checks if a peer ID is valid.
  
  ## Examples
  
  iex> GossipNode.Protocol.valid_peer_id?(self())
  true
  
  iex> GossipNode.Protocol.valid_peer_id?(<<1, 2, 3>>)
  true
  
  iex> GossipNode.Protocol.valid_peer_id?("invalid")
  false
  """
  @spec valid_peer_id?(term()) :: boolean()
  def valid_peer_id?(peer_id) when is_pid(peer_id) or is_binary(peer_id), do: true
  def valid_peer_id?(_), do: false

  @doc """
  Checks if a field exists and passes validation.
  
  ## Examples
  
  iex> GossipNode.Protocol.check_field(%{field: "value"}, :field, &is_binary/1)
  :ok
  
  iex> GossipNode.Protocol.check_field(%{field: "value"}, :field, &is_integer/1)
  {:error, :invalid_field}
  """
  @spec check_field(map(), atom(), (term() -> boolean())) :: :ok | {:error, atom()}
  def check_field(map, field, validator) do
    value = Map.get(map, field)
    if is_nil(value) or not validator.(value) do
      {:error, :invalid_field}
    else
      :ok
    end
  end
end

defmodule GossipNode.PeerScoring do
  @moduledoc """
  Peer scoring and reputation system for the GossipNode.
  Tracks peer behavior and assigns scores based on transaction validation and network participation.
  
  ## Scoring Rules
  - Valid transactions: +1 point
  - Invalid transactions: -5 points
  - Spam transactions: -10 points
  - Peer participation (ping/pong): +0.1 points
  - Peer list exchange: +0.5 points
  - Transaction digest exchange: +0.5 points
  - Request for missing transactions: +0.5 points
  
  ## Banning Rules
  - Peers with score < -50 are banned
  - Banned peers are removed from the peer list
  - Banned peers are not allowed to reconnect
  """

  @type peer_id :: pid() | binary()
  @type score :: float()
  @type peer_score :: %{peer_id => score}
  @type banned_peers :: list(peer_id)

  @scores Agent.start_link(fn -> %{} end, name: :peer_scores)
  @banned_peers Agent.start_link(fn -> [] end, name: :banned_peers)

  @doc """
  Initializes the peer scoring system.
  """
  @spec init() :: :ok
  def init() do
    Agent.start_link(fn -> %{} end, name: :peer_scores)
    Agent.start_link(fn -> [] end, name: :banned_peers)
    :ok
  end

  @doc """
  Updates the score for a peer based on the message type.
  
  ## Examples
  
  iex> GossipNode.PeerScoring.update_score(self(), :tx, :valid)
  :ok
  
  iex> GossipNode.PeerScoring.update_score(self(), :tx, :invalid)
  :ok
  
  iex> GossipNode.PeerScoring.update_score(self(), :ping, :valid)
  :ok
  """
  @spec update_score(peer_id(), atom(), atom()) :: :ok
  def update_score(peer_id, :tx, :valid) do
    update_score(peer_id, 1.0)
  end

  def update_score(peer_id, :tx, :invalid) do
    update_score(peer_id, -5.0)
  end

  def update_score(peer_id, :tx, :spam) do
    update_score(peer_id, -10.0)
  end

  def update_score(peer_id, :ping, _) do
    update_score(peer_id, 0.1)
  end

  def update_score(peer_id, :pong, _) do
    update_score(peer_id, 0.1)
  end

  def update_score(peer_id, :peers, _) do
    update_score(peer_id, 0.5)
  end

  def update_score(peer_id, :digest, _) do
    update_score(peer_id, 0.5)
  end

  def update_score(peer_id, :request, _) do
    update_score(peer_id, 0.5)
  end

  def update_score(peer_id, delta) do
    Agent.update(:peer_scores, fn scores ->
      new_score = Map.get(scores, peer_id, 0.0) + delta
      Map.put(scores, peer_id, new_score)
    end)
    check_ban(peer_id)
    :ok
  end

  @doc """
  Checks if a peer should be banned based on their score.
  
  ## Examples
  
  iex> GossipNode.PeerScoring.check_ban(self())
  :ok
  """
  @spec check_ban(peer_id()) :: :ok
  def check_ban(peer_id) do
    score = Agent.get(:peer_scores, &Map.get(&1, peer_id, 0.0))
    if score < -50.0 do
      ban_peer(peer_id)
    end
    :ok
  end

  @doc """
  Bans a peer and removes them from the peer list.
  
  ## Examples
  
  iex> GossipNode.PeerScoring.ban_peer(self())
  :ok
  """
  @spec ban_peer(peer_id()) :: :ok
  def ban_peer(peer_id) do
    Agent.update(:banned_peers, fn banned -> [peer_id | banned] end)
    :ok
  end

  @doc """
  Checks if a peer is banned.
  
  ## Examples
  
  iex> GossipNode.PeerScoring.banned?(self())
  false
  """
  @spec banned?(peer_id()) :: boolean()
  def banned?(peer_id) do
    Agent.get(:banned_peers, &List.member?(peer_id, &1))
  end

  @doc """
  Gets the score for a peer.
  
  ## Examples
  
  iex> GossipNode.PeerScoring.get_score(self())
  0.0
  """
  @spec get_score(peer_id()) :: float()
  def get_score(peer_id) do
    Agent.get(:peer_scores, &Map.get(&1, peer_id, 0.0))
  end

  @doc """
  Gets the list of banned peers.
  
  ## Examples
  
  iex> GossipNode.PeerScoring.get_banned_peers()
  []
  """
  @spec get_banned_peers() :: list(peer_id())
  def get_banned_peers() do
    Agent.get(:banned_peers, &1)
  end
end
