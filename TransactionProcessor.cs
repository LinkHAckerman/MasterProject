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
        /// Simulated signature verification using a public key string.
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
        private double _averageProcessingMs;
        private int _activeQueueDepth;

        public TransactionProcessor(int channelCapacity = 10000)
        {
            var channelOptions = new BoundedChannelOptions(channelCapacity)
            {
                Full = true,
                SingleReader = true,
                SingleWriter = false,
                AllowSynchronousContinuations = false,
                CancelOnClose = true
            };
            _channel = Channel.CreateBounded<Transaction>(channelCapacity);
            _logger = NullLogger<TransactionProcessor>.Instance;
            _backgroundTask = Task.Run(async () => await ProcessQueueAsync(_cts.Token));
        }

        public async IAsyncEnumerable<Transaction> ReadBatchAsync(int batchSize = 100)
        {
            while (_channel.Reader.TryRead(out var batch))
            {
                var count = 0;
                while (count < batchSize && _channel.Reader.TryRead(out var tx))
                {
                    yield return tx;
                    count++;
                }
                if (count > 0) await Task.Delay(1).ConfigureAwait(false);
            }
        }

        public void Enqueue(Transaction transaction)
        {
            if (transaction == null) throw new ArgumentNullException(nameof(transaction));
            if (!transaction.IsValid()) throw new InvalidOperationException("Cannot enqueue invalid transaction.");
            _channel.Writer.WriteAsync(transaction).GetAwaiter().GetResult();
            Interlocked.Increment(ref _totalEnqueued);
        }

        public IReadOnlyCollection<Transaction> GetProcessedTransactions()
        {
            return _processedTransactions.Values.ToList().AsReadOnly();
        }

        public IReadOnlyCollection<TransactionReceipt> GetReceipts()
        {
            return _receipts.Values.ToList().AsReadOnly();
        }

        public ProcessorMetrics GetMetrics()
        {
            return new ProcessorMetrics
            {
                TotalEnqueued = _totalEnqueued,
                TotalProcessed = _totalProcessed,
                ConfirmedCount = _confirmedCount,
                FailedCount = _failedCount,
                TotalGasUsed = _totalGasUsed,
                TotalFeesCollected = _totalFeesCollected,
                AverageProcessingMs = _averageProcessingMs,
                ActiveQueueDepth = _activeQueueDepth
            };
        }

        private async Task ProcessQueueAsync(CancellationToken cancellationToken)
        {
            while (!cancellationToken.IsCancellationRequested)
            {
                try
                {
                    var transaction = await _channel.Reader.ReadAsync(cancellationToken).ConfigureAwait(false);

                    if (transaction == null) break;

                    Interlocked.Increment(ref _activeQueueDepth);
                    var stopwatch = System.Diagnostics.Stopwatch.StartNew();

                    try
                    {
                        await ProcessTransactionAsync(transaction, cancellationToken).ConfigureAwait(false);

                        Interlocked.Increment(ref _confirmedCount);
                        Interlocked.Increment(ref _totalGasUsed, GasUsed);
                        Interlocked.Add(ref _totalFeesCollected, Fee);
                    }
                    catch (Exception ex)
                    {
                        _logger?.LogError(ex, "Transaction processing failed: {TxId}", transaction.Id);
                        transaction.UpdateStatus(TransactionStatus.Failed, ex.Message);
                        Interlocked.Increment(ref _failedCount);
                    }
                    finally
                    {
                        Interlocked.Decrement(ref _activeQueueDepth);
                        Interlocked.Increment(ref _totalProcessed);
                    }
                }
                catch (OperationCanceledException)
                {
                    break;
                }
                catch (Exception ex)
                {
                    _logger?.LogError(ex, "Queue processing error");
                }
            }
        }

        private async Task ProcessTransactionAsync(Transaction transaction, CancellationToken cancellationToken)
        {
            if (transaction.Type == TransactionType.Transfer)
            {
                await Task.Delay(1, cancellationToken).ConfigureAwait(false); // Simulated processing
                transaction.GasUsed = 21000;
                transaction.UpdateStatus(TransactionStatus.Confirmed);
            }
            else if (transaction.Type == TransactionType.ContractCall)
            {
                await Task.Delay(5, cancellationToken).ConfigureAwait(false);
                transaction.GasUsed = 50000;
                transaction.UpdateStatus(TransactionStatus.Confirmed);
            }
            else if (transaction.Type == TransactionType.TokenMint)
            {
                await Task.Delay(10, cancellationToken).ConfigureAwait(false);
                transaction.GasUsed = 100000;
                transaction.UpdateStatus(TransactionStatus.Confirmed);
            }
            else if (transaction.Type == TransactionType.TokenBurn)
            {
                await Task.Delay(5, cancellationToken).ConfigureAwait(false);
                transaction.GasUsed = 50000;
                transaction.UpdateStatus(TransactionStatus.Confirmed);
            }
            else if (transaction.Type == TransactionType.StakingDeposit)
            {
                await Task.Delay(15, cancellationToken).ConfigureAwait(false);
                transaction.GasUsed = 80000;
                transaction.UpdateStatus(TransactionStatus.Confirmed);
            }
            else if (transaction.Type == TransactionType.LiquiditySwap)
            {
                await Task.Delay(20, cancellationToken).ConfigureAwait(false);
                transaction.GasUsed = 150000;
                transaction.UpdateStatus(TransactionStatus.Confirmed);
            }
            else if (transaction.Type == TransactionType.NFTMint)
            {
                await Task.Delay(15, cancellationToken).ConfigureAwait(false);
                transaction.GasUsed = 75000;
                transaction.UpdateStatus(TransactionStatus.Confirmed);
            }
            else
            {
                transaction.UpdateStatus(TransactionStatus.Rejected, "Unknown transaction type");
                throw new InvalidOperationException("Unknown transaction type");
            }
        }

        public void Dispose()
        {
            _cts.Cancel();
            _channel.Writer.Complete();
        }

        public async ValueTask DisposeAsync()
        {
            Dispose();
            await _backgroundTask.WaitAsync(CancellationToken.None).ConfigureAwait(false);
        }
    }
}