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
            if (Amount > 1_000_000m) return false;
            if (Fee > 10m) return false;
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
            var rawHeader = $"{Height}:{PreviousHash}:{MerkleRoot}:{Timestamp:O}:{Nonce}";
            var hashBytes = sha256.ComputeHash(Encoding.UTF8.GetBytes(rawHeader));
            return Convert.ToHexString(hashBytes).ToLowerInvariant();
        }
    }

    // ============================================================================
    // Merkle Tree Helper
    // ============================================================================
    public static class MerkleTree
    {
        public static string ComputeMerkleRoot(IEnumerable<string> hashes)
        {
            var hashList = hashes.ToList();
            if (hashList.Count == 0)
                return Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes("EMPTY_BLOCK"))).ToLowerInvariant();
            if (hashList.Count == 1)
                return hashList[0];

            using var sha256 = SHA256.Create();
            var currentLayer = hashList;

            while (currentLayer.Count > 1)
            {
                var nextLayer = new List<string>();
                for (int i = 0; i < currentLayer.Count; i += 2)
                {
                    string left = currentLayer[i];
                    string right = (i + 1 < currentLayer.Count) ? currentLayer[i + 1] : left;
                    byte[] combined = Encoding.UTF8.GetBytes(left + right);
                    byte[] parentHash = sha256.ComputeHash(combined);
                    nextLayer.Add(Convert.ToHexString(parentHash).ToLowerInvariant());
                }
                currentLayer = nextLayer;
            }

            return currentLayer[0];
        }
    }

    // ============================================================================
    // Processor Metrics
    // ============================================================================
    public sealed class ProcessorMetrics
    {
        private long _totalEnqueued;
        private long _totalProcessed;
        private long _confirmedCount;
        private long _failedCount;
        private long _rejectedCount;
        private long _totalGasUsed;
        private long _blocksMinted;
        private double _totalProcessingMs;

        public long TotalEnqueued => Interlocked.Read(ref _totalEnqueued);
        public long TotalProcessed => Interlocked.Read(ref _totalProcessed);
        public long ConfirmedCount => Interlocked.Read(ref _confirmedCount);
        public long FailedCount => Interlocked.Read(ref _failedCount);
        public long RejectedCount => Interlocked.Read(ref _rejectedCount);
        public long TotalGasUsed => Interlocked.Read(ref _totalGasUsed);
        public long BlocksMinted => Interlocked.Read(ref _blocksMinted);

        public double AverageProcessingMs
        {
            get
            {
                long processed = TotalProcessed;
                return processed > 0 ? _totalProcessingMs / processed : 0.0;
            }
        }

        public void IncrementEnqueued() => Interlocked.Increment(ref _totalEnqueued);
        public void IncrementProcessed() => Interlocked.Increment(ref _totalProcessed);
        public void IncrementConfirmed() => Interlocked.Increment(ref _confirmedCount);
        public void IncrementFailed() => Interlocked.Increment(ref _failedCount);
        public void IncrementRejected() => Interlocked.Increment(ref _rejectedCount);
        public void AddGasUsed(long gas) => Interlocked.Add(ref _totalGasUsed, gas);
        public void IncrementBlocks() => Interlocked.Increment(ref _blocksMinted);

        public void RecordLatency(double milliseconds)
        {
            double initial, computed;
            do
            {
                initial = _totalProcessingMs;
                computed = initial + milliseconds;
            } while (Math.Abs(initial - Interlocked.CompareExchange(ref _totalProcessingMs, computed, initial)) > 0.0001);
        }

        public string SnapshotJson()
        {
            var dict = new Dictionary<string, object>
            {
                ["totalEnqueued"] = TotalEnqueued,
                ["totalProcessed"] = TotalProcessed,
                ["confirmedCount"] = ConfirmedCount,
                ["failedCount"] = FailedCount,
                ["rejectedCount"] = RejectedCount,
                ["totalGasUsed"] = TotalGasUsed,
                ["blocksMinted"] = BlocksMinted,
                ["avgProcessingMs"] = Math.Round(AverageProcessingMs, 2)
            };
            return JsonSerializer.Serialize(dict);
        }
    }

    // ============================================================================
    // Concurrent Ledger State
    // ============================================================================
    public sealed class LedgerState
    {
        private readonly ConcurrentDictionary<string, decimal> _balances = new();
        private readonly ConcurrentDictionary<string, ulong> _nonces = new();

        public decimal GetBalance(string account) => _balances.GetValueOrDefault(account, 100_000.0m);
        public ulong GetNonce(string account) => _nonces.GetValueOrDefault(account, 0UL);

        public void SetBalance(string account, decimal amount) => _balances[account] = amount;
        public void SetNonce(string account, ulong nonce) => _nonces[account] = nonce;

        public bool TryDebit(string account, decimal amount)
        {
            while (true)
            {
                decimal current = GetBalance(account);
                if (current < amount) return false;
                if (_balances.TryUpdate(account, current - amount, current))
                {
                    return true;
                }
            }
        }

        public void Credit(string account, decimal amount)
        {
            _balances.AddOrUpdate(account, amount, (_, current) => current + amount);
        }

        public ulong IncrementNonce(string account)
        {
            return _nonces.AddOrUpdate(account, 1UL, (_, current) => current + 1);
        }
    }

    // ============================================================================
    // Transaction Validation
    // ============================================================================
    public sealed class ValidationResult
    {
        public bool IsValid { get; }
        public string ErrorMessage { get; }

        private ValidationResult(bool isValid, string errorMessage)
        {
            IsValid = isValid;
            ErrorMessage = errorMessage;
        }

        public static ValidationResult Success() => new(true, string.Empty);
        public static ValidationResult Failure(string error) => new(false, error);
    }

    public interface ITransactionValidator
    {
        ValidationResult Validate(Transaction tx, LedgerState ledger);
    }

    public sealed class DefaultTransactionValidator : ITransactionValidator
    {
        public ValidationResult Validate(Transaction tx, LedgerState ledger)
        {
            if (tx == null) return ValidationResult.Failure("Transaction object is null.");
            if (!tx.IsValid()) return ValidationResult.Failure("Basic transaction validation constraints failed.");

            decimal totalCost = tx.CalculateTotalCost();
            decimal senderBalance = ledger.GetBalance(tx.Sender);
            if (senderBalance < totalCost)
            {
                return ValidationResult.Failure($"Insufficient balance. Account {tx.Sender} has {senderBalance}, required {totalCost}.");
            }

            ulong expectedNonce = ledger.GetNonce(tx.Sender);
            if (tx.Nonce < expectedNonce)
            {
                return ValidationResult.Failure($"Invalid nonce. Tx nonce: {tx.Nonce}, Expected >= {expectedNonce}.");
            }

            return ValidationResult.Success();
        }
    }

    // ============================================================================
    // Transaction Repository Interface & Implementation
    // ============================================================================
    public interface ITransactionRepository
    {
        void SaveTransaction(Transaction tx);
        void SaveReceipt(TransactionReceipt receipt);
        void SaveBlock(Block block);
        Transaction? GetTransaction(string txId);
        TransactionReceipt? GetReceipt(string receiptId);
        Block? GetBlock(long height);
        IEnumerable<Transaction> GetPendingTransactions();
        IEnumerable<Block> GetLatestBlocks(int count);
    }

    public sealed class InMemoryTransactionRepository : ITransactionRepository
    {
        private readonly ConcurrentDictionary<string, Transaction> _transactions = new();
        private readonly ConcurrentDictionary<string, TransactionReceipt> _receipts = new();
        private readonly ConcurrentDictionary<long, Block> _blocks = new();

        public void SaveTransaction(Transaction tx) => _transactions[tx.Id] = tx;
        public void SaveReceipt(TransactionReceipt receipt) => _receipts[receipt.ReceiptId] = receipt;
        public void SaveBlock(Block block) => _blocks[block.Height] = block;

        public Transaction? GetTransaction(string txId) => _transactions.GetValueOrDefault(txId);
        public TransactionReceipt? GetReceipt(string receiptId) => _receipts.GetValueOrDefault(receiptId);
        public Block? GetBlock(long height) => _blocks.GetValueOrDefault(height);

        public IEnumerable<Transaction> GetPendingTransactions() =>
            _transactions.Values.Where(t => t.Status == TransactionStatus.Pending || t.Status == TransactionStatus.Queued);

        public IEnumerable<Block> GetLatestBlocks(int count) =>
            _blocks.Values.OrderByDescending(b => b.Height).Take(count);
    }

    // ============================================================================
    // Transaction Processor Configuration
    // ============================================================================
    public sealed class TransactionProcessorConfig
    {
        public int BatchSize { get; set; } = 50;
        public int MaxConcurrency { get; set; } = Environment.ProcessorCount;
        public int MaxQueueCapacity { get; set; } = 50_000;
        public int BlockIntervalMs { get; set; } = 1_000;
        public decimal MinimumFee { get; set; } = 0.0001m;
        public bool AutoGenerateBlocks { get; set; } = true;
    }

    // ============================================================================
    // High-Performance Core Engine
    // ============================================================================
    public sealed class TransactionProcessor : IAsyncDisposable, IDisposable
    {
        private readonly TransactionProcessorConfig _config;
        private readonly ITransactionValidator _validator;
        private readonly ITransactionRepository _repository;
        private readonly LedgerState _ledger;
        private readonly ILogger<TransactionProcessor> _logger;
        private readonly ProcessorMetrics _metrics = new();

        private readonly Channel<Transaction> _channel;
        private readonly ConcurrentQueue<Transaction> _mempool = new();
        private readonly CancellationTokenSource _cts = new();

        private Task? _processingTask;
        private Task? _blockGenerationTask;
        private long _currentBlockHeight = 0;
        private string _lastBlockHash = "0000000000000000000000000000000000000000000000000000000000000000";

        public event EventHandler<TransactionReceipt>? TransactionProcessed;
        public event EventHandler<Block>? BlockMinted;

        public ProcessorMetrics Metrics => _metrics;
        public LedgerState Ledger => _ledger;
        public long CurrentBlockHeight => Interlocked.Read(ref _currentBlockHeight);

        public TransactionProcessor(
            TransactionProcessorConfig? config = null,
            ITransactionValidator? validator = null,
            ITransactionRepository? repository = null,
            LedgerState? ledger = null,
            ILogger<TransactionProcessor>? logger = null)
        {
            _config = config ?? new TransactionProcessorConfig();
            _validator = validator ?? new DefaultTransactionValidator();
            _repository = repository ?? new InMemoryTransactionRepository();
            _ledger = ledger ?? new LedgerState();
            _logger = logger ?? NullLogger<TransactionProcessor>.Instance;

            var channelOptions = new BoundedChannelOptions(_config.MaxQueueCapacity)
            {
                SingleReader = false,
                SingleWriter = false,
                FullMode = BoundedChannelFullMode.Wait
            };
            _channel = Channel.CreateBounded<Transaction>(channelOptions);
        }

        public void Start()
        {
            if (_processingTask != null) return;
            _logger.LogInformation("Starting Magnum Opus High-Performance Transaction Processor...");
            _processingTask = Task.Run(() => ProcessQueueAsync(_cts.Token));
            if (_config.AutoGenerateBlocks)
            {
                _blockGenerationTask = Task.Run(() => GenerateBlocksLoopAsync(_cts.Token));
            }
        }

        public async ValueTask<bool> EnqueueTransactionAsync(Transaction tx, CancellationToken cancellationToken = default)
        {
            if (tx == null) throw new ArgumentNullException(nameof(tx));

            tx.UpdateStatus(TransactionStatus.Queued);
            _repository.SaveTransaction(tx);
            _metrics.IncrementEnqueued();

            if (await _channel.Writer.WaitToWriteAsync(cancellationToken))
            {
                if (_channel.Writer.TryWrite(tx))
                {
                    _logger.LogDebug("Enqueued transaction {TxId}", tx.Id);
                    return true;
                }
            }
            return false;
        }

        private async Task ProcessQueueAsync(CancellationToken ct)
        {
            var reader = _channel.Reader;
            while (await reader.WaitToReadAsync(ct))
            {
                while (reader.TryRead(out var tx))
                {
                    if (ct.IsCancellationRequested) break;
                    ProcessSingleTransaction(tx);
                }
            }
        }

        private void ProcessSingleTransaction(Transaction tx)
        {
            var sw = Stopwatch.StartNew();
            tx.UpdateStatus(TransactionStatus.Processing);

            var valResult = _validator.Validate(tx, _ledger);
            if (!valResult.IsValid)
            {
                tx.UpdateStatus(TransactionStatus.Rejected, valResult.ErrorMessage);
                _metrics.IncrementRejected();
                _repository.SaveTransaction(tx);
                _logger.LogWarning("Transaction {TxId} rejected: {Reason}", tx.Id, valResult.ErrorMessage);
                return;
            }

            long gasEstimate = tx.Type switch
            {
                TransactionType.Transfer => 21_000,
                TransactionType.ContractCall => 85_000,
                TransactionType.TokenMint => 45_000,
                TransactionType.TokenBurn => 35_000,
                TransactionType.LiquiditySwap => 120_000,
                TransactionType.StakingDeposit => 65_000,
                TransactionType.NFTMint => 95_000,
                _ => 30_000
            };

            tx.GasUsed = gasEstimate;
            decimal totalDebit = tx.CalculateTotalCost();
            tx.FeePaid = tx.Fee + (gasEstimate * 0.00001m);

            if (!_ledger.TryDebit(tx.Sender, totalDebit))
            {
                tx.UpdateStatus(TransactionStatus.Failed, "Insufficient balance during execution.");
                _metrics.IncrementFailed();
                _repository.SaveTransaction(tx);
                return;
            }

            _ledger.Credit(tx.Recipient, tx.Amount);
            _ledger.IncrementNonce(tx.Sender);

            tx.UpdateStatus(TransactionStatus.Confirmed);
            _mempool.Enqueue(tx);

            sw.Stop();
            _metrics.IncrementProcessed();
            _metrics.IncrementConfirmed();
            _metrics.AddGasUsed(tx.GasUsed);
            _metrics.RecordLatency(sw.Elapsed.TotalMilliseconds);

            _repository.SaveTransaction(tx);
        }

        private async Task GenerateBlocksLoopAsync(CancellationToken ct)
        {
            while (!ct.IsCancellationRequested)
            {
                try
                {
                    await Task.Delay(_config.BlockIntervalMs, ct);
                    MintNextBlock();
                }
                catch (OperationCanceledException)
                {
                    break;
                }
                catch (Exception ex)
                {
                    _logger.LogError(ex, "Error producing block.");
                }
            }
        }

        public Block? MintNextBlock()
        {
            var batch = new List<Transaction>();
            while (batch.Count < _config.BatchSize && _mempool.TryDequeue(out var tx))
            {
                batch.Add(tx);
            }

            if (batch.Count == 0) return null;

            long blockHeight = Interlocked.Increment(ref _currentBlockHeight);
            var receipts = new List<TransactionReceipt>();
            var txHashes = new List<string>();

            foreach (var tx in batch)
            {
                tx.BlockIndex = blockHeight;
                string txHash = tx.ComputeHash();
                txHashes.Add(txHash);

                var receipt = new TransactionReceipt
                {
                    TransactionId = tx.Id,
                    TransactionHash = txHash,
                    BlockIndex = blockHeight,
                    GasUsed = tx.GasUsed,
                    FeePaid = tx.FeePaid,
                    Status = tx.Status,
                    Logs = new List<string>
                    {
                        $"Executed {tx.Type} of {tx.Amount} {tx.TokenSymbol} from {tx.Sender} to {tx.Recipient}",
                        $"Gas consumed: {tx.GasUsed}, Fee: {tx.FeePaid}"
                    }
                };

                tx.ReceiptId = receipt.ReceiptId;
                _repository.SaveReceipt(receipt);
                receipts.Add(receipt);

                TransactionProcessed?.Invoke(this, receipt);
            }

            string merkleRoot = MerkleTree.ComputeMerkleRoot(txHashes);

            var block = new Block
            {
                Height = blockHeight,
                PreviousHash = _lastBlockHash,
                MerkleRoot = merkleRoot,
                Timestamp = DateTime.UtcNow,
                Nonce = (ulong)Random.Shared.NextInt64(),
                Transactions = batch,
                Receipts = receipts
            };

            block.BlockHash = block.ComputeBlockHash();
            _lastBlockHash = block.BlockHash;

            _repository.SaveBlock(block);
            _metrics.IncrementBlocks();

            _logger.LogInformation("Minted Block #{Height} with {Count} txs. Hash: {Hash}", block.Height, block.Transactions.Count, block.BlockHash);
            BlockMinted?.Invoke(this, block);

            return block;
        }

        public void Dispose()
        {
            _cts.Cancel();
            _cts.Dispose();
        }

        public async ValueTask DisposeAsync()
        {
            _channel.Writer.Complete();
            _cts.Cancel();
            if (_processingTask != null)
            {
                try { await _processingTask; } catch { }
            }
            if (_blockGenerationTask != null)
            {
                try { await _blockGenerationTask; } catch { }
            }
            _cts.Dispose();
        }
    }
}
