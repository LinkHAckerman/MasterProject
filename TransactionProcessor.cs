using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Threading;
using System.Threading.Channels;
using System.Threading.Tasks;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Logging.Abstractions;

namespace MagnumOpus.Backend.Core
{
    // ============================================================================
    // Transaction Status Enumeration
    // ============================================================================
    public enum TransactionStatus
    {
        Pending = 0,
        Queued = 1,
        Processing = 2,
        Confirmed = 3,
        Failed = 4,
        Rejected = 5,
        Cancelled = 6,
        Refunded = 7
    }

    // ============================================================================
    // Transaction Type Enumeration
    // ============================================================================
    public enum TransactionType
    {
        Transfer = 0,
        ContractCall = 1,
        TokenMint = 2,
        TokenBurn = 3,
        LiquiditySwap = 4,
        StakingDeposit = 5,
        NFTMint = 6
    }

    // ============================================================================
    // Transaction Receipt Entity
    // ============================================================================
    public sealed class TransactionReceipt
    {
        [JsonPropertyName("receiptId")]
        public string ReceiptId { get; set; } = Guid.NewGuid().ToString("N");

        [JsonPropertyName("transactionId")]
        public string TransactionId { get; set; } = string.Empty;

        [JsonPropertyName("transactionHash")]
        public string TransactionHash { get; set; } = string.Empty;

        [JsonPropertyName("blockIndex")]
        public long BlockIndex { get; set; }

        [JsonPropertyName("gasUsed")]
        public long GasUsed { get; set; }

        [JsonPropertyName("feePaid")]
        public decimal FeePaid { get; set; }

        [JsonPropertyName("status")]
        public TransactionStatus Status { get; set; }

        [JsonPropertyName("timestamp")]
        public DateTime Timestamp { get; set; } = DateTime.UtcNow;

        [JsonPropertyName("logs")]
        public List<string> Logs { get; set; } = new();
    }

    // ============================================================================
    // Transaction Entity
    // ============================================================================
    public sealed class Transaction
    {
        private const decimal GasCostPerUnit = 0.00001m;
        private const decimal MinimumGasCost = 0.0005m;

        [JsonPropertyName("id")]
        public string Id { get; set; } = Guid.NewGuid().ToString("N");

        [JsonPropertyName("sender")]
        public string Sender { get; set; } = string.Empty;

        [JsonPropertyName("recipient")]
        public string Recipient { get; set; } = string.Empty;

        [JsonPropertyName("amount")]
        public decimal Amount { get; set; }

        [JsonPropertyName("fee")]
        public decimal Fee { get; set; } = 0.0001m;

        [JsonPropertyName("nonce")]
        public ulong Nonce { get; set; }

        [JsonPropertyName("timestamp")]
        public DateTime Timestamp { get; set; } = DateTime.UtcNow;

        [JsonPropertyName("tokenSymbol")]
        public string TokenSymbol { get; set; } = "MOPUS";

        [JsonPropertyName("type")]
        public TransactionType Type { get; set; } = TransactionType.Transfer;

        [JsonPropertyName("payload")]
        public string Payload { get; set; } = string.Empty;

        [JsonPropertyName("signature")]
        public string Signature { get; set; } = string.Empty;

        [JsonPropertyName("status")]
        public TransactionStatus Status { get; set; } = TransactionStatus.Pending;

        [JsonPropertyName("gasUsed")]
        public long GasUsed { get; set; }

        [JsonPropertyName("feePaid")]
        public decimal FeePaid { get; set; }

        [JsonPropertyName("blockIndex")]
        public long BlockIndex { get; set; } = -1;

        [JsonPropertyName("receiptId")]
        public string ReceiptId { get; set; } = string.Empty;

        [JsonPropertyName("failureReason")]
        public string FailureReason { get; set; } = string.Empty;

        public void UpdateStatus(TransactionStatus newStatus, string? reason = null)
        {
            Status = newStatus;
            if (!string.IsNullOrWhiteSpace(reason))
            {
                FailureReason = reason;
            }
        }

        public bool IsValid()
        {
            if (string.IsNullOrWhiteSpace(Sender)) return false;
            if (string.IsNullOrWhiteSpace(Recipient)) return false;
            if (Amount <= 0) return false;
            if (Fee < 0) return false;
            if (Amount > 1_000_000_000m) return false;
            if (Fee > 100m) return false;
            return true;
        }

        public override string ToString()
        {
            return $"{Id}:{Sender} -> {Recipient} | {Amount} {TokenSymbol} | Type: {Type} | Fee: {Fee} | Status: {Status}";
        }

        public byte[] GetRawPayloadBytes()
        {
            var payload = $"{Id}:{Sender}:{Recipient}:{Amount}:{Fee}:{Nonce}:{TokenSymbol}:{Type}:{Payload}:{Timestamp:O}";
            return Encoding.UTF8.GetBytes(payload);
        }

        public string ComputeHash()
        {
            using var sha256 = SHA256.Create();
            var rawString = $"{Id}:{Sender}:{Recipient}:{Amount}:{Fee}:{Nonce}:{TokenSymbol}:{Type}:{Payload}:{Timestamp:O}";
            var bytes = Encoding.UTF8.GetBytes(rawString);
            var hash = sha256.ComputeHash(bytes);
            return Convert.ToHexString(hash).ToLowerInvariant();
        }

        public decimal CalculateTotalCost()
        {
            decimal baseCost = Amount + Fee;
            decimal estimatedGasCost = GasUsed > 0 ? GasUsed * GasCostPerUnit : MinimumGasCost;
            return baseCost + estimatedGasCost;
        }

        public bool ValidateNetworkConstraints()
        {
            return IsValid();
        }

        public void Sign(string privateKey)
        {
            if (string.IsNullOrEmpty(privateKey))
                throw new ArgumentException("Private key must be provided for signing.");

            using var sha256 = SHA256.Create();
            var payloadBytes = GetRawPayloadBytes();
            var keyBytes = Encoding.UTF8.GetBytes(privateKey);
            var combined = new byte[payloadBytes.Length + keyBytes.Length];
            Buffer.BlockCopy(payloadBytes, 0, combined, 0, payloadBytes.Length);
            Buffer.BlockCopy(keyBytes, 0, combined, payloadBytes.Length, keyBytes.Length);
            var sigBytes = sha256.ComputeHash(combined);
            Signature = Convert.ToBase64String(sigBytes);
        }

        public bool VerifySignature(string publicKey)
        {
            if (string.IsNullOrEmpty(publicKey)) return false;
            if (string.IsNullOrEmpty(Signature)) return false;

            using var sha256 = SHA256.Create();
            var payloadBytes = GetRawPayloadBytes();
            var keyBytes = Encoding.UTF8.GetBytes(publicKey);
            var combined = new byte[payloadBytes.Length + keyBytes.Length];
            Buffer.BlockCopy(payloadBytes, 0, combined, 0, payloadBytes.Length);
            Buffer.BlockCopy(keyBytes, 0, combined, payloadBytes.Length, keyBytes.Length);
            var expected = Convert.ToBase64String(sha256.ComputeHash(combined));
            return CryptographicOperations.FixedTimeEquals(
                Encoding.UTF8.GetBytes(expected),
                Encoding.UTF8.GetBytes(Signature));
        }
    }

    // ============================================================================
    // Block Representation
    // ============================================================================
    public sealed class Block
    {
        [JsonPropertyName("height")]
        public long Height { get; set; }

        [JsonPropertyName("blockHash")]
        public string BlockHash { get; set; } = string.Empty;

        [JsonPropertyName("previousHash")]
        public string PreviousHash { get; set; } = string.Empty;

        [JsonPropertyName("merkleRoot")]
        public string MerkleRoot { get; set; } = string.Empty;

        [JsonPropertyName("timestamp")]
        public DateTime Timestamp { get; set; } = DateTime.UtcNow;

        [JsonPropertyName("nonce")]
        public ulong Nonce { get; set; }

        [JsonPropertyName("transactions")]
        public List<Transaction> Transactions { get; set; } = new();

        [JsonPropertyName("receipts")]
        public List<TransactionReceipt> Receipts { get; set; } = new();

        public string ComputeBlockHash()
        {
            using var sha256 = SHA256.Create();
            var rawString = $"{Height}:{PreviousHash}:{MerkleRoot}:{Timestamp:O}:{Nonce}";
            var bytes = Encoding.UTF8.GetBytes(rawString);
            var hash = sha256.ComputeHash(bytes);
            return Convert.ToHexString(hash).ToLowerInvariant();
        }

        public string CalculateMerkleRoot()
        {
            if (Transactions == null || Transactions.Count == 0)
            {
                using var sha256 = SHA256.Create();
                return Convert.ToHexString(sha256.ComputeHash(Array.Empty<byte>())).ToLowerInvariant();
            }

            var hashes = Transactions.Select(t => t.ComputeHash()).ToList();
            while (hashes.Count > 1)
            {
                if (hashes.Count % 2 != 0)
                {
                    hashes.Add(hashes[^1]);
                }
                var nextLevel = new List<string>();
                using var sha256 = SHA256.Create();
                for (int i = 0; i < hashes.Count; i += 2)
                {
                    var combined = hashes[i] + hashes[i + 1];
                    var bytes = Encoding.UTF8.GetBytes(combined);
                    var hashBytes = sha256.ComputeHash(bytes);
                    nextLevel.Add(Convert.ToHexString(hashBytes).ToLowerInvariant());
                }
                hashes = nextLevel;
            }
            return hashes[0];
        }

        public void AddTransaction(Transaction tx, TransactionReceipt receipt)
        {
            Transactions.Add(tx);
            Receipts.Add(receipt);
            MerkleRoot = CalculateMerkleRoot();
            BlockHash = ComputeBlockHash();
        }
    }

    // ============================================================================
    // Wallet / Account State Ledger
    // ============================================================================
    public sealed class AccountState
    {
        public string Address { get; set; } = string.Empty;
        public ulong Nonce { get; set; }
        public ConcurrentDictionary<string, decimal> Balances { get; } = new(StringComparer.OrdinalIgnoreCase);

        public decimal GetBalance(string symbol) => Balances.TryGetValue(symbol, out var bal) ? bal : 0m;
        
        public void SetBalance(string symbol, decimal amount) => Balances[symbol] = amount;
        
        public void Deposit(string symbol, decimal amount)
        {
            Balances.AddOrUpdate(symbol, amount, (_, current) => current + amount);
        }

        public bool Withdraw(string symbol, decimal amount)
        {
            lock (Balances)
            {
                var current = GetBalance(symbol);
                if (current < amount) return false;
                Balances[symbol] = current - amount;
                return true;
            }
        }
    }

    // ============================================================================
    // In-Memory Transaction Pool (Mempool)
    // ============================================================================
    public sealed class Mempool
    {
        private readonly ConcurrentDictionary<string, Transaction> _transactions = new();
        private readonly ConcurrentDictionary<string, ulong> _senderNonces = new();
        private readonly int _capacity;

        public Mempool(int capacity = 100_000)
        {
            _capacity = capacity;
        }

        public int Count => _transactions.Count;

        public bool TryAdd(Transaction tx, out string reason)
        {
            reason = string.Empty;
            if (tx == null || !tx.IsValid())
            {
                reason = "Invalid transaction payload or structure.";
                return false;
            }

            if (_transactions.Count >= _capacity)
            {
                reason = "Mempool is at full capacity.";
                return false;
            }

            if (_transactions.ContainsKey(tx.Id))
            {
                reason = "Duplicate transaction identifier.";
                return false;
            }

            if (_senderNonces.TryGetValue(tx.Sender, out var currentNonce) && tx.Nonce <= currentNonce)
            {
                reason = $"Nonce too low. Expected > {currentNonce}, provided {tx.Nonce}.";
                return false;
            }

            if (_transactions.TryAdd(tx.Id, tx))
            {
                tx.UpdateStatus(TransactionStatus.Queued);
                return true;
            }

            reason = "Failed to insert into transaction pool.";
            return false;
        }

        public List<Transaction> GetTopTransactions(int count)
        {
            return _transactions.Values
                .OrderByDescending(t => t.Fee)
                .ThenBy(t => t.Timestamp)
                .Take(count)
                .ToList();
        }

        public bool Remove(string txId)
        {
            if (_transactions.TryRemove(txId, out var tx))
            {
                _senderNonces.AddOrUpdate(tx.Sender, tx.Nonce, (_, existing) => Math.Max(existing, tx.Nonce));
                return true;
            }
            return false;
        }
    }

    // ============================================================================
    // Core Processing Engine Infrastructure
    // ============================================================================
    public sealed class ProcessorMetrics
    {
        private long _processedCount;
        private long _failedCount;
        private long _confirmedCount;
        private decimal _totalFeesCollected;

        public long ProcessedCount => Interlocked.Read(ref _processedCount);
        public long FailedCount => Interlocked.Read(ref _failedCount);
        public long ConfirmedCount => Interlocked.Read(ref _confirmedCount);
        public decimal TotalFeesCollected => _totalFeesCollected;

        public void IncrementProcessed() => Interlocked.Increment(ref _processedCount);
        public void IncrementFailed() => Interlocked.Increment(ref _failedCount);
        public void IncrementConfirmed() => Interlocked.Increment(ref _confirmedCount);
        
        public void RecordFee(decimal fee)
        {
            lock (this) { _totalFeesCollected += fee; }
        }
    }

    public sealed class ProcessorOptions
    {
        public int MaxBatchSize { get; set; } = 100;
        public int BatchTimeoutMs { get; set; } = 250;
        public int WorkerCount { get; set; } = Environment.ProcessorCount;
        public int QueueCapacity { get; set; } = 100_000;
        public decimal BaseGasPrice { get; set; } = 0.00001m;
    }

    public interface ITransactionProcessor : IAsyncDisposable
    {
        Task<bool> EnqueueTransactionAsync(Transaction tx, CancellationToken ct = default);
        Task<TransactionReceipt?> GetReceiptAsync(string transactionId);
        Task<AccountState> GetAccountStateAsync(string address);
        ProcessorMetrics GetMetrics();
        Task StartAsync(CancellationToken ct = default);
        Task StopAsync(CancellationToken ct = default);
    }

    public sealed class TransactionProcessor : ITransactionProcessor
    {
        private readonly ILogger<TransactionProcessor> _logger;
        private readonly ProcessorOptions _options;
        private readonly Mempool _mempool;
        private readonly ConcurrentDictionary<string, AccountState> _accounts = new(StringComparer.OrdinalIgnoreCase);
        private readonly ConcurrentDictionary<string, TransactionReceipt> _receipts = new();
        private readonly List<Block> _blockchain = new();
        private readonly Channel<Transaction> _processingChannel;
        private readonly ProcessorMetrics _metrics = new();
        private readonly List<Task> _workerTasks = new();
        private CancellationTokenSource? _cts;
        private long _currentBlockHeight;

        public TransactionProcessor(ProcessorOptions? options = null, ILogger<TransactionProcessor>? logger = null)
        {
            _options = options ?? new ProcessorOptions();
            _logger = logger ?? NullLogger<TransactionProcessor>.Instance;
            _mempool = new Mempool(_options.QueueCapacity);
            
            _processingChannel = Channel.CreateBounded<Transaction>(new BoundedChannelOptions(_options.QueueCapacity)
            {
                SingleReader = false,
                SingleWriter = false,
                FullMode = BoundedChannelFullMode.Wait
            });

            // Initialize genesis block
            InitializeGenesisBlock();
        }

        private void InitializeGenesisBlock()
        {
            var genesisBlock = new Block
            {
                Height = 0,
                PreviousHash = "0000000000000000000000000000000000000000000000000000000000000000",
                Timestamp = DateTime.UtcNow,
                Nonce = 0
            };
            genesisBlock.BlockHash = genesisBlock.ComputeBlockHash();
            _blockchain.Add(genesisBlock);
            _currentBlockHeight = 0;
        }

        public Task StartAsync(CancellationToken ct = default)
        {
            _logger.LogInformation("Starting Magnum Opus High-Performance Transaction Processor...");
            _cts = CancellationTokenSource.CreateLinkedTokenSource(ct);

            for (int i = 0; i < _options.WorkerCount; i++)
            {
                int workerId = i;
                _workerTasks.Add(Task.Run(() => ProcessingLoopAsync(workerId, _cts.Token), _cts.Token));
            }

            _logger.LogInformation("Transaction Processor started with {WorkerCount} parallel workers.", _options.WorkerCount);
            return Task.CompletedTask;
        }

        public async Task<bool> EnqueueTransactionAsync(Transaction tx, CancellationToken ct = default)
        {
            if (tx == null) throw new ArgumentNullException(nameof(tx));

            if (!_mempool.TryAdd(tx, out string reason))
            {
                _logger.LogWarning("Transaction {TxId} rejected by Mempool: {Reason}", tx.Id, reason);
                tx.UpdateStatus(TransactionStatus.Rejected, reason);
                return false;
            }

            await _processingChannel.Writer.WriteAsync(tx, ct);
            _logger.LogDebug("Transaction {TxId} enqueued for processing.", tx.Id);
            return true;
        }

        public Task<TransactionReceipt?> GetReceiptAsync(string transactionId)
        {
            _receipts.TryGetValue(transactionId, out var receipt);
            return Task.FromResult(receipt);
        }

        public Task<AccountState> GetAccountStateAsync(string address)
        {
            var state = _accounts.GetOrAdd(address, addr => new AccountState { Address = addr });
            return Task.FromResult(state);
        }

        public ProcessorMetrics GetMetrics() => _metrics;

        private async Task ProcessingLoopAsync(int workerId, CancellationToken ct)
        {
            _logger.LogDebug("Worker {WorkerId} processing loop initiated.", workerId);
            var reader = _processingChannel.Reader;
            var batch = new List<Transaction>(_options.MaxBatchSize);

            while (!ct.IsCancellationRequested)
            {
                try
                {
                    batch.Clear();
                    var timeoutToken = CancellationTokenSource.CreateLinkedTokenSource(ct);
                    timeoutToken.CancelAfter(_options.BatchTimeoutMs);

                    while (batch.Count < _options.MaxBatchSize)
                    {
                        if (reader.TryRead(out var tx))
                        {
                            batch.Add(tx);
                        }
                        else if (await reader.WaitToReadAsync(timeoutToken.Token).ConfigureAwait(false))
                        {
                            if (reader.TryRead(out tx))
                            {
                                batch.Add(tx);
                            }
                        }
                        else
                        {
                            break;
                        }
                    }
                }
                catch (OperationCanceledException) when (!ct.IsCancellationRequested)
                {
                    // Timeout reached for batch collection, process available batch
                }
                catch (Exception ex)
                {
                    _logger.LogError(ex, "Error occurred in worker {WorkerId} batch collection.", workerId);
                }

                if (batch.Count > 0)
                {
                    await ProcessBatchInternalAsync(batch, ct);
                }
            }
        }

        private async Task ProcessBatchInternalAsync(List<Transaction> batch, CancellationToken ct)
        {
            var blockIndex = Interlocked.Increment(ref _currentBlockHeight);
            var previousBlock = _blockchain.Last();
            var block = new Block
            {
                Height = blockIndex,
                PreviousHash = previousBlock.BlockHash,
                Timestamp = DateTime.UtcNow
            };

            foreach (var tx in batch)
            {
                ct.ThrowIfCancellationRequested();
                _metrics.IncrementProcessed();
                tx.UpdateStatus(TransactionStatus.Processing);

                var receipt = ExecuteTransaction(tx, blockIndex);
                _receipts[tx.Id] = receipt;
                _mempool.Remove(tx.Id);

                if (receipt.Status == TransactionStatus.Confirmed)
                {
                    _metrics.IncrementConfirmed();
                    _metrics.RecordFee(receipt.FeePaid);
                    block.AddTransaction(tx, receipt);
                }
                else
                {
                    _metrics.IncrementFailed();
                }
            }

            lock (_blockchain)
            {
                _blockchain.Add(block);
            }

            _logger.LogInformation("Block #{Height} mined with {TxCount} transactions. MerkleRoot: {MerkleRoot}",
                block.Height, block.Transactions.Count, block.MerkleRoot);

            await Task.CompletedTask;
        }

        private TransactionReceipt ExecuteTransaction(Transaction tx, long blockIndex)
        {
            var receipt = new TransactionReceipt
            {
                TransactionId = tx.Id,
                TransactionHash = tx.ComputeHash(),
                BlockIndex = blockIndex,
                Timestamp = DateTime.UtcNow
            };

            try
            {
                var senderState = _accounts.GetOrAdd(tx.Sender, addr => new AccountState { Address = addr });
                var recipientState = _accounts.GetOrAdd(tx.Recipient, addr => new AccountState { Address = addr });

                // Validate sender balance
                decimal totalCost = tx.CalculateTotalCost();
                decimal senderBalance = senderState.GetBalance(tx.TokenSymbol);

                if (senderBalance < totalCost)
                {
                    tx.UpdateStatus(TransactionStatus.Failed, "Insufficient funds for amount + gas fee.");
                    receipt.Status = TransactionStatus.Failed;
                    receipt.Logs.Add($"Execution failed: Insufficient {tx.TokenSymbol} balance. Required: {totalCost}, Available: {senderBalance}");
                    return receipt;
                }

                // Apply balances transfer
                if (senderState.Withdraw(tx.TokenSymbol, totalCost))
                {
                    recipientState.Deposit(tx.TokenSymbol, tx.Amount);
                    senderState.Nonce = Math.Max(senderState.Nonce + 1, tx.Nonce);

                    tx.GasUsed = 21000;
                    tx.FeePaid = tx.Fee;
                    tx.BlockIndex = blockIndex;
                    tx.ReceiptId = receipt.ReceiptId;
                    tx.UpdateStatus(TransactionStatus.Confirmed);

                    receipt.GasUsed = tx.GasUsed;
                    receipt.FeePaid = tx.FeePaid;
                    receipt.Status = TransactionStatus.Confirmed;
                    receipt.Logs.Add($"Successfully transferred {tx.Amount} {tx.TokenSymbol} from {tx.Sender} to {tx.Recipient}.");
                }
                else
                {
                    tx.UpdateStatus(TransactionStatus.Failed, "Failed to deduct sender balance.");
                    receipt.Status = TransactionStatus.Failed;
                    receipt.Logs.Add("Execution failed during balance deduction phase.");
                }
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "Unhandled exception during execution of transaction {TxId}", tx.Id);
                tx.UpdateStatus(TransactionStatus.Failed, ex.Message);
                receipt.Status = TransactionStatus.Failed;
                receipt.Logs.Add($"Execution Exception: {ex.Message}");
            }

            return receipt;
        }

        public async Task StopAsync(CancellationToken ct = default)
        {
            _logger.LogInformation("Stopping Transaction Processor workers...");
            _processingChannel.Writer.Complete();
            _cts?.Cancel();

            try
            {
                await Task.WhenAll(_workerTasks).ConfigureAwait(false);
            }
            catch (Exception ex) when (ex is OperationCanceledException)
            {
                // Worker cancellation expected
            }

            _logger.LogInformation("Transaction Processor successfully stopped.");
        }

        public async ValueTask DisposeAsync()
        {
            await StopAsync();
            _cts?.Dispose();
        }
    }
}
