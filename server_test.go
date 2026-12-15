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

    walletFrom, _ := store.GetWallet(from)
    walletTo, _ := store.GetWallet(to)

    if walletFrom.Balance[token] != 9990.0 {
        t.Errorf("Expected sender balance 9990.0, got %f", walletFrom.Balance[token])
    }

    if walletTo.Balance[token] != 10010.0 {
        t.Errorf("Expected recipient balance 10010.0, got %f", walletTo.Balance[token])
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
    fee := 1.0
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

    if tx.Nonce != nonce {
        t.Errorf("Expected transaction nonce %d, got %d", nonce, tx.Nonce)
    }

    if tx.Signature != signature {
        t.Errorf("Expected transaction signature %s, got %s", signature, tx.Signature)
    }
}

func TestRelayTxInvalidNonce(t *testing.T) {
    store := NewWalletStore()
    from := "0x71C7656EC7ab88b098defB751B7401B5f6d8976F"
    to := "0xF39Fd6e51aad88F6F4ce6aB8827279cffFb92266"
    token := "OPUS"
    amount := 10.0
    fee := 1.0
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

    if metrics.TotalRequests != 0 {
        t.Errorf("Expected total requests 0, got %d", metrics.TotalRequests)
    }

    if metrics.TotalTransfers != 0 {
        t.Errorf("Expected total transfers 0, got %d", metrics.TotalTransfers)
    }

    if metrics.TotalRelayed != 0 {
        t.Errorf("Expected total relayed 0, got %d", metrics.TotalRelayed)
    }

    if metrics.FailedTransfers != 0 {
        t.Errorf("Expected failed transfers 0, got %d", metrics.FailedTransfers)
    }

    if metrics.ActiveWallets != 3 {
        t.Errorf("Expected active wallets 3, got %d", metrics.ActiveWallets)
    }

    if metrics.MempoolSize != 0 {
        t.Errorf("Expected mempool size 0, got %d", metrics.MempoolSize)
    }
}

func TestGetBlockInfo(t *testing.T) {
    store := NewWalletStore()

    blockInfo, err := store.GetBlockInfo(1000000)
    if err != nil {
        t.Fatalf("GetBlockInfo failed: %v", err)
    }

    if blockInfo.BlockNumber != 1000000 {
        t.Errorf("Expected block number 1000000, got %d", blockInfo.BlockNumber)
    }

    if blockInfo.TxCount != 0 {
        t.Errorf("Expected transaction count 0, got %d", blockInfo.TxCount)
    }
}

func TestGetBlockInfoNonExistent(t *testing.T) {
    store := NewWalletStore()

    _, err := store.GetBlockInfo(999999)
    if err == nil {
        t.Error("Expected error for non-existent block, got nil")
    }
}

func TestGetTransaction(t *testing.T) {
    store := NewWalletStore()
    from := "0x71C7656EC7ab88b098defB751B7401B5f6d8976F"
    to := "0xF39Fd6e51aad88F6F4ce6aB8827279cffFb92266"
    token := "OPUS"
    amount := 10.0

    tx, _ := store.Transfer(TransferRequest{From: from, To: to, Token: token, Amount: amount})

    retrievedTx, err := store.GetTransaction(tx.TxHash)
    if err != nil {
        t.Fatalf("GetTransaction failed: %v", err)
    }

    if retrievedTx.TxHash != tx.TxHash {
        t.Errorf("Expected transaction hash %s, got %s", tx.TxHash, retrievedTx.TxHash)
    }

    if retrievedTx.From != tx.From {
        t.Errorf("Expected sender address %s, got %s", tx.From, retrievedTx.From)
    }

    if retrievedTx.To != tx.To {
        t.Errorf("Expected recipient address %s, got %s", tx.To, retrievedTx.To)
    }

    if retrievedTx.Token != tx.Token {
        t.Errorf("Expected token %s, got %s", tx.Token, retrievedTx.Token)
    }

    if retrievedTx.Amount != tx.Amount {
        t.Errorf("Expected amount %f, got %f", tx.Amount, retrievedTx.Amount)
    }

    if retrievedTx.Status != tx.Status {
        t.Errorf("Expected status %s, got %s", tx.Status, retrievedTx.Status)
    }
}

func TestGetTransactionNonExistent(t *testing.T) {
    store := NewWalletStore()

    _, err := store.GetTransaction("non_existent_tx_hash")
    if err == nil {
        t.Error("Expected error for non-existent transaction, got nil")
    }
}

func TestGetTransactionHistory(t *testing.T) {
    store := NewWalletStore()
    addr := "0x71C7656EC7ab88b098defB751B7401B5f6d8976F"
    from := "0x71C7656EC7ab88b098defB751B7401B5f6d8976F"
    to := "0xF39Fd6e51aad88F6F4ce6aB8827279cffFb92266"
    token := "OPUS"
    amount := 10.0

    store.Transfer(TransferRequest{From: from, To: to, Token: token, Amount: amount})

    txHistory, err := store.GetTransactionHistory(addr)
    if err != nil {
        t.Fatalf("GetTransactionHistory failed: %v", err)
    }

    if len(txHistory) != 1 {
        t.Errorf("Expected transaction history length 1, got %d", len(txHistory))
    }
}

func TestGetTransactionHistoryNonExistentWallet(t *testing.T) {
    store := NewWalletStore()
    addr := "0x1234567890123456789012345678901234567890"

    _, err := store.GetTransactionHistory(addr)
    if err == nil {
        t.Error("Expected error for non-existent wallet, got nil")
    }
}
