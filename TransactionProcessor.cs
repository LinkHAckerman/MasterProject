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
        public string ReceiptId { get; set; } = string.Empty;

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
            return Encoding.UTF8.GetBytes(ToString());
        }

        public string ComputeHash()
        {
            using var sha256 = SHA256.Create();
            var rawString = $"{Id}:{Sender}:{Recipient}:{Amount}:{Fee}:{Nonce}:{TokenSymbol}:{Type}:{Payload}";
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

        /// <summary>
        /// Simulated signing using a private key string.
        /// </summary>
        public void Sign(string privateKey)
        {
            if (string.IsNullOrEmpty(privateKey))
                throw new ArgumentException("Private key must be provided for signing.");

            using var sha256 = SHA256.Create();
            var combined = Encoding.UTF8.GetBytes(ComputeHash() + privateKey);
            var sigBytes = sha256.ComputeHash(combined);
            Signature = Convert.ToBase64String(sigBytes);
        }

        /// <summary>
        /// Simulated verification using a public key string.
        /// </summary>
        public bool VerifySignature(string publicKey)
        {
            if (string.IsNullOrEmpty(publicKey)) return false;
            using var sha256 = SHA256.Create();
            var combined = Encoding.UTF8.GetBytes(ComputeHash() + publicKey);
            var expected = Convert.ToBase64String(sha256.ComputeHash(combined));
            return expected == Signature;
        }
    }

    // ============================================================================
    // Processor Metrics
    // ============================================================================
    public sealed class ProcessorMetrics
    {
        public long TotalEnqueued { get; set; }
        public long TotalProcessed { get; set; }
        public long ConfirmedCount { get; set; }
        public long FailedCount { get; set; }
        public long TotalGasUsed { get; set; }
        public decimal TotalFeesCollected { get; set; }
        public double AverageProcessingMs { get; set; }
        public int ActiveQueueDepth { get; set; }
    }

    // ============================================================================
    // TransactionProcessor – handles queuing, validation and async processing of
    // Transaction objects. Utilises System.Threading.Channels for high-throughput
    // back-pressure aware pipelines.
    // ============================================================================
    public class TransactionProcessor : IAsyncDisposable, IDisposable
    {
        private readonly Channel<Transaction> _channel;
        private readonly ILogger<TransactionProcessor> _logger;
        private readonly CancellationTokenSource _cts = new();
        private readonly Task _backgroundTask;
        private readonly TimeSpan _processingDelay = TimeSpan.FromMilliseconds(50);
        private readonly ConcurrentDictionary<string, Transaction> _processedTransactions = new();
        private readonly ConcurrentDictionary<string, TransactionReceipt> _receipts = new();

        private long _totalEnqueued;
        private long _totalProcessed;
        private long _confirmedCount;
        private long _failedCount;
        private long _totalGasUsed;
        private decimal _totalFeesCollected;
        private double _totalProcessingTimeMs;
        private long _currentBlockHeight = 1000000;
        private bool _disposed;

        /// <summary>
        /// Event raised after a transaction has been processed and confirmed.
        /// </summary>
        public event Func<Transaction, Task>? TransactionProcessed;

        /// <summary>
        /// Event raised when a transaction processing fails.
        /// </summary>
        public event Func<Transaction, Exception?, Task>? TransactionFailed;

        /// <summary>
        /// Event raised whenever a transaction status changes.
        /// </summary>
        public event Action<Transaction, TransactionStatus>? StatusChanged;

        /// <summary>
        /// Number of transactions currently waiting in the channel queue.
        /// </summary>
        public int QueuedCount => _channel.Reader.Count;

        /// <summary>
        /// Total number of transactions processed (both confirmed and failed).
        /// </summary>
        public int ProcessedCount => _processedTransactions.Count;

        /// <summary>
        /// Initializes a new instance of the <see cref="TransactionProcessor"/> class.
        /// </summary>
        public TransactionProcessor(ILogger<TransactionProcessor>? logger = null, int boundedCapacity = 10_000)
        {
            _logger = logger ?? NullLogger<TransactionProcessor>.Instance;
            var options = new BoundedChannelOptions(boundedCapacity)
            {
                FullMode = BoundedChannelFullMode.Wait,
                SingleReader = true,
                SingleWriter = false
            };
            _channel = Channel.CreateBounded<Transaction>(options);
            _backgroundTask = Task.Run(ProcessLoopAsync);
            _logger.LogInformation("TransactionProcessor started with capacity {Capacity}.", boundedCapacity);
        }

        /// <summary>
        /// Enqueue a transaction for asynchronous processing pipeline.
        /// </summary>
        public async ValueTask EnqueueAsync(Transaction tx)
        {
            if (tx == null) throw new ArgumentNullException(nameof(tx));
            if (_disposed) throw new ObjectDisposedException(nameof(TransactionProcessor));

            tx.UpdateStatus(TransactionStatus.Queued);
            NotifyStatusChange(tx, TransactionStatus.Queued);

            var written = await _channel.Writer.WriteAsync(tx, _cts.Token).ConfigureAwait(false);
            if (written)
            {
                Interlocked.Increment(ref _totalEnqueued);
            }
            else
            {
                _logger.LogWarning("Failed to write transaction {TxId} to channel - buffer full", tx.Id);
            }
        }

        /// <summary>
        /// Enqueue a collection of transactions sequentially.
        /// </summary>
        public async Task EnqueueBatchAsync(IEnumerable<Transaction> transactions)
        {
            if (transactions == null) throw new ArgumentNullException(nameof(transactions));

            foreach (var tx in transactions)
            {
                await EnqueueAsync(tx).ConfigureAwait(false);
            }
        }

        /// <summary>
        /// Retrieves a processed transaction by ID if present.
        /// </summary>
        public bool TryGetTransaction(string id, out Transaction? tx)
        {
            return _processedTransactions.TryGetValue(id, out tx);
        }

        /// <summary>
        /// Retrieves an execution receipt by receipt ID if present.
        /// </summary>
        public bool TryGetReceipt(string receiptId, out TransactionReceipt? receipt)
        {
            return _receipts.TryGetValue(receiptId, out receipt);
        }

        /// <summary>
        /// Generates real-time performance and throughput metrics.
        /// </summary>
        public ProcessorMetrics GetMetrics()
        {
            long processed = Interlocked.Read(ref _totalProcessed);
            double totalMs = Interlocked.CompareExchange(ref _totalProcessingTimeMs, 0.0, 0.0);
            double avgMs = processed > 0 ? totalMs / processed : 0.0;

            return new ProcessorMetrics
            {
                TotalEnqueued = Interlocked.Read(ref _totalEnqueued),
                TotalProcessed = processed,
                ConfirmedCount = Interlocked.Read(ref _confirmedCount),
                FailedCount = Interlocked.Read(ref _failedCount),
                TotalGasUsed = Interlocked.Read(ref _totalGasUsed),
                TotalFeesCollected = _totalFeesCollected,
                AverageProcessingMs = Math.Round(avgMs, 2),
                ActiveQueueDepth = QueuedCount
            };
        }

        /// <summary>
        /// Attempts to cancel a queued or pending transaction.
        /// </summary>
        public bool CancelTransaction(string id)
        {
            if (_processedTransactions.TryGetValue(id, out var tx))
            {
                if (tx.Status == TransactionStatus.Pending || tx.Status == TransactionStatus.Queued)
                {
                    tx.UpdateStatus(TransactionStatus.Cancelled, "Cancelled by user request.");
                    NotifyStatusChange(tx, TransactionStatus.Cancelled);
                    return true;
                }
            }
            return false;
        }

        private async Task ProcessLoopAsync()
        {
            _logger.LogInformation("Background transaction processing loop initialized.");
            
            try
            {Reader:
                while (await _channel.Reader.WaitToReadAsync(_cts.Token).ConfigureAwait(false))
                {
                    while (_channel.Reader.TryRead(out var tx))
                    {
                        if (_cts.Token.IsCancellationRequested) break;
                        await ProcessSingleTransactionAsync(tx).ConfigureAwait(false);
                    }
                }
            }
            catch (OperationCanceledException)
            {
                _logger.LogInformation("Transaction processing loop cancellation requested.");
            }
            catch (Exception ex)
            {
                _logger.LogCritical(ex, "Fatal error in TransactionProcessor processing loop.");
            }
        }

        private async Task ProcessSingleTransactionAsync(Transaction tx)
        {
            if (tx.Status == TransactionStatus.Cancelled)
            {
                _logger.LogInformation("Skipping cancelled transaction {TxId}.", tx.Id);
                return;
            }

            var stopwatch = Stopwatch.StartNew();
            tx.UpdateStatus(TransactionStatus.Processing);
            NotifyStatusChange(tx, TransactionStatus.Processing);

            try
            {
                if (!tx.IsValid())
                {
                    throw new InvalidOperationException($"Transaction validation failed: Sender='{tx.Sender}', Recipient='{tx.Recipient}', Amount={tx.Amount}");
                }

                if (!tx.ValidateNetworkConstraints())
                {
                    throw new InvalidOperationException("Transaction violated network constraint limits.");
                }

                // Simulate state update & pipeline delay
                await Task.Delay(_processingDelay, _cts.Token).ConfigureAwait(false);

                // On-chain execution simulation
                var receipt = ExecuteOnChainLogic(tx);

                tx.GasUsed = receipt.GasUsed;
                tx.FeePaid = tx.Fee + (tx.GasUsed * 0.00001m);
                tx.BlockIndex = receipt.BlockIndex;
                tx.ReceiptId = receipt.ReceiptId;
                tx.UpdateStatus(TransactionStatus.Confirmed);

                _receipts[receipt.ReceiptId] = receipt;
                _processedTransactions[tx.Id] = tx;

                Interlocked.Increment(ref _confirmedCount);
                Interlocked.Add(ref _totalGasUsed, tx.GasUsed);

                lock (this)
                {
                    _totalFeesCollected += tx.FeePaid;
                }

                NotifyStatusChange(tx, TransactionStatus.Confirmed);

                if (TransactionProcessed != null)
                {
                    await TransactionProcessed.Invoke(tx).ConfigureAwait(false);
                }

                _logger.LogInformation("Transaction {TxId} confirmed in block #{BlockIndex}. Gas used: {GasUsed}.", tx.Id, tx.BlockIndex, tx.GasUsed);
            }
            catch (Exception ex)
            {
                tx.UpdateStatus(TransactionStatus.Failed, ex.Message);
                _processedTransactions[tx.Id] = tx;

                Interlocked.Increment(ref _failedCount);
                NotifyStatusChange(tx, TransactionStatus.Failed);

                if (TransactionFailed != null)
                {
                    await TransactionFailed.Invoke(tx, ex).ConfigureAwait(false);
                }

                _logger.LogError(ex, "Transaction {TxId} failed processing.", tx.Id);
            }
            finally
            {
                stopwatch.Stop();
                Interlocked.Increment(ref _totalProcessed);
                
                double elapsed = stopwatch.Elapsed.TotalMilliseconds;
                lock (this)
                {
                    _totalProcessingTimeMs += elapsed;
                }
            }
        }

        private TransactionReceipt ExecuteOnChainLogic(Transaction tx)
        {
            long blockNumber = Interlocked.Increment(ref _currentBlockHeight);
            long estimatedGas = tx.Type switch
            {
                TransactionType.Transfer => 21_000,
                TransactionType.TokenMint => 65_000,
                TransactionType.TokenBurn => 45_000,
                TransactionType.ContractCall => 120_000,
                TransactionType.LiquiditySwap => 180_000,
                TransactionType.StakingDeposit => 95_000,
                TransactionType.NFTMint => 150_000,
                _ => 30_000
            };

            var receipt = new TransactionReceipt
            {
                ReceiptId = $"rcpt_{Guid.NewGuid():N}",
                TransactionId = tx.Id,
                TransactionHash = tx.ComputeHash(),
                BlockIndex = blockNumber,
                GasUsed = estimatedGas,
                FeePaid = tx.Fee + (estimatedGas * 0.00001m),
                Status = TransactionStatus.Confirmed,
                Timestamp = DateTime.UtcNow,
                Logs = new List<string>
                {
                    $"Log: Executed {tx.Type} for {tx.Amount} {tx.TokenSymbol}",
                    $"Log: Transfer from {tx.Sender} to {tx.Recipient}",
                    $"Log: State root updated at block {blockNumber}"
                }
            };

            return receipt;
        }

        private void NotifyStatusChange(Transaction tx, TransactionStatus status)
        {
            try
            {
                StatusChanged?.Invoke(tx, status);
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "Error executing StatusChanged handler for {TxId}", tx.Id);
            }
        }

        public void Dispose()
        {
            Dispose(true);
            GC.SuppressFinalize(this);
        }

        public async ValueTask DisposeAsync()
        {
            await DisposeAsyncCore().ConfigureAwait(false);
            Dispose(false);
            GC.SuppressFinalize(this);
        }

        protected virtual void Dispose(bool disposing)
        {
            if (!_disposed)
            {
                if (disposing)
                {
                    _cts.Cancel();
                    _cts.Dispose();
                }
                _disposed = true;
            }
        }

        protected virtual async ValueTask DisposeAsyncCore()
        {
            if (!_disposed)
            {
                _cts.Cancel();
                _channel.Writer.Complete();

                try
                {
                    await _backgroundTask.ConfigureAwait(false);
                }
                catch (OperationCanceledException) { }

                _cts.Dispose();
                _disposed = true;
            }
        }
    }
}