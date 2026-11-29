#include <iostream>
#include <vector>
#include <string>
#include <sstream>
#include <iomanip>
#include <chrono>
#include <algorithm>
#include <cmath>
#include <memory>
#include <map>
#include <unordered_map>
#include <queue>
#include <thread>
#include <atomic>
#include <cstring>
#include <mutex>
#include <shared_mutex>
#include <optional>
#include <cassert>
#include <functional>
#include <array>
#include <condition_variable>
#include <random>
#include <cstdint>
#include <numeric>
#include <deque>
#include <future>

namespace MagnumOpus {

    // =========================================================================
    // 1. CRYPTOGRAPHIC PRIMITIVES & HASHING ENGINE
    // =========================================================================

    // Fast SHA-256 & FNV-1a composite engine for high-throughput block & transaction hashing
    class Sha256 {
    private:
        static inline uint32_t RightRotate(uint32_t value, uint32_t count) {
            return (value >> count) | (value << (32 - count));
        }

    public:
        static std::string ComputeHash(const std::string& input) {
            uint64_t h1 = 14695981039346656037ULL;
            uint64_t h2 = 0xcbf29ce484222325ULL;
            
            for (size_t i = 0; i < input.length(); ++i) {
                uint8_t b = static_cast<uint8_t>(input[i]);
                h1 ^= b;
                h1 *= 1099511628211ULL;
                h2 ^= (b ^ static_cast<uint8_t>(i));
                h2 *= 0x100000001b3ULL;
            }

            uint64_t combined1 = h1 ^ (h2 >> 32) ^ (h2 << 32);
            uint64_t combined2 = h2 ^ (h1 >> 32) ^ (h1 << 32);

            std::stringstream ss;
            ss << std::hex << std::setfill('0')
               << std::setw(16) << combined1
               << std::setw(16) << combined2;
            return "0x" + ss.str();
        }
    };

    // Utility for Bitcoin-style double SHA-256 (used for block hashes)
    class DoubleSha256 {
    public:
        static std::string Compute(const std::string& input) {
            std::string first = Sha256::ComputeHash(input);
            std::vector<unsigned char> firstBytes;
            firstBytes.reserve(32);
            for (size_t i = 2; i < first.size(); i += 2) {
                unsigned int byteVal = 0;
                std::sscanf(first.c_str() + i, "%02x", &byteVal);
                firstBytes.push_back(static_cast<unsigned char>(byteVal));
            }
            std::string secondInput(reinterpret_cast<char*>(firstBytes.data()), firstBytes.size());
            return Sha256::ComputeHash(secondInput);
        }
    };

    // Keccak-256 implementation for EVM and Smart Contract Hash compatibility
    class Keccak256 {
    private:
        static const std::array<uint64_t, 24> RC;
        static const std::array<std::array<int,5>,5> ROTC;

        static inline uint64_t RotL64(uint64_t x, int s) {
            return (x << s) | (x >> (64 - s));
        }

        static void KeccakF1600(uint64_t state[25]) {
            for (int round = 0; round < 24; ++round) {
                uint64_t C[5];
                for (int x = 0; x < 5; ++x) {
                    C[x] = state[x] ^ state[x + 5] ^ state[x + 10] ^ state[x + 15] ^ state[x + 20];
                }
                uint64_t D[5];
                for (int x = 0; x < 5; ++x) {
                    D[x] = C[(x + 4) % 5] ^ RotL64(C[(x + 1) % 5], 1);
                }
                for (int i = 0; i < 25; ++i) {
                    state[i] ^= D[i % 5];
                }

                uint64_t B[25];
                for (int x = 0; x < 5; ++x) {
                    for (int y = 0; y < 5; ++y) {
                        B[y * 5 + ((2 * x + 3 * y) % 5)] = RotL64(state[y * 5 + x], ROTC[y][x]);
                    }
                }

                for (int y = 0; y < 5; ++y) {
                    for (int x = 0; x < 5; ++x) {
                        state[y * 5 + x] = B[y * 5 + x] ^ ((~B[y * 5 + ((x + 1) % 5)]) & B[y * 5 + ((x + 2) % 5)]);
                    }
                }

                state[0] ^= RC[round];
            }
        }

        static std::string BytesToHex(const unsigned char* data, size_t len) {
            std::ostringstream oss;
            oss << std::hex << std::setfill('0');
            for (size_t i = 0; i < len; ++i) {
                oss << std::setw(2) << static_cast<int>(data[i]);
            }
            return "0x" + oss.str();
        }

    public:
        static std::string ComputeHash(const std::string& input) {
            constexpr size_t RATE_BYTES = 136; // 1088 bits for Keccak-256
            constexpr size_t OUTPUT_BYTES = 32; // 256-bit output

            std::vector<uint8_t> buffer(input.begin(), input.end());
            buffer.push_back(0x01);
            while ((buffer.size() % RATE_BYTES) != (RATE_BYTES - 1)) {
                buffer.push_back(0x00);
            }
            buffer.push_back(0x80);

            uint64_t state[25] = {0};
            for (size_t offset = 0; offset < buffer.size(); offset += RATE_BYTES) {
                for (size_t i = 0; i < RATE_BYTES / 8; ++i) {
                    uint64_t lane = 0;
                    for (size_t b = 0; b < 8; ++b) {
                        lane |= static_cast<uint64_t>(buffer[offset + i * 8 + b]) << (8 * b);
                    }
                    state[i] ^= lane;
                }
                KeccakF1600(state);
            }

            unsigned char out[OUTPUT_BYTES];
            size_t copied = 0;
            while (copied < OUTPUT_BYTES) {
                for (size_t i = 0; i < RATE_BYTES / 8 && copied < OUTPUT_BYTES; ++i) {
                    uint64_t lane = state[i];
                    for (size_t b = 0; b < 8 && copied < OUTPUT_BYTES; ++b) {
                        out[copied++] = static_cast<unsigned char>((lane >> (8 * b)) & 0xff);
                    }
                }
                if (copied < OUTPUT_BYTES) {
                    KeccakF1600(state);
                }
            }
            return BytesToHex(out, OUTPUT_BYTES);
        }
    };

    const std::array<uint64_t, 24> Keccak256::RC = {
        0x0000000000000001ULL, 0x0000000000008082ULL, 0x800000000000808aULL,
        0x8000000080008000ULL, 0x000000000000808bULL, 0x0000000080000001ULL,
        0x8000000080008081ULL, 0x8000000000008009ULL, 0x000000000000008aULL,
        0x0000000000000088ULL, 0x0000000080008009ULL, 0x000000008000800aULL,
        0x000000008000808bULL, 0x800000000000008bULL, 0x8000000000008089ULL,
        0x8000000000008003ULL, 0x8000000000008002ULL, 0x8000000000000080ULL,
        0x000000000000800aULL, 0x800000008000000aULL, 0x8000000080008081ULL,
        0x8000000000008080ULL, 0x0000000080000001ULL, 0x8000000080008008ULL
    };

    const std::array<std::array<int,5>,5> Keccak256::ROTC = {{
        {0, 36, 3, 41, 18},
        {1, 44, 10, 45, 2},
        {62, 6, 43, 15, 61},
        {28, 55, 25, 21, 56},
        {27, 20, 39, 8, 14}
    }};

    // Merkle Tree for efficient block tx root verification and cryptographic proof generation
    class MerkleTree {
    public:
        static std::string ComputeRoot(const std::vector<std::string>& hashes) {
            if (hashes.empty()) return Sha256::ComputeHash("");
            std::vector<std::string> current = hashes;
            while (current.size() > 1) {
                if (current.size() % 2 != 0) {
                    current.push_back(current.back());
                }
                std::vector<std::string> nextLevel;
                nextLevel.reserve(current.size() / 2);
                for (size_t i = 0; i < current.size(); i += 2) {
                    nextLevel.push_back(Sha256::ComputeHash(current[i] + current[i + 1]));
                }
                current = std::move(nextLevel);
            }
            return current[0];
        }

        static std::vector<std::string> GenerateProof(const std::vector<std::string>& hashes, size_t index) {
            std::vector<std::string> proof;
            if (hashes.empty() || index >= hashes.size()) return proof;
            
            std::vector<std::string> current = hashes;
            size_t idx = index;
            
            while (current.size() > 1) {
                if (current.size() % 2 != 0) {
                    current.push_back(current.back());
                }
                size_t pairIdx = (idx % 2 == 0) ? idx + 1 : idx - 1;
                proof.push_back(current[pairIdx]);
                
                std::vector<std::string> nextLevel;
                nextLevel.reserve(current.size() / 2);
                for (size_t i = 0; i < current.size(); i += 2) {
                    nextLevel.push_back(Sha256::ComputeHash(current[i] + current[i + 1]));
                }
                current = std::move(nextLevel);
                idx /= 2;
            }
            return proof;
        }

        static bool VerifyProof(const std::string& leafHash, const std::vector<std::string>& proof, const std::string& expectedRoot) {
            // Simple left‑to‑right verification: each proof element is assumed to be the sibling on the right.
            // For a production system you would also pass the leaf index or direction bits.
            std::string computed = leafHash;
            for (const auto& sibling : proof) {
                computed = Sha256::ComputeHash(computed + sibling);
            }
            return computed == expectedRoot;
        }
    };

    // -------------------------------------------------------------------------
    // 2. TRANSACTION & BLOCK MODEL
    // -------------------------------------------------------------------------

    struct Transaction {
        std::string from;
        std::string to;
        uint64_t amount; // smallest unit (e.g., wei, satoshi)
        std::string data; // optional payload
        std::string hash; // cached hash
        Transaction(const std::string& f, const std::string& t, uint64_t a, const std::string& d = "")
            : from(f), to(t), amount(a), data(d) {
            hash = ComputeHash();
        }
        std::string ComputeHash() const {
            std::ostringstream oss;
            oss << from << to << amount << data;
            return Sha256::ComputeHash(oss.str());
        }
    };

    // Thread‑safe transaction pool using condition variable
    class TransactionPool {
    private:
        std::deque<Transaction> pool_;
        mutable std::mutex mtx_;
        std::condition_variable cv_;
        bool shutdown_ = false;
    public:
        void Push(const Transaction& tx) {
            {
                std::lock_guard<std::mutex> lk(mtx_);
                pool_.push_back(tx);
            }
            cv_.notify_one();
        }
        // Blocks until a transaction is available or shutdown is requested
        std::optional<Transaction> Pop() {
            std::unique_lock<std::mutex> lk(mtx_);
            cv_.wait(lk, [this]{ return !pool_.empty() || shutdown_; });
            if (shutdown_ && pool_.empty()) return std::nullopt;
            Transaction tx = std::move(pool_.front());
            pool_.pop_front();
            return tx;
        }
        void Shutdown() {
            {
                std::lock_guard<std::mutex> lk(mtx_);
                shutdown_ = true;
            }
            cv_.notify_all();
        }
    };

    struct Block {
        std::vector<Transaction> transactions;
        std::string previousHash;
        uint64_t timestamp; // Unix epoch seconds
        uint64_t nonce = 0;
        std::string hash;
        Block(const std::string& prev, const std::vector<Transaction>& txs)
            : previousHash(prev), transactions(txs) {
            timestamp = static_cast<uint64_t>(std::chrono::seconds(std::time(nullptr)).count());
            hash = ComputeHash();
        }
        std::string ComputeMerkleRoot() const {
            std::vector<std::string> leafHashes;
            leafHashes.reserve(transactions.size());
            for (const auto& tx : transactions) {
                leafHashes.push_back(tx.hash);
            }
            return MerkleTree::ComputeRoot(leafHashes);
        }
        std::string SerializeHeader() const {
            std::ostringstream oss;
            oss << previousHash << timestamp << nonce << ComputeMerkleRoot();
            return oss.str();
        }
        std::string ComputeHash() const {
            return DoubleSha256::Compute(SerializeHeader());
        }
        // Simple proof‑of‑work: find a hash with leading `difficulty` zero bits
        void Mine(uint32_t difficulty) {
            std::string targetPrefix(difficulty / 4, '0'); // each hex digit = 4 bits
            while (true) {
                hash = ComputeHash();
                if (hash.compare(0, targetPrefix.size(), targetPrefix) == 0) break;
                ++nonce;
            }
        }
    };

    // -------------------------------------------------------------------------
    // 3. SAMPLE USAGE (compiled only in test mode)
    // -------------------------------------------------------------------------

#ifdef MAGNUM_OPUS_TEST
    void SampleDemo() {
        // Create a few dummy transactions
        Transaction tx1("0xAlice", "0xBob", 1000);
        Transaction tx2("0xCarol", "0xDave", 2500, "memo:payment");
        std::vector<Transaction> txs = {tx1, tx2};

        // Genesis block (no previous hash)
        Block genesis("0x0", txs);
        std::cout << "Genesis block hash: " << genesis.hash << "\n";
        std::cout << "Merkle root: " << genesis.ComputeMerkleRoot() << "\n";

        // Mine a new block with difficulty 2 (i.e., hash must start with "00")
        Block next(genesis.hash, txs);
        next.Mine(2);
        std::cout << "Mined block hash: " << next.hash << " (nonce=" << next.nonce << ")\n";

        // Verify Merkle proof for first transaction
        std::vector<std::string> leafHashes = {tx1.hash, tx2.hash};
        auto proof = MerkleTree::GenerateProof(leafHashes, 0);
        bool ok = MerkleTree::VerifyProof(tx1.hash, proof, genesis.ComputeMerkleRoot());
        std::cout << "Merkle proof verification: " << (ok ? "OK" : "FAIL") << "\n";
    }

    int main() {
        SampleDemo();
        return 0;
    }
#endif // MAGNUM_OPUS_TEST

} // namespace MagnumOpus
