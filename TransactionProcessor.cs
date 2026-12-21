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
        public long MaxQueueSize { get; set; }
        public DateTime LastProcessedTime { get; set; } = DateTime.UtcNow;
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
        private readonly ProcessorMetrics _metrics;
        private readonly Stopwatch _processingStopwatch;
        private readonly object _metricsLock;
        private bool _disposed;

        public TransactionProcessor(ILogger<TransactionProcessor> logger = null)
        {
            _logger = logger ?? NullLogger<TransactionProcessor>.Instance;
            _transactionChannel = Channel.CreateUnbounded<Transaction>();
            _pendingTransactions = new ConcurrentDictionary<string, Transaction>();
            _transactionReceipts = new ConcurrentDictionary<string, TransactionReceipt>();
            _cts = new CancellationTokenSource();
            _metrics = new ProcessorMetrics();
            _processingStopwatch = new Stopwatch();
            _metricsLock = new object();

            Task.Run(() => ProcessTransactionsAsync(_cts.Token));
        }

        public async Task EnqueueTransactionAsync(Transaction transaction, CancellationToken cancellationToken = default)
        {
            if (transaction == null) throw new ArgumentNullException(nameof(transaction));
            if (!transaction.IsValid()) throw new ArgumentException("Invalid transaction", nameof(transaction));

            if (_pendingTransactions.TryAdd(transaction.Id, transaction))
            {
                await _transactionChannel.Writer.WriteAsync(transaction, cancellationToken);
                lock (_metricsLock)
                {
                    _metrics.TotalEnqueued++;
                    _metrics.CurrentQueueSize = _transactionChannel.Reader.Count;
                    if (_metrics.CurrentQueueSize > _metrics.MaxQueueSize)
                    {
                        _metrics.MaxQueueSize = _metrics.CurrentQueueSize;
                    }
                }
                _logger.LogInformation("Transaction enqueued: {TransactionId}", transaction.Id);
            }
            else
            {
                _logger.LogWarning("Duplicate transaction rejected: {TransactionId}", transaction.Id);
            }
        }

        private async Task ProcessTransactionsAsync(CancellationToken cancellationToken)
        {
            _logger.LogInformation("Transaction processor started");

            while (!cancellationToken.IsCancellationRequested)
            {
                try
                {
                    var transaction = await _transactionChannel.Reader.ReadAsync(cancellationToken);
                    _processingStopwatch.Restart();

                    try
                    {
                        _logger.LogInformation("Processing transaction: {TransactionId}", transaction.Id);
                        transaction.UpdateStatus(TransactionStatus.Processing);

                        // Simulate transaction processing
                        await Task.Delay(100, cancellationToken);

                        // Simulate success or failure
                        var random = new Random();
                        var success = random.Next(0, 10) < 9; // 90% success rate

                        if (success)
                        {
                            transaction.UpdateStatus(TransactionStatus.Confirmed);
                            transaction.GasUsed = random.Next(1000, 5000);
                            transaction.FeePaid = transaction.Fee;
                            transaction.BlockIndex = random.Next(1000, 10000);
                            transaction.ReceiptId = Guid.NewGuid().ToString("N");

                            var receipt = new TransactionReceipt
                            {
                                ReceiptId = transaction.ReceiptId,
                                TransactionId = transaction.Id,
                                TransactionHash = transaction.ComputeHash(),
                                BlockIndex = transaction.BlockIndex,
                                GasUsed = transaction.GasUsed,
                                FeePaid = transaction.FeePaid,
                                Status = transaction.Status,
                                Timestamp = DateTime.UtcNow
                            };

                            _transactionReceipts.TryAdd(receipt.ReceiptId, receipt);
                            _logger.LogInformation("Transaction confirmed: {TransactionId}", transaction.Id);
                        }
                        else
                        {
                            transaction.UpdateStatus(TransactionStatus.Failed, "Simulated processing failure");
                            _logger.LogError("Transaction failed: {TransactionId}", transaction.Id);
                        }
                    }
                    catch (Exception ex)
                    {
                        transaction.UpdateStatus(TransactionStatus.Failed, ex.Message);
                        _logger.LogError(ex, "Error processing transaction: {TransactionId}", transaction.Id);
                    }
                    finally
                    {
                        _processingStopwatch.Stop();
                        _pendingTransactions.TryRemove(transaction.Id, out _);

                        lock (_metricsLock)
                        {
                            _metrics.TotalProcessed++;
                            _metrics.CurrentQueueSize = _transactionChannel.Reader.Count;
                            _metrics.LastProcessedTime = DateTime.UtcNow;

                            if (transaction.Status == TransactionStatus.Confirmed)
                            {
                                _metrics.ConfirmedCount++;
                                _metrics.TotalGasUsed += transaction.GasUsed;
                                _metrics.TotalFeesCollected += transaction.FeePaid;
                            }
                            else if (transaction.Status == TransactionStatus.Failed)
                            {
                                _metrics.FailedCount++;
                            }

                            if (_metrics.TotalProcessed > 0)
                            {
                                _metrics.AverageProcessingMs = (_metrics.AverageProcessingMs * (_metrics.TotalProcessed - 1) + _processingStopwatch.ElapsedMilliseconds) / _metrics.TotalProcessed;
                            }
                        }
                    }
                }
                catch (OperationCanceledException)
                {
                    _logger.LogInformation("Transaction processing cancelled");
                    break;
                }
                catch (Exception ex)
                {
                    _logger.LogError(ex, "Error in transaction processing loop");
                }
            }

            _logger.LogInformation("Transaction processor stopped");
        }

        public TransactionReceipt GetTransactionReceipt(string receiptId)
        {
            if (string.IsNullOrWhiteSpace(receiptId))
            {
                throw new ArgumentException("Receipt ID cannot be null or empty", nameof(receiptId));
            }

            if (_transactionReceipts.TryGetValue(receiptId, out var receipt))
            {
                return receipt;
            }

            throw new KeyNotFoundException("Transaction receipt not found");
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
                    MaxQueueSize = _metrics.MaxQueueSize,
                    LastProcessedTime = _metrics.LastProcessedTime
                };
            }
        }

        public void Dispose()
        {
            Dispose(true);
            GC.SuppressFinalize(this);
        }

        private void Dispose(bool disposing)
        {
            if (!_disposed)
            {
                if (disposing)
                {
                    _cts.Cancel();
                    _cts.Dispose();
                    _transactionChannel.Writer.Complete();
                }
                _disposed = true;
            }
        }
    }
}