package main

import (
    "encoding/json"
    "net/http"
    "net/http/httptest"
    "strings"
    "testing"
)

func TestNewWalletStore(t *testing.T) {
    store := NewWalletStore()

    if len(store.wallets) != 3 {
        t.Errorf("Expected 3 demo wallets, got %d", len(store.wallets))
    }

    if store.metrics.ActiveWallets != 3 {
        t.Errorf("Expected 3 active wallets, got %d", store.metrics.ActiveWallets)
    }
}

func TestGetOrCreateWallet(t *testing.T) {
    store := NewWalletStore()
    addr := "0x1234567890123456789012345678901234567890"

    wallet, err := store.GetOrCreateWallet(addr)
    if err != nil {
        t.Fatalf("GetOrCreateWallet failed: %v", err)
    }

    if wallet.Address != strings.ToLower(addr) {
        t.Errorf("Expected wallet address %s, got %s", strings.ToLower(addr), wallet.Address)
    }

    if wallet.Balance["OPUS"] != 100.0 {
        t.Errorf("Expected initial OPUS balance 100.0, got %f", wallet.Balance["OPUS"])
    }
}

func TestGetOrCreateWalletInvalidAddress(t *testing.T) {
    store := NewWalletStore()
    addr := "invalid_address"

    _, err := store.GetOrCreateWallet(addr)
    if err == nil {
        t.Error("Expected error for invalid address, got nil")
    }
}

func TestTransfer(t *testing.T) {
    store := NewWalletStore()
    from := "0x71C7656EC7ab88b098defB751B7401B5f6d8976F"
    to := "0xF39Fd6e51aad88F6F4ce6aB8827279cffFb92266"
    token := "OPUS"
    amount := 10.0

    tx, err := store.Transfer(TransferRequest{From: from, To: to, Token: token, Amount: amount})
    if err != nil {
        t.Fatalf("Transfer failed: %v", err)
    }

    if tx.Status != StatusPending {
        t.Errorf("Expected transaction status PENDING, got %s", tx.Status)
    }

    if tx.Amount != amount {
        t.Errorf("Expected transaction amount %f, got %f", amount, tx.Amount)
    }
}

func TestTransferInsufficientBalance(t *testing.T) {
    store := NewWalletStore()
    from := "0x71C7656EC7ab88b098defB751B7401B5f6d8976F"
    to := "0xF39Fd6e51aad88F6F4ce6aB8827279cffFb92266"
    token := "OPUS"
    amount := 100000.0

    _, err := store.Transfer(TransferRequest{From: from, To: to, Token: token, Amount: amount})
    if err == nil {
        t.Error("Expected error for insufficient balance, got nil")
    }
}

func TestTransferInvalidToken(t *testing.T) {
    store := NewWalletStore()
    from := "0x71C7656EC7ab88b098defB751B7401B5f6d8976F"
    to := "0xF39Fd6e51aad88F6F4ce6aB8827279cffFb92266"
    token := "INVALID"
    amount := 10.0

    _, err := store.Transfer(TransferRequest{From: from, To: to, Token: token, Amount: amount})
    if err == nil {
        t.Error("Expected error for invalid token, got nil")
    }
}

func TestRelayTx(t *testing.T) {
    store := NewWalletStore()
    from := "0x71C7656EC7ab88b098defB751B7401B5f6d8976F"
    to := "0xF39Fd6e51aad88F6F4ce6aB8827279cffFb92266"
    token := "OPUS"
    amount := 10.0
    fee := 0.1
    nonce := uint64(0)
    signature := "test_signature"

    tx, err := store.RelayTx(RelayTxRequest{From: from, To: to, Token: token, Amount: amount, Fee: fee, Nonce: nonce, Signature: signature})
    if err != nil {
        t.Fatalf("RelayTx failed: %v", err)
    }

    if tx.Status != StatusPending {
        t.Errorf("Expected transaction status PENDING, got %s", tx.Status)
    }

    if tx.Amount != amount {
        t.Errorf("Expected transaction amount %f, got %f", amount, tx.Amount)
    }

    if tx.Fee != fee {
        t.Errorf("Expected transaction fee %f, got %f", fee, tx.Fee)
    }
}

func TestRelayTxInvalidNonce(t *testing.T) {
    store := NewWalletStore()
    from := "0x71C7656EC7ab88b098defB751B7401B5f6d8976F"
    to := "0xF39Fd6e51aad88F6F4ce6aB8827279cffFb92266"
    token := "OPUS"
    amount := 10.0
    fee := 0.1
    nonce := uint64(100)
    signature := "test_signature"

    _, err := store.RelayTx(RelayTxRequest{From: from, To: to, Token: token, Amount: amount, Fee: fee, Nonce: nonce, Signature: signature})
    if err == nil {
        t.Error("Expected error for invalid nonce, got nil")
    }
}

func TestGetWallet(t *testing.T) {
    store := NewWalletStore()
    addr := "0x71C7656EC7ab88b098defB751B7401B5f6d8976F"

    wallet, exists := store.GetWallet(addr)
    if !exists {
        t.Error("Expected wallet to exist, got false")
    }

    if wallet.Address != strings.ToLower(addr) {
        t.Errorf("Expected wallet address %s, got %s", strings.ToLower(addr), wallet.Address)
    }
}

func TestGetWalletNonExistent(t *testing.T) {
    store := NewWalletStore()
    addr := "0x1234567890123456789012345678901234567890"

    _, exists := store.GetWallet(addr)
    if exists {
        t.Error("Expected wallet to not exist, got true")
    }
}

func TestGetMetrics(t *testing.T) {
    store := NewWalletStore()

    metrics := store.GetMetrics()

    if metrics.ActiveWallets != 3 {
        t.Errorf("Expected 3 active wallets, got %d", metrics.ActiveWallets)
    }
}

func TestGetTxHistory(t *testing.T) {
    store := NewWalletStore()
    addr := "0x71C7656EC7ab88b098defB751B7401B5f6d8976F"

    txHistory := store.GetTxHistory(addr)

    if len(txHistory) != 0 {
        t.Errorf("Expected 0 transactions, got %d", len(txHistory))
    }
}

func TestGetTxHistoryNonExistent(t *testing.T) {
    store := NewWalletStore()
    addr := "0x1234567890123456789012345678901234567890"

    txHistory := store.GetTxHistory(addr)

    if len(txHistory) != 0 {
        t.Errorf("Expected 0 transactions, got %d", len(txHistory))
    }
}

func TestGetMempool(t *testing.T) {
    store := NewWalletStore()

    mempool := store.GetMempool()

    if len(mempool) != 0 {
        t.Errorf("Expected 0 transactions in mempool, got %d", len(mempool))
    }
}

func TestGetBlocks(t *testing.T) {
    store := NewWalletStore()

    blocks := store.GetBlocks()

    if len(blocks) != 0 {
        t.Errorf("Expected 0 blocks, got %d", len(blocks))
    }
}

func TestGetBlock(t *testing.T) {
    store := NewWalletStore()
    blockNumber := uint64(1000000)

    block, exists := store.GetBlock(blockNumber)
    if exists {
        t.Error("Expected block to not exist, got true")
    }

    if block != nil {
        t.Error("Expected block to be nil, got non-nil")
    }
}

func TestGetBlockNonExistent(t *testing.T) {
    store := NewWalletStore()
    blockNumber := uint64(1000001)

    block, exists := store.GetBlock(blockNumber)
    if exists {
        t.Error("Expected block to not exist, got true")
    }

    if block != nil {
        t.Error("Expected block to be nil, got non-nil")
    }
}

func TestGetTx(t *testing.T) {
    store := NewWalletStore()
    txHash := "test_tx_hash"

    tx, exists := store.GetTx(txHash)
    if exists {
        t.Error("Expected transaction to not exist, got true")
    }

    if tx != nil {
        t.Error("Expected transaction to be nil, got non-nil")
    }
}

func TestGetTxNonExistent(t *testing.T) {
    store := NewWalletStore()
    txHash := "test_tx_hash"

    tx, exists := store.GetTx(txHash)
    if exists {
        t.Error("Expected transaction to not exist, got true")
    }

    if tx != nil {
        t.Error("Expected transaction to be nil, got non-nil")
    }
}
