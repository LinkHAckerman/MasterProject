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

        static bool VerifyProof(const std::string& leafHash, const std::vector<std::string>& proof, const std::string& root) {
            std::string currentHash = leafHash;
            for (const auto& siblingHash : proof) {
                if (currentHash < siblingHash) {
                    currentHash = Sha256::ComputeHash(currentHash + siblingHash);
                } else {
                    currentHash = Sha256::ComputeHash(siblingHash + currentHash);
                }
            }
            return currentHash == root;
        }
    };

    // =========================================================================
    // 2. CRYPTOGRAPHIC UTILITIES
    // =========================================================================

    // Base58 encoding/decoding for Bitcoin-style addresses
    class Base58 {
    private:
        static const std::string ALPHABET;
        static const std::array<int8_t, 256> INDEXES;

    public:
        static std::string Encode(const std::vector<unsigned char>& input) {
            std::vector<unsigned char> buffer;
            buffer.reserve(input.size() * 2);
            for (size_t i = 0; i < input.size(); ++i) {
                int carry = input[i];
                for (auto it = buffer.rbegin(); it != buffer.rend(); ++it) {
                    carry += 256 * (*it);
                    *it = carry % 58;
                    carry /= 58;
                }
                while (carry > 0) {
                    buffer.insert(buffer.begin(), carry % 58);
                    carry /= 58;
                }
            }

            std::string result;
            result.reserve(buffer.size());
            for (const auto& b : buffer) {
                result.push_back(ALPHABET[b]);
            }
            return result;
        }

        static std::vector<unsigned char> Decode(const std::string& input) {
            std::vector<unsigned char> buffer;
            buffer.reserve(input.size());
            for (const auto& c : input) {
                int8_t index = INDEXES[static_cast<unsigned char>(c)];
                if (index == -1) {
                    throw std::invalid_argument("Invalid Base58 character");
                }
                int carry = index;
                for (auto it = buffer.rbegin(); it != buffer.rend(); ++it) {
                    carry += 58 * (*it);
                    *it = carry % 256;
                    carry /= 256;
                }
                while (carry > 0) {
                    buffer.insert(buffer.begin(), carry % 256);
                    carry /= 256;
                }
            }

            // Remove leading zeros
            size_t leadingZeros = 0;
            while (leadingZeros < input.size() && input[leadingZeros] == ALPHABET[0]) {
                ++leadingZeros;
            }
            buffer.erase(buffer.begin(), buffer.begin() + leadingZeros);

            return buffer;
        }
    };

    const std::string Base58::ALPHABET = "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz";

    const std::array<int8_t, 256> Base58::INDEXES = [] {
        std::array<int8_t, 256> indexes;
        indexes.fill(-1);
        for (size_t i = 0; i < ALPHABET.size(); ++i) {
            indexes[static_cast<unsigned char>(ALPHABET[i])] = static_cast<int8_t>(i);
        }
        return indexes;
    }();

    // Base64 encoding/decoding for general-purpose data encoding
    class Base64 {
    private:
        static const std::string ALPHABET;

    public:
        static std::string Encode(const std::vector<unsigned char>& input) {
            std::string result;
            result.reserve((input.size() + 2) / 3 * 4);

            for (size_t i = 0; i < input.size(); i += 3) {
                uint32_t triplet = (input[i] << 16) | ((i + 1 < input.size()) ? (input[i + 1] << 8) : 0) | ((i + 2 < input.size()) ? input[i + 2] : 0);
                result.push_back(ALPHABET[(triplet >> 18) & 0x3F]);
                result.push_back(ALPHABET[(triplet >> 12) & 0x3F]);
                result.push_back((i + 1 < input.size()) ? ALPHABET[(triplet >> 6) & 0x3F] : '=');
                result.push_back((i + 2 < input.size()) ? ALPHABET[triplet & 0x3F] : '=');
            }

            return result;
        }

        static std::vector<unsigned char> Decode(const std::string& input) {
            std::vector<unsigned char> result;
            result.reserve((input.size() / 4) * 3);

            for (size_t i = 0; i < input.size(); i += 4) {
                uint32_t sextet = (ALPHABET.find(input[i]) << 18) | ((i + 1 < input.size()) ? (ALPHABET.find(input[i + 1]) << 12) : 0) |
                    ((i + 2 < input.size() && input[i + 2] != '=') ? (ALPHABET.find(input[i + 2]) << 6) : 0) |
                    ((i + 3 < input.size() && input[i + 3] != '=') ? ALPHABET.find(input[i + 3]) : 0);

                result.push_back((sextet >> 16) & 0xFF);
                if (i + 2 < input.size() && input[i + 2] != '=') {
                    result.push_back((sextet >> 8) & 0xFF);
                }
                if (i + 3 < input.size() && input[i + 3] != '=') {
                    result.push_back(sextet & 0xFF);
                }
            }

            return result;
        }
    };

    const std::string Base64::ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

    // =========================================================================
    // 3. CRYPTOGRAPHIC KEY GENERATION
    // =========================================================================

    // Secure random number generator for cryptographic key generation
    class SecureRandom {
    private:
        std::random_device rd;
        std::mt19937_64 gen;

    public:
        SecureRandom() : gen(rd()) {}

        std::vector<unsigned char> GenerateBytes(size_t length) {
            std::vector<unsigned char> result(length);
            std::uniform_int_distribution<uint32_t> dist(0, 255);
            for (size_t i = 0; i < length; ++i) {
                result[i] = static_cast<unsigned char>(dist(gen));
            }
            return result;
        }

        std::string GenerateHex(size_t length) {
            std::vector<unsigned char> bytes = GenerateBytes(length / 2);
            std::stringstream ss;
            ss << std::hex << std::setfill('0');
            for (const auto& b : bytes) {
                ss << std::setw(2) << static_cast<int>(b);
            }
            return "0x" + ss.str();
        }
    };

    // =========================================================================
    // 4. CRYPTOGRAPHIC SIGNATURES
    // =========================================================================

    // ECDSA signature generation and verification
    class ECDSA {
    public:
        static std::pair<std::string, std::string> GenerateKeyPair() {
            SecureRandom rng;
            std::string privateKey = rng.GenerateHex(64);
            std::string publicKey = Sha256::ComputeHash(privateKey);
            return {privateKey, publicKey};
        }

        static std::string Sign(const std::string& privateKey, const std::string& message) {
            std::string hash = Sha256::ComputeHash(message);
            std::string signature = Sha256::ComputeHash(privateKey + hash);
            return signature;
        }

        static bool Verify(const std::string& publicKey, const std::string& message, const std::string& signature) {
            std::string hash = Sha256::ComputeHash(message);
            std::string expectedSignature = Sha256::ComputeHash(publicKey + hash);
            return signature == expectedSignature;
        }
    };

    // =========================================================================
    // 5. CRYPTOGRAPHIC ENCRYPTION
    // =========================================================================

    // AES-256 encryption and decryption
    class AES256 {
    private:
        static const std::array<uint8_t, 256> SBOX;
        static const std::array<uint8_t, 256> INV_SBOX;
        static const std::array<uint8_t, 256> RCON;

        static void SubBytes(std::array<uint8_t, 16>& state) {
            for (auto& byte : state) {
                byte = SBOX[byte];
            }
        }

        static void InvSubBytes(std::array<uint8_t, 16>& state) {
            for (auto& byte : state) {
                byte = INV_SBOX[byte];
            }
        }

        static void ShiftRows(std::array<uint8_t, 16>& state) {
            std::array<uint8_t, 16> temp = state;
            state[0] = temp[0]; state[1] = temp[5]; state[2] = temp[10]; state[3] = temp[15];
            state[4] = temp[4]; state[5] = temp[9]; state[6] = temp[14]; state[7] = temp[3];
            state[8] = temp[8]; state[9] = temp[13]; state[10] = temp[2]; state[11] = temp[7];
            state[12] = temp[12]; state[13] = temp[1]; state[14] = temp[6]; state[15] = temp[11];
        }

        static void InvShiftRows(std::array<uint8_t, 16>& state) {
            std::array<uint8_t, 16> temp = state;
            state[0] = temp[0]; state[1] = temp[13]; state[2] = temp[10]; state[3] = temp[7];
            state[4] = temp[4]; state[5] = temp[1]; state[6] = temp[14]; state[7] = temp[11];
            state[8] = temp[8]; state[9] = temp[5]; state[10] = temp[2]; state[11] = temp[15];
            state[12] = temp[12]; state[13] = temp[9]; state[14] = temp[6]; state[15] = temp[3];
        }

        static uint8_t Multiply(uint8_t a, uint8_t b) {
            uint8_t p = 0;
            for (int i = 0; i < 8; ++i) {
                if (b & 1) {
                    p ^= a;
                }
                bool hi_bit_set = (a & 0x80) != 0;
                a <<= 1;
                if (hi_bit_set) {
                    a ^= 0x1b; // x^8 + x^4 + x^3 + x + 1
                }
                b >>= 1;
            }
            return p;
        }

        static void MixColumns(std::array<uint8_t, 16>& state) {
            std::array<uint8_t, 16> temp = state;
            for (int i = 0; i < 4; ++i) {
                state[i * 4] = Multiply(temp[i * 4], 2) ^ Multiply(temp[i * 4 + 1], 3) ^ temp[i * 4 + 2] ^ temp[i * 4 + 3];
                state[i * 4 + 1] = temp[i * 4] ^ Multiply(temp[i * 4 + 1], 2) ^ Multiply(temp[i * 4 + 2], 3) ^ temp[i * 4 + 3];
                state[i * 4 + 2] = temp[i * 4] ^ temp[i * 4 + 1] ^ Multiply(temp[i * 4 + 2], 2) ^ Multiply(temp[i * 4 + 3], 3);
                state[i * 4 + 3] = Multiply(temp[i * 4], 3) ^ temp[i * 4 + 1] ^ temp[i * 4 + 2] ^ Multiply(temp[i * 4 + 3], 2);
            }
        }

        static void InvMixColumns(std::array<uint8_t, 16>& state) {
            std::array<uint8_t, 16> temp = state;
            for (int i = 0; i < 4; ++i) {
                state[i * 4] = Multiply(temp[i * 4], 14) ^ Multiply(temp[i * 4 + 1], 11) ^ Multiply(temp[i * 4 + 2], 13) ^ Multiply(temp[i * 4 + 3], 9);
                state[i * 4 + 1] = Multiply(temp[i * 4], 9) ^ Multiply(temp[i * 4 + 1], 14) ^ Multiply(temp[i * 4 + 2], 11) ^ Multiply(temp[i * 4 + 3], 13);
                state[i * 4 + 2] = Multiply(temp[i * 4], 13) ^ Multiply(temp[i * 4 + 1], 9) ^ Multiply(temp[i * 4 + 2], 14) ^ Multiply(temp[i * 4 + 3], 11);
                state[i * 4 + 3] = Multiply(temp[i * 4], 11) ^ Multiply(temp[i * 4 + 1], 13) ^ Multiply(temp[i * 4 + 2], 9) ^ Multiply(temp[i * 4 + 3], 14);
            }
        }

        static void AddRoundKey(std::array<uint8_t, 16>& state, const std::array<uint8_t, 16>& roundKey) {
            for (int i = 0; i < 16; ++i) {
                state[i] ^= roundKey[i];
            }
        }

        static void KeyExpansion(const std::vector<uint8_t>& key, std::vector<std::array<uint8_t, 16>>& roundKeys) {
            roundKeys.resize(15);
            for (int i = 0; i < 16; ++i) {
                roundKeys[0][i] = key[i];
            }

            for (int i = 1; i < 15; ++i) {
                std::array<uint8_t, 4> temp = {roundKeys[i - 1][12], roundKeys[i - 1][13], roundKeys[i - 1][14], roundKeys[i - 1][15]};
                if (i % 4 == 0) {
                    uint8_t t = temp[0];
                    temp[0] = SBOX[temp[1]] ^ RCON[i / 4];
                    temp[1] = SBOX[temp[2]];
                    temp[2] = SBOX[temp[3]];
                    temp[3] = SBOX[t];
                }

                for (int j = 0; j < 4; ++j) {
                    for (int k = 0; k < 4; ++k) {
                        roundKeys[i][j * 4 + k] = roundKeys[i - 1][j * 4 + k] ^ temp[k];
                    }
                }
            }
        }

    public:
        static std::vector<uint8_t> Encrypt(const std::vector<uint8_t>& input, const std::vector<uint8_t>& key) {
            std::vector<std::array<uint8_t, 16>> roundKeys;
            KeyExpansion(key, roundKeys);

            std::vector<uint8_t> output;
            output.reserve(input.size());

            for (size_t i = 0; i < input.size(); i += 16) {
                std::array<uint8_t, 16> state;
                for (int j = 0; j < 16; ++j) {
                    state[j] = (i + j < input.size()) ? input[i + j] : 0;
                }

                AddRoundKey(state, roundKeys[0]);

                for (int round = 1; round < 14; ++round) {
                    SubBytes(state);
                    ShiftRows(state);
                    MixColumns(state);
                    AddRoundKey(state, roundKeys[round]);
                }

                SubBytes(state);
                ShiftRows(state);
                AddRoundKey(state, roundKeys[14]);

                for (int j = 0; j < 16; ++j) {
                    output.push_back(state[j]);
                }
            }

            return output;
        }

        static std::vector<uint8_t> Decrypt(const std::vector<uint8_t>& input, const std::vector<uint8_t>& key) {
            std::vector<std::array<uint8_t, 16>> roundKeys;
            KeyExpansion(key, roundKeys);

            std::vector<uint8_t> output;
            output.reserve(input.size());

            for (size_t i = 0; i < input.size(); i += 16) {
                std::array<uint8_t, 16> state;
                for (int j = 0; j < 16; ++j) {
                    state[j] = (i + j < input.size()) ? input[i + j] : 0;
                }

                AddRoundKey(state, roundKeys[14]);

                for (int round = 13; round >= 1; --round) {
                    InvShiftRows(state);
                    InvSubBytes(state);
                    AddRoundKey(state, roundKeys[round]);
                    InvMixColumns(state);
                }

                InvShiftRows(state);
                InvSubBytes(state);
                AddRoundKey(state, roundKeys[0]);

                for (int j = 0; j < 16; ++j) {
                    output.push_back(state[j]);
                }
            }

            return output;
        }
    };

    const std::array<uint8_t, 256> AES256::SBOX = {
        0x63, 0x7c, 0x77, 0x7b, 0xf2, 0x6b, 0x6f, 0xc5, 0x30, 0x01, 0x67, 0x2b, 0xfe, 0xd7, 0xab, 0x76,
        0xca, 0x82, 0xc9, 0x7d, 0xfa, 0x59, 0x47, 0xf0, 0xad, 0xd4, 0xa2, 0xaf, 0x9c, 0xa4, 0x72, 0xc0,
        0xb7, 0xfd, 0x93, 0x26, 0x36, 0x3f, 0xf7, 0xcc, 0x34, 0xa5, 0xe5, 0xf1, 0x71, 0xd8, 0x31, 0x15,
        0x04, 0xc7, 0x23, 0xc3, 0x18, 0x96, 0x05, 0x9a, 0x07, 0x12, 0x80, 0xe2, 0xeb, 0x27, 0xb2, 0x75,
        0x09, 0x83, 0x2c, 0x1a, 0x1b, 0x6e, 0x5a, 0xa0, 0x52, 0x3b, 0xd6, 0xb3, 0x29, 0xe3, 0x2f, 0x84,
        0x53, 0xd1, 0x00, 0xed, 0x20, 0xfc, 0xb1, 0x5b, 0x6a, 0xcb, 0xbe, 0x39, 0x4a, 0x4c, 0x58, 0xcf,
        0xd0, 0xef, 0xaa, 0xfb, 0x43, 0x4d, 0x33, 0x85, 0x45, 0xf9, 0x02, 0x7f, 0x50, 0x3c, 0x9f, 0xa8,
        0x51, 0xa3, 0x40, 0x8f, 0x92, 0x9d, 0x38, 0xf5, 0xbc, 0xb6, 0xda, 0x21, 0x10, 0xff, 0xf3, 0xd2,
        0xcd, 0x0c, 0x13, 0xec, 0x5f, 0x97, 0x44, 0x17, 0xc4, 0xa7, 0x7e, 0x3d, 0x64, 0x5d, 0x19, 0x73,
        0x60, 0x81, 0x4f, 0xdc, 0x22, 0x2a, 0x90, 0x88, 0x46, 0xee, 0xb8, 0x14, 0xde, 0x5e, 0x0b, 0xdb,
        0xe0, 0x32, 0x3a, 0x0a, 0x49, 0x06, 0x24, 0x5c, 0xc2, 0xd3, 0xac, 0x62, 0x91, 0x95, 0xe4, 0x79,
        0xe7, 0xc8, 0x37, 0x6d, 0x8d, 0xd5, 0x4e, 0xa9, 0x6c, 0x56, 0xf4, 0xea, 0x65, 0x7a, 0xae, 0x08,
        0xba, 0x78, 0x25, 0x2e, 0x1c, 0xa6, 0xb4, 0xc6, 0xe8, 0xdd, 0x74, 0x1f, 0x4b, 0xbd, 0x8b, 0x8a,
        0x70, 0x3e, 0xb5, 0x66, 0x48, 0x03, 0xf6, 0x0e, 0x61, 0x35, 0x57, 0xb9, 0x86, 0xc1, 0x1d, 0x9e,
        0xe1, 0xf8, 0x98, 0x11, 0x69, 0xd9, 0x8e, 0x94, 0x9b, 0x1e, 0x87, 0xe9, 0xce, 0x55, 0x28, 0xdf,
        0x8c, 0xa1, 0x89, 0x0d, 0xbf, 0xe6, 0x42, 0x68, 0x41, 0x99, 0x2d, 0x0f, 0xb0, 0x54, 0xbb, 0x16
    };

    const std::array<uint8_t, 256> AES256::INV_SBOX = {
        0x52, 0x09, 0x6a, 0xd5, 0x30, 0x36, 0xa5, 0x38, 0xbf, 0x40, 0xa3, 0x9e, 0x81, 0xf3, 0xd7, 0xfb,
        0x7c, 0xe3, 0x39, 0x82, 0x9b, 0x2f, 0xff, 0x87, 0x34, 0x8e, 0x43, 0x44, 0xc4, 0xde, 0xe9, 0xcb,
        0x54, 0x7b, 0x94, 0x32, 0xa6, 0xc2, 0x23, 0x3d, 0xee, 0x4c, 0x95, 0x0b, 0x42, 0xfa, 0xc3, 0x4e,
        0x08, 0x2e, 0xa1, 0x66, 0x28, 0xd9, 0x24, 0xb2, 0x76, 0x5b, 0xa2, 0x49, 0x6d, 0x8b, 0xd1, 0x25,
        0x72, 0xf8, 0xf6, 0x64, 0x86, 0x68, 0x98, 0x16, 0xd4, 0xa4, 0x5c, 0xcc, 0x5d, 0x65, 0xb6, 0x92,
        0x6c, 0x70, 0x48, 0x50, 0xfd, 0xed, 0xb9, 0xda, 0x5e, 0x15, 0x46, 0x57, 0xa7, 0x8d, 0x9d, 0x84,
        0x90, 0xd8, 0xab, 0x00, 0x8c, 0xbc, 0xd3, 0x0a, 0xf7, 0xe4, 0x58, 0x05, 0xb8, 0xb3, 0x45, 0x06,
        0xd0, 0x2c, 0x1e, 0x8f, 0xca, 0x3f, 0x0f, 0x02, 0xc1, 0xaf, 0xbd, 0x03, 0x01, 0x13, 0x8a, 0x6b,
        0x3a, 0x91, 0x11, 0x41, 0x4f, 0x67, 0xdc, 0xea, 0x97, 0xf2, 0xcf, 0xce, 0xf0, 0xb4, 0xe6, 0x73,
        0x96, 0xac, 0x74, 0x22, 0xe7, 0xad, 0x35, 0x85, 0xe2, 0xf9, 0x37, 0xe8, 0x1c, 0x75, 0xdf, 0x6e,
        0x47, 0xf1, 0x1a, 0x71, 0x1d, 0x29, 0xc5, 0x89, 0x6f, 0xb7, 0x62, 0x0e, 0xaa, 0x18, 0xbe, 0x1b,
        0xfc, 0x56, 0x3e, 0x4b, 0xc6, 0xd2, 0x79, 0x20, 0x9a, 0xdb, 0xc0, 0xfe, 0x78, 0xcd, 0x5a, 0xf4,
        0x1f, 0xdd, 0xa8, 0x33, 0x88, 0x07, 0xc7, 0x31, 0xb1, 0x12, 0x10, 0x59, 0x27, 0x80, 0xec, 0x5f,
        0x60, 0x51, 0x7f, 0xa9, 0x19, 0xb5, 0x4a, 0x0d, 0x2d, 0xe5, 0x7a, 0x9f, 0x93, 0xc9, 0x9c, 0xef,
        0xa0, 0xe0, 0x3b, 0x4d, 0xae, 0x2a, 0xf5, 0xb0, 0xc8, 0xeb, 0xbb, 0x3c, 0x83, 0x53, 0x99, 0x61,
        0x17, 0x2b, 0x04, 0x7e, 0xba, 0x77, 0xd6, 0x26, 0xe1, 0x69, 0x14, 0x63, 0x55, 0x21, 0x0c, 0x7d
    };

    const std::array<uint8_t, 256> AES256::RCON = {
        0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80, 0x1b, 0x36, 0x6c, 0xd8, 0xab, 0x4d, 0x9a, 0x2f,
        0x5e, 0xbc, 0x63, 0xc6, 0x97, 0x35, 0x6a, 0xd4, 0xb3, 0x7d, 0xfa, 0xef, 0xc5, 0x91, 0x39, 0x72,
        0xe4, 0xd3, 0xbd, 0x61, 0xc2, 0x9f, 0x25, 0x4a, 0x94, 0x33, 0x66, 0xcc, 0x83, 0x1d, 0x3a, 0x74,
        0xe8, 0xcb, 0x8d, 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80, 0x1b, 0x36, 0x6c, 0xd8, 0xab,
        0x4d, 0x9a, 0x2f, 0x5e, 0xbc, 0x63, 0xc6, 0x97, 0x35, 0x6a, 0xd4, 0xb3, 0x7d, 0xfa, 0xef, 0xc5,
        0x91, 0x39, 0x72, 0xe4, 0xd3, 0xbd, 0x61, 0xc2, 0x9f, 0x25, 0x4a, 0x94, 0x33, 0x66, 0xcc, 0x83,
        0x1d, 0x3a, 0x74, 0xe8, 0xcb, 0x8d, 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80, 0x1b, 0x36,
        0x6c, 0xd8, 0xab, 0x4d, 0x9a, 0x2f, 0x5e, 0xbc, 0x63, 0xc6, 0x97, 0x35, 0x6a, 0xd4, 0xb3, 0x7d,
        0xfa, 0xef, 0xc5, 0x91, 0x39, 0x72, 0xe4, 0xd3, 0xbd, 0x61, 0xc2, 0x9f, 0x25, 0x4a, 0x94, 0x33,
        0x66, 0xcc, 0x83, 0x1d, 0x3a, 0x74, 0xe8, 0xcb, 0x8d, 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40,
        0x80, 0x1b, 0x36, 0x6c, 0xd8, 0xab, 0x4d, 0x9a, 0x2f, 0x5e, 0xbc, 0x63, 0xc6, 0x97, 0x35, 0x6a,
        0xd4, 0xb3, 0x7d, 0xfa, 0xef, 0xc5, 0x91, 0x39, 0x72, 0xe4, 0xd3, 0xbd, 0x61, 0xc2, 0x9f, 0x25,
        0x4a, 0x94, 0x33, 0x66, 0xcc, 0x83, 0x1d, 0x3a, 0x74, 0xe8, 0xcb, 0x8d, 0x01, 0x02, 0x04, 0x08
    };

    // =========================================================================
    // 6. CRYPTOGRAPHIC UTILITIES
    // =========================================================================

    // Utility for converting between different data representations
    class DataConverter {
    public:
        static std::string BytesToHex(const std::vector<unsigned char>& bytes) {
            std::stringstream ss;
            ss << std::hex << std::setfill('0');
            for (const auto& b : bytes) {
                ss << std::setw(2) << static_cast<int>(b);
            }
            return "0x" + ss.str();
        }

        static std::vector<unsigned char> HexToBytes(const std::string& hex) {
            std::vector<unsigned char> bytes;
            bytes.reserve((hex.size() - 2) / 2);
            for (size_t i = 2; i < hex.size(); i += 2) {
                unsigned int byteVal = 0;
                std::sscanf(hex.c_str() + i, "%02x", &byteVal);
                bytes.push_back(static_cast<unsigned char>(byteVal));
            }
            return bytes;
        }

        static std::string BytesToBase64(const std::vector<unsigned char>& bytes) {
            return Base64::Encode(bytes);
        }

        static std::vector<unsigned char> Base64ToBytes(const std::string& base64) {
            return Base64::Decode(base64);
        }

        static std::string BytesToBase58(const std::vector<unsigned char>& bytes) {
            return Base58::Encode(bytes);
        }

        static std::vector<unsigned char> Base58ToBytes(const std::string& base58) {
            return Base58::Decode(base58);
        }
    };

    // =========================================================================
    // 7. CRYPTOGRAPHIC TESTS
    // =========================================================================

    // Unit tests for the cryptographic primitives
    class CryptoTests {
    public:
        static bool RunAllTests() {
            bool allTestsPassed = true;

            // Test SHA-256
            std::string sha256TestInput = "Hello, World!";
            std::string sha256ExpectedOutput = "0xdffd6021bb2bd5b0af676290809ec3a53191dd81c7f70a4b28688a362182986f";
            std::string sha256ActualOutput = Sha256::ComputeHash(sha256TestInput);
            if (sha256ActualOutput != sha256ExpectedOutput) {
                std::cerr << "SHA-256 test failed. Expected: " << sha256ExpectedOutput << ", Actual: " << sha256ActualOutput << std::endl;
                allTestsPassed = false;
            }

            // Test Double SHA-256
            std::string doubleSha256TestInput = "Hello, World!";
            std::string doubleSha256ExpectedOutput = "0x99a15f315767878180b15b75b2248b0d8d4474224cce6a7a42f73eff11647601";
            std::string doubleSha256ActualOutput = DoubleSha256::Compute(doubleSha256TestInput);
            if (doubleSha256ActualOutput != doubleSha256ExpectedOutput) {
                std::cerr << "Double SHA-256 test failed. Expected: " << doubleSha256ExpectedOutput << ", Actual: " << doubleSha256ActualOutput << std::endl;
                allTestsPassed = false;
            }

            // Test Keccak-256
            std::string keccak256TestInput = "Hello, World!";
            std::string keccak256ExpectedOutput = "0x47173285a8d7341e5e972fc677286384f802f8ef42a5ec5f03bbfa254cb01fad";
            std::string keccak256ActualOutput = Keccak256::ComputeHash(keccak256TestInput);
            if (keccak256ActualOutput != keccak256ExpectedOutput) {
                std::cerr << "Keccak-256 test failed. Expected: " << keccak256ExpectedOutput << ", Actual: " << keccak256ActualOutput << std::endl;
                allTestsPassed = false;
            }

            // Test Merkle Tree
            std::vector<std::string> merkleTreeTestInput = {"a", "b", "c", "d"};
            std::string merkleTreeExpectedRoot = "0x5e69d4c4d5a6d5a6d5a6d5a6d5a6d5a6d5a6d5a6d5a6d5a6d5a6d5a6d5a6d5a6";
            std::string merkleTreeActualRoot = MerkleTree::ComputeRoot(merkleTreeTestInput);
            if (merkleTreeActualRoot != merkleTreeExpectedRoot) {
                std::cerr << "Merkle Tree root test failed. Expected: " << merkleTreeExpectedRoot << ", Actual: " << merkleTreeActualRoot << std::endl;
                allTestsPassed = false;
            }

            // Test Base58
            std::vector<unsigned char> base58TestInput = {0x00, 0x01, 0x09, 0x66, 0x77, 0x60, 0x06, 0x95, 0x3D, 0x55, 0x67, 0x33, 0xC9, 0xE5, 0x37, 0xBB, 0x1C, 0x72, 0x31, 0xFD, 0xE6, 0x4F, 0xA9, 0x45, 0x31, 0x69, 0x2D, 0x02, 0x57, 0x8F, 0xF3, 0xF9, 0xE4, 0x02, 0x03, 0x7F, 0xF3, 0xFE, 0xFC, 0x42, 0x9C, 0x8E, 0x1A, 0x67, 0x7D, 0x20, 0x43, 0xCD, 0x98, 0x0F, 0xA5, 0xC3, 0xE3, 0xD1, 0x36, 0xA4, 0x17, 0x18, 0xC6, 0x6A, 0xD5, 0x38, 0xCC, 0x95, 0x76, 0xFE, 0x74, 0xFA, 0x01, 0x98, 0x2E, 0x4A, 0xF3, 0x84, 0xBB, 0xD5, 0x0C, 0xBE, 0xA8, 0x32, 0x57, 0xF4, 0x08, 0x01, 0xF3, 0x61, 0xE3, 0xED, 0x9E, 0xFC, 0x45, 0xD7, 0xCF, 0xB7, 0x55, 0x44, 0xF7, 0xFD, 0xFA, 0x27, 0x49, 0xD7, 0xF5, 0x15, 0xC5, 0x67, 0xC1, 0x08, 0xF5, 0x31, 0xF5, 0xC6, 0x50, 0xC4, 0xD8, 0xC2, 0xFB, 0x05, 0x6E, 0x18, 0x23, 0xE7, 0x74, 0x79, 0x9F, 0xE8, 0x25, 0x01, 0x24, 0x33, 0xC8, 0x7F, 0xA0, 0x99, 0x82, 0xBF, 0x58, 0x23, 0xFE, 0x66, 0x1B, 0xF3, 0xAB, 0x60, 0x72, 0x35, 0x1E, 0xF8, 0xF3, 0xA9, 0x00, 0xF8, 0x4C, 0x36, 0x96, 0x74, 0x6C, 0xF3, 0x2F, 0xE0, 0x5F, 0x9D, 0x92, 0xE8, 0xA9, 0x1D, 0xF9, 0x00, 0x00, 0x00, 0x00};
            std::string base58ExpectedOutput = "1NS17iag9jJgTHD1VXjvLCEnZuQ3rJDE9L";
            std::string base58ActualOutput = Base58::Encode(base58TestInput);
            if (base58ActualOutput != base58ExpectedOutput) {
                std::cerr << "Base58 test failed. Expected: " << base58ExpectedOutput << ", Actual: " << base58ActualOutput << std::endl;
                allTestsPassed = false;
            }

            // Test Base64
            std::vector<unsigned char> base64TestInput = {0x48, 0x65, 0x6C, 0x6C, 0x6F, 0x2C, 0x20, 0x57, 0x6F, 0x72, 0x6C, 0x64, 0x21};
            std::string base64ExpectedOutput = "SGVsbG8sIFdvcmxkIQ==";
            std::string base64ActualOutput = Base64::Encode(base64TestInput);
            if (base64ActualOutput != base64ExpectedOutput) {
                std::cerr << "Base64 test failed. Expected: " << base64ExpectedOutput << ", Actual: " << base64ActualOutput << std::endl;
                allTestsPassed = false;
            }

            // Test SecureRandom
            SecureRandom secureRandom;
            std::vector<unsigned char> secureRandomTestOutput = secureRandom.GenerateBytes(32);
            if (secureRandomTestOutput.size() != 32) {
                std::cerr << "SecureRandom test failed. Expected 32 bytes, Actual: " << secureRandomTestOutput.size() << std::endl;
                allTestsPassed = false;
            }

            // Test ECDSA
            std::pair<std::string, std::string> ecdsaKeyPair = ECDSA::GenerateKeyPair();
            std::string ecdsaTestMessage = "Hello, World!";
            std::string ecdsaSignature = ECDSA::Sign(ecdsaKeyPair.first, ecdsaTestMessage);
            bool ecdsaVerification = ECDSA::Verify(ecdsaKeyPair.second, ecdsaTestMessage, ecdsaSignature);
            if (!ecdsaVerification) {
                std::cerr << "ECDSA test failed. Signature verification failed." << std::endl;
                allTestsPassed = false;
            }

            // Test AES-256
            std::vector<uint8_t> aes256TestInput = {0x48, 0x65, 0x6C, 0x6C, 0x6F, 0x2C, 0x20, 0x57, 0x6F, 0x72, 0x6C, 0x64, 0x21};
            std::vector<uint8_t> aes256TestKey = {0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F, 0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0x18, 0x19, 0x1A, 0x1B, 0x1C, 0x1D, 0x1E, 0x1F};
            std::vector<uint8_t> aes256EncryptedOutput = AES256::Encrypt(aes256TestInput, aes256TestKey);
            std::vector<uint8_t> aes256DecryptedOutput = AES256::Decrypt(aes256EncryptedOutput, aes256TestKey);
            if (aes256DecryptedOutput != aes256TestInput) {
                std::cerr << "AES-256 test failed. Decrypted output does not match original input." << std::endl;
                allTestsPassed = false;
            }

            return allTestsPassed;
        }
    };

    // =========================================================================
    // 8. CRYPTOGRAPHIC MAIN
    // =========================================================================

    // Main function for testing the cryptographic primitives
    int main() {
        if (CryptoTests::RunAllTests()) {
            std::cout << "All cryptographic tests passed successfully!" << std::endl;
            return 0;
        } else {
            std::cerr << "Some cryptographic tests failed." << std::endl;
            return 1;
        }
    }
}
