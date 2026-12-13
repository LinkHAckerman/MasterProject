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
            // Use immutable fields for signing payload, not ToString() which includes mutable status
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

        /// <summary>
        /// Simulated signing using a private key string.
        /// NOTE: This is a simulation only. Production code should use proper cryptographic signing (ECDSA, Ed25519).
        /// </summary>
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

        /// <summary>
        /// Simulated signature verification using a public key string.
        /// NOTE: This is a simulation only. Production code should use proper cryptographic verification.
        /// </summary>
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
        private readonly object _metricsLock = new();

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
        /// <param name="logger">Optional logger instance.</param>
        /// <param name="boundedCapacity">Maximum capacity of the internal channel.</param>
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
        /// <param name="tx">The transaction to enqueue.</param/// <param name="cancellationToken">Cancellation token.</param>
        /// <returns>A ValueTask that completes when the transaction is enqueued.</returns>
        public async ValueTask EnqueueAsync(Transaction tx, CancellationToken cancellationToken = default)
        {
            if (tx == null) throw new ArgumentNullException(nameof(tx));
            if (_disposed) throw new ObjectDisposedException(nameof(TransactionProcessor));

            tx.UpdateStatus(TransactionStatus.Queued);
            NotifyStatusChange(tx, TransactionStatus.Queued);

            var written = await _channel.Writer.WriteAsync(tx, cancellationToken).ConfigureAwait(false);
            if (!written)
            {
                throw new InvalidOperationException("Channel closed before transaction could be enqueued.");
            }

            Interlocked.Increment(ref _totalEnqueued);
        }

        /// <summary>
        /// Enqueue multiple transactions as a batch.
        /// </summary>
        public async ValueTask EnqueueBatchAsync(IEnumerable<Transaction> transactions, CancellationToken cancellationToken = default)
        {
            if (transactions == null) throw new ArgumentNullException(nameof(transactions));
            if (_disposed) throw new ObjectDisposedException(nameof(TransactionProcessor));

            foreach (var tx in transactions)
            {
                if (tx == null) continue;
                tx.UpdateStatus(TransactionStatus.Queued);
                NotifyStatusChange(tx, TransactionStatus.Queued);
                await _channel.Writer.WriteAsync(tx, cancellationToken).ConfigureAwait(false);
                Interlocked.Increment(ref _totalEnqueued);
            }
        }

        /// <summary>
        /// Read a batch of transactions from the queue for external processing.
        /// </summary>
        public async IAsyncEnumerable<Transaction> ReadBatchAsync(int batchSize = 100, [System.Runtime.CompilerServices.EnumeratorCancellation] CancellationToken cancellationToken = default)
        {
            if (_disposed) throw new ObjectDisposedException(nameof(TransactionProcessor));
            if (batchSize <= 0) throw new ArgumentOutOfRangeException(nameof(batchSize));

            int count = 0;
            while (count < batchSize && await _channel.Reader.WaitToReadAsync(cancellationToken).ConfigureAwait(false))
            {
                while (count < batchSize && _channel.Reader.TryRead(out var tx))
                {
                    yield return tx;
                    count++;
                }
            }
        }

        /// <summary>
        /// Get a transaction receipt by transaction ID.
        /// </summary>
        public bool TryGetReceipt(string transactionId, out TransactionReceipt? receipt)
        {
            return _receipts.TryGetValue(transactionId, out receipt);
        }

        /// <summary>
        /// Get a processed transaction by ID.
        /// </summary>
        public bool TryGetTransaction(string transactionId, out Transaction? transaction)
        {
            return _processedTransactions.TryGetValue(transactionId, out transaction);
        }

        /// <summary>
        /// Get current processor metrics.
        /// </summary>
        public ProcessorMetrics GetMetrics()
        {
            lock (_metricsLock)
            {
                return new ProcessorMetrics
                {
                    TotalEnqueued = _totalEnqueued,
                    TotalProcessed = _totalProcessed,
                    ConfirmedCount = _confirmedCount,
                    FailedCount = _failedCount,
                    TotalGasUsed = _totalGasUsed,
                    TotalFeesCollected = _totalFeesCollected,
                    AverageProcessingMs = _totalProcessed > 0 ? _totalProcessingTimeMs / _totalProcessed : 0,
                    ActiveQueueDepth = _channel.Reader.Count
                };
            }
        }

        /// <summary>
        /// Get current block height (simulated).
        /// </summary>
        public long CurrentBlockHeight => Interlocked.Read(ref _currentBlockHeight);

        private async Task ProcessLoopAsync()
        {
            try
            {
                await foreach (var tx in _channel.Reader.ReadAllAsync(_cts.Token).ConfigureAwait(false))
                {
                    if (_cts.Token.IsCancellationRequested) break;
                    await ProcessTransactionAsync(tx).ConfigureAwait(false);
                }
            }
            catch (OperationCanceledException) when (_cts.Token.IsCancellationRequested)
            {
                // Expected on shutdown
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "Transaction processing loop terminated unexpectedly.");
            }
        }

        private async Task ProcessTransactionAsync(Transaction tx)
        {
            var stopwatch = Stopwatch.StartNew();
            try
            {
                tx.UpdateStatus(TransactionStatus.Processing);
                NotifyStatusChange(tx, TransactionStatus.Processing);

                // Validate transaction
                if (!tx.IsValid())
                {
                    tx.UpdateStatus(TransactionStatus.Rejected, "Transaction validation failed");
                    await HandleFailureAsync(tx, new InvalidOperationException("Transaction validation failed")).ConfigureAwait(false);
                    return;
                }

                // Simulate network validation
                if (!tx.ValidateNetworkConstraints())
                {
                    tx.UpdateStatus(TransactionStatus.Rejected, "Network constraints validation failed");
                    await HandleFailureAsync(tx, new InvalidOperationException("Network constraints validation failed")).ConfigureAwait(false);
                    return;
                }

                // Simulate processing delay
                await Task.Delay(_processingDelay, _cts.Token).ConfigureAwait(false);

                // Simulate gas usage based on transaction type
                tx.GasUsed = tx.Type switch
                {
                    TransactionType.Transfer => 21000,
                    TransactionType.ContractCall => 50000,
                    TransactionType.TokenMint => 65000,
                    TransactionType.TokenBurn => 30000,
                    TransactionType.LiquiditySwap => 150000,
                    TransactionType.StakingDeposit => 45000,
                    TransactionType.NFTMint => 80000,
                    _ => 21000
                };

                // Calculate fee paid
                tx.FeePaid = tx.Fee + (tx.GasUsed * 0.00001m);

                // Assign block index
                tx.BlockIndex = Interlocked.Increment(ref _currentBlockHeight);
                tx.ReceiptId = Guid.NewGuid().ToString("N");

                // Create receipt
                var receipt = new TransactionReceipt
                {
                    ReceiptId = tx.ReceiptId,
                    TransactionId = tx.Id,
                    TransactionHash = tx.ComputeHash(),
                    BlockIndex = tx.BlockIndex,
                    GasUsed = tx.GasUsed,
                    FeePaid = tx.FeePaid,
                    Status = TransactionStatus.Confirmed,
                    Timestamp = DateTime.UtcNow,
                    Logs = new List<string> { $"Transaction {tx.Id} confirmed in block {tx.BlockIndex}" }
                };

                tx.UpdateStatus(TransactionStatus.Confirmed);
                NotifyStatusChange(tx, TransactionStatus.Confirmed);

                _processedTransactions[tx.Id] = tx;
                _receipts[tx.Id] = receipt;

                Interlocked.Increment(ref _totalProcessed);
                Interlocked.Increment(ref _confirmedCount);
                Interlocked.Add(ref _totalGasUsed, tx.GasUsed);
                Interlocked.Add(ref _totalFeesCollected, tx.FeePaid);

                // Fire event
                if (TransactionProcessed != null)
                {
                    try { await TransactionProcessed(tx).ConfigureAwait(false); }
                    catch (Exception ex) { _logger.LogWarning(ex, "TransactionProcessed event handler threw exception."); }
                }
            }
            catch (OperationCanceledException) when (_cts.Token.IsCancellationRequested)
            {
                tx.UpdateStatus(TransactionStatus.Cancelled, "Processing cancelled during shutdown");
                NotifyStatusChange(tx, TransactionStatus.Cancelled);
            }
            catch (Exception ex)
            {
                tx.UpdateStatus(TransactionStatus.Failed, ex.Message);
                await HandleFailureAsync(tx, ex).ConfigureAwait(false);
            }
            finally
            {
                stopwatch.Stop();
                lock (_metricsLock)
                {
                    _totalProcessingTimeMs += stopwatch.Elapsed.TotalMilliseconds;
                }
            }
        }

        private async Task HandleFailureAsync(Transaction tx, Exception? ex)
        {
            Interlocked.Increment(ref _totalProcessed);
            Interlocked.Increment(ref _failedCount);
            _processedTransactions[tx.Id] = tx;

            var receipt = new TransactionReceipt
            {
                ReceiptId = Guid.NewGuid().ToString("N"),
                TransactionId = tx.Id,
                TransactionHash = tx.ComputeHash(),
                BlockIndex = -1,
                GasUsed = 0,
                FeePaid = 0,
                Status = tx.Status,
                Timestamp = DateTime.UtcNow,
                Logs = new List<string> { ex?.Message ?? "Unknown error" }
            };
            _receipts[tx.Id] = receipt;

            if (TransactionFailed != null)
            {
                try { await TransactionFailed(tx, ex).ConfigureAwait(false); }
                catch (Exception handlerEx) { _logger.LogWarning(handlerEx, "TransactionFailed event handler threw exception."); }
            }
        }

        private void NotifyStatusChange(Transaction tx, TransactionStatus newStatus)
        {
            try
            {
                StatusChanged?.Invoke(tx, newStatus);
            }
            catch (Exception ex)
            {
                _logger.LogWarning(ex, "StatusChanged event handler threw exception.");
            }
        }

        /// <summary>
        /// Gracefully shutdown the processor, waiting for queued transactions to complete.
        /// </summary>
        public async ValueTask DisposeAsync()
        {
            if (_disposed) return;
            _disposed = true;

            _channel.Writer.Complete();
            _cts.Cancel();

            try
            {
                await _backgroundTask.ConfigureAwait(false);
            }
            catch (OperationCanceledException)
            {
                // Expected
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "Error during TransactionProcessor shutdown.");
            }

            _cts.Dispose();
            _logger.LogInformation("TransactionProcessor stopped. Processed: {Count}", _totalProcessed);
        }

        /// <summary>
        /// Synchronous dispose - calls DisposeAsync and waits.
        /// </summary>
        public void Dispose()
        {
            DisposeAsync().AsTask().GetAwaiter().GetResult();
            GC.SuppressFinalize(this);
        }
    }
}