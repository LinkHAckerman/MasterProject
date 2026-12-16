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
        public long CurrentQueueSize { get; set; }
        public DateTime LastProcessedTime { get; set; } = DateTime.UtcNow;
        public TimeSpan ProcessingTime { get; set; }
        public long TransactionsPerSecond { get; set; }
    }

    // ============================================================================
    // Transaction Processor
    // ============================================================================
    public sealed class TransactionProcessor : IDisposable
    {
        private readonly Channel<Transaction> _transactionChannel;
        private readonly ConcurrentDictionary<string, Transaction> _pendingTransactions;
        private readonly ConcurrentDictionary<string, TransactionReceipt> _transactionReceipts;
        private readonly ILogger<TransactionProcessor> _logger;
        private readonly CancellationTokenSource _cts;
        private readonly Task _processingTask;
        private readonly ProcessorMetrics _metrics;
        private readonly Stopwatch _processingStopwatch;
        private readonly object _metricsLock = new object();

        public TransactionProcessor(ILogger<TransactionProcessor>? logger = null)
        {
            _logger = logger ?? NullLogger<TransactionProcessor>.Instance;
            _transactionChannel = Channel.CreateUnbounded<Transaction>(new UnboundedChannelOptions { SingleReader = true });
            _pendingTransactions = new ConcurrentDictionary<string, Transaction>();
            _transactionReceipts = new ConcurrentDictionary<string, TransactionReceipt>();
            _cts = new CancellationTokenSource();
            _metrics = new ProcessorMetrics();
            _processingStopwatch = Stopwatch.StartNew();
            _processingTask = Task.Run(ProcessTransactionsAsync);
        }

        public ProcessorMetrics GetMetrics()
        {
            lock (_metricsLock)
            {
                return new ProcessorMetrics
                {
                    TotalEnqueued = _metrics.TotalEnqueued,
                    TotalProcessed = _metrics.TotalProcessed,
                    ConfirmedCount = _metrics.ConfirmedCount,
                    FailedCount = _metrics.FailedCount,
                    TotalGasUsed = _metrics.TotalGasUsed,
                    TotalFeesCollected = _metrics.TotalFeesCollected,
                    AverageProcessingMs = _metrics.AverageProcessingMs,
                    CurrentQueueSize = _metrics.CurrentQueueSize,
                    LastProcessedTime = _metrics.LastProcessedTime,
                    ProcessingTime = _metrics.ProcessingTime,
                    TransactionsPerSecond = _metrics.TransactionsPerSecond
                };
            }
        }

        public async Task EnqueueTransactionAsync(Transaction transaction, CancellationToken cancellationToken = default)
        {
            if (transaction == null) throw new ArgumentNullException(nameof(transaction));
            if (!transaction.IsValid()) throw new ArgumentException("Invalid transaction", nameof(transaction));

            if (!_pendingTransactions.TryAdd(transaction.Id, transaction))
            {
                throw new InvalidOperationException("Transaction already exists");
            }

            await _transactionChannel.Writer.WriteAsync(transaction, cancellationToken);

            lock (_metricsLock)
            {
                _metrics.TotalEnqueued++;
                _metrics.CurrentQueueSize = _transactionChannel.Reader.Count;
            }

            _logger.LogInformation("Transaction enqueued: {TransactionId}", transaction.Id);
        }

        public Transaction? GetTransaction(string transactionId)
        {
            if (string.IsNullOrWhiteSpace(transactionId)) throw new ArgumentException("Invalid transaction ID", nameof(transactionId));

            if (_pendingTransactions.TryGetValue(transactionId, out var transaction))
            {
                return transaction;
            }

            return null;
        }

        public TransactionReceipt? GetTransactionReceipt(string transactionId)
        {
            if (string.IsNullOrWhiteSpace(transactionId)) throw new ArgumentException("Invalid transaction ID", nameof(transactionId));

            if (_transactionReceipts.TryGetValue(transactionId, out var receipt))
            {
                return receipt;
            }

            return null;
        }

        private async Task ProcessTransactionsAsync()
        {
            var reader = _transactionChannel.Reader;
            var cancellationToken = _cts.Token;

            while (await reader.WaitToReadAsync(cancellationToken))
            {
                if (reader.TryRead(out var transaction))
                {
                    try
                    {
                        var stopwatch = Stopwatch.StartNew();
                        var receipt = await ProcessTransactionAsync(transaction, cancellationToken);
                        stopwatch.Stop();

                        _transactionReceipts.TryAdd(transaction.Id, receipt);

                        lock (_metricsLock)
                        {
                            _metrics.TotalProcessed++;
                            _metrics.TotalGasUsed += receipt.GasUsed;
                            _metrics.TotalFeesCollected += receipt.FeePaid;
                            _metrics.AverageProcessingMs = (_metrics.AverageProcessingMs * (_metrics.TotalProcessed - 1) + stopwatch.ElapsedMilliseconds) / _metrics.TotalProcessed;
                            _metrics.CurrentQueueSize = _transactionChannel.Reader.Count;
                            _metrics.LastProcessedTime = DateTime.UtcNow;
                            _metrics.ProcessingTime = _processingStopwatch.Elapsed;
                            _metrics.TransactionsPerSecond = (long)(_metrics.TotalProcessed / _metrics.ProcessingTime.TotalSeconds);
                        }

                        _logger.LogInformation("Transaction processed: {TransactionId} in {ElapsedMs}ms", transaction.Id, stopwatch.ElapsedMilliseconds);
                    }
                    catch (Exception ex)
                    {
                        _logger.LogError(ex, "Error processing transaction: {TransactionId}", transaction.Id);
                        lock (_metricsLock)
                        {
                            _metrics.FailedCount++;
                        }
                    }
                    finally
                    {
                        _pendingTransactions.TryRemove(transaction.Id, out _);
                    }
                }
            }
        }

        private async Task<TransactionReceipt> ProcessTransactionAsync(Transaction transaction, CancellationToken cancellationToken)
        {
            // Simulate transaction processing
            await Task.Delay(100, cancellationToken);

            var receipt = new TransactionReceipt
            {
                ReceiptId = Guid.NewGuid().ToString("N"),
                TransactionId = transaction.Id,
                TransactionHash = transaction.ComputeHash(),
                BlockIndex = 123456,
                GasUsed = 21000,
                FeePaid = transaction.Fee,
                Status = TransactionStatus.Confirmed,
                Timestamp = DateTime.UtcNow,
                Logs = new List<string> { "Transaction processed successfully" }
            };

            transaction.Status = TransactionStatus.Confirmed;
            transaction.GasUsed = receipt.GasUsed;
            transaction.FeePaid = receipt.FeePaid;
            transaction.BlockIndex = receipt.BlockIndex;
            transaction.ReceiptId = receipt.ReceiptId;

            lock (_metricsLock)
            {
                _metrics.ConfirmedCount++;
            }

            return receipt;
        }

        public void Dispose()
        {
            _cts.Cancel();
            _processingTask.Wait();
            _transactionChannel.Writer.Complete();
            _cts.Dispose();
        }
    }
}