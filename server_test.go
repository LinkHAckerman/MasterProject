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

func TestTransferInvalidAddress(t *testing.T) {
    store := NewWalletStore()
    from := "invalid_address"
    to := "0xF39Fd6e51aad88F6F4ce6aB8827279cffFb92266"
    token := "OPUS"
    amount := 10.0

    _, err := store.Transfer(TransferRequest{From: from, To: to, Token: token, Amount: amount})
    if err == nil {
        t.Error("Expected error for invalid sender address, got nil")
    }
}

func TestRelayTx(t *testing.T) {
    store := NewWalletStore()
    from := "0x71C7656EC7ab88b098defB751B7401B5f6d8976F"
    to := "0xF39Fd6e51aad88F6F4ce6aB8827279cffFb92266"
    token := "OPUS"
    amount := 10.0
    fee := 0.1
    nonce := uint64(1)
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

func TestRelayTxInvalidToken(t *testing.T) {
    store := NewWalletStore()
    from := "0x71C7656EC7ab88b098defB751B7401B5f6d8976F"
    to := "0xF39Fd6e51aad88F6F4ce6aB8827279cffFb92266"
    token := "INVALID"
    amount := 10.0
    fee := 0.1
    nonce := uint64(1)
    signature := "test_signature"

    _, err := store.RelayTx(RelayTxRequest{From: from, To: to, Token: token, Amount: amount, Fee: fee, Nonce: nonce, Signature: signature})
    if err == nil {
        t.Error("Expected error for invalid token, got nil")
    }
}

func TestRelayTxInvalidAddress(t *testing.T) {
    store := NewWalletStore()
    from := "invalid_address"
    to := "0xF39Fd6e51aad88F6F4ce6aB8827279cffFb92266"
    token := "OPUS"
    amount := 10.0
    fee := 0.1
    nonce := uint64(1)
    signature := "test_signature"

    _, err := store.RelayTx(RelayTxRequest{From: from, To: to, Token: token, Amount: amount, Fee: fee, Nonce: nonce, Signature: signature})
    if err == nil {
        t.Error("Expected error for invalid sender address, got nil")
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

func TestHandleCreateWallet(t *testing.T) {
    store := NewWalletStore()
    server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
        store.HandleCreateWallet(w, r)
    }))
    defer server.Close()

    addr := "0x1234567890123456789012345678901234567890"
    reqBody, _ := json.Marshal(CreateWalletRequest{Address: addr})

    resp, err := http.Post(server.URL, "application/json", strings.NewReader(string(reqBody)))
    if err != nil {
        t.Fatalf("Failed to send request: %v", err)
    }
    defer resp.Body.Close()

    if resp.StatusCode != http.StatusOK {
        t.Errorf("Expected status code %d, got %d", http.StatusOK, resp.StatusCode)
    }

    var apiResp APIResponse
    if err := json.NewDecoder(resp.Body).Decode(&apiResp); err != nil {
        t.Fatalf("Failed to decode response: %v", err)
    }

    if !apiResp.Success {
        t.Error("Expected success true, got false")
    }

    wallet, ok := apiResp.Data.(map[string]interface{})["wallet"].(map[string]interface{})
    if !ok {
        t.Fatal("Failed to parse wallet data")
    }

    if wallet["address"].(string) != strings.ToLower(addr) {
        t.Errorf("Expected wallet address %s, got %s", strings.ToLower(addr), wallet["address"].(string))
    }
}

func TestHandleCreateWalletInvalidAddress(t *testing.T) {
    store := NewWalletStore()
    server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
        store.HandleCreateWallet(w, r)
    }))
    defer server.Close()

    addr := "invalid_address"
    reqBody, _ := json.Marshal(CreateWalletRequest{Address: addr})

    resp, err := http.Post(server.URL, "application/json", strings.NewReader(string(reqBody)))
    if err != nil {
        t.Fatalf("Failed to send request: %v", err)
    }
    defer resp.Body.Close()

    if resp.StatusCode != http.StatusBadRequest {
        t.Errorf("Expected status code %d, got %d", http.StatusBadRequest, resp.StatusCode)
    }

    var apiResp APIResponse
    if err := json.NewDecoder(resp.Body).Decode(&apiResp); err != nil {
        t.Fatalf("Failed to decode response: %v", err)
    }

    if apiResp.Success {
        t.Error("Expected success false, got true")
    }

    if apiResp.Error == "" {
        t.Error("Expected error message, got empty string")
    }
}

func TestHandleTransfer(t *testing.T) {
    store := NewWalletStore()
    server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
        store.HandleTransfer(w, r)
    }))
    defer server.Close()

    from := "0x71C7656EC7ab88b098defB751B7401B5f6d8976F"
    to := "0xF39Fd6e51aad88F6F4ce6aB8827279cffFb92266"
    token := "OPUS"
    amount := 10.0
    reqBody, _ := json.Marshal(TransferRequest{From: from, To: to, Token: token, Amount: amount})

    resp, err := http.Post(server.URL, "application/json", strings.NewReader(string(reqBody)))
    if err != nil {
        t.Fatalf("Failed to send request: %v", err)
    }
    defer resp.Body.Close()

    if resp.StatusCode != http.StatusOK {
        t.Errorf("Expected status code %d, got %d", http.StatusOK, resp.StatusCode)
    }

    var apiResp APIResponse
    if err := json.NewDecoder(resp.Body).Decode(&apiResp); err != nil {
        t.Fatalf("Failed to decode response: %v", err)
    }

    if !apiResp.Success {
        t.Error("Expected success true, got false")
    }

    tx, ok := apiResp.Data.(map[string]interface{})["transaction"].(map[string]interface{})
    if !ok {
        t.Fatal("Failed to parse transaction data")
    }

    if tx["status"].(string) != string(StatusPending) {
        t.Errorf("Expected transaction status %s, got %s", StatusPending, tx["status"].(string))
    }

    if tx["amount"].(float64) != amount {
        t.Errorf("Expected transaction amount %f, got %f", amount, tx["amount"].(float64))
    }
}

func TestHandleTransferInvalidToken(t *testing.T) {
    store := NewWalletStore()
    server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
        store.HandleTransfer(w, r)
    }))
    defer server.Close()

    from := "0x71C7656EC7ab88b098defB751B7401B5f6d8976F"
    to := "0xF39Fd6e51aad88F6F4ce6aB8827279cffFb92266"
    token := "INVALID"
    amount := 10.0
    reqBody, _ := json.Marshal(TransferRequest{From: from, To: to, Token: token, Amount: amount})

    resp, err := http.Post(server.URL, "application/json", strings.NewReader(string(reqBody)))
    if err != nil {
        t.Fatalf("Failed to send request: %v", err)
    }
    defer resp.Body.Close()

    if resp.StatusCode != http.StatusBadRequest {
        t.Errorf("Expected status code %d, got %d", http.StatusBadRequest, resp.StatusCode)
    }

    var apiResp APIResponse
    if err := json.NewDecoder(resp.Body).Decode(&apiResp); err != nil {
        t.Fatalf("Failed to decode response: %v", err)
    }

    if apiResp.Success {
        t.Error("Expected success false, got true")
    }

    if apiResp.Error == "" {
        t.Error("Expected error message, got empty string")
    }
}

func TestHandleRelayTx(t *testing.T) {
    store := NewWalletStore()
    server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
        store.HandleRelayTx(w, r)
    }))
    defer server.Close()

    from := "0x71C7656EC7ab88b098defB751B7401B5f6d8976F"
    to := "0xF39Fd6e51aad88F6F4ce6aB8827279cffFb92266"
    token := "OPUS"
    amount := 10.0
    fee := 0.1
    nonce := uint64(1)
    signature := "test_signature"
    reqBody, _ := json.Marshal(RelayTxRequest{From: from, To: to, Token: token, Amount: amount, Fee: fee, Nonce: nonce, Signature: signature})

    resp, err := http.Post(server.URL, "application/json", strings.NewReader(string(reqBody)))
    if err != nil {
        t.Fatalf("Failed to send request: %v", err)
    }
    defer resp.Body.Close()

    if resp.StatusCode != http.StatusOK {
        t.Errorf("Expected status code %d, got %d", http.StatusOK, resp.StatusCode)
    }

    var apiResp APIResponse
    if err := json.NewDecoder(resp.Body).Decode(&apiResp); err != nil {
        t.Fatalf("Failed to decode response: %v", err)
    }

    if !apiResp.Success {
        t.Error("Expected success true, got false")
    }

    tx, ok := apiResp.Data.(map[string]interface{})["transaction"].(map[string]interface{})
    if !ok {
        t.Fatal("Failed to parse transaction data")
    }

    if tx["status"].(string) != string(StatusPending) {
        t.Errorf("Expected transaction status %s, got %s", StatusPending, tx["status"].(string))
    }

    if tx["amount"].(float64) != amount {
        t.Errorf("Expected transaction amount %f, got %f", amount, tx["amount"].(float64))
    }

    if tx["fee"].(float64) != fee {
        t.Errorf("Expected transaction fee %f, got %f", fee, tx["fee"].(float64))
    }

    if tx["nonce"].(float64) != float64(nonce) {
        t.Errorf("Expected transaction nonce %d, got %f", nonce, tx["nonce"].(float64))
    }

    if tx["signature"].(string) != signature {
        t.Errorf("Expected transaction signature %s, got %s", signature, tx["signature"].(string))
    }
}

func TestHandleRelayTxInvalidToken(t *testing.T) {
    store := NewWalletStore()
    server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
        store.HandleRelayTx(w, r)
    }))
    defer server.Close()

    from := "0x71C7656EC7ab88b098defB751B7401B5f6d8976F"
    to := "0xF39Fd6e51aad88F6F4ce6aB8827279cffFb92266"
    token := "INVALID"
    amount := 10.0
    fee := 0.1
    nonce := uint64(1)
    signature := "test_signature"
    reqBody, _ := json.Marshal(RelayTxRequest{From: from, To: to, Token: token, Amount: amount, Fee: fee, Nonce: nonce, Signature: signature})

    resp, err := http.Post(server.URL, "application/json", strings.NewReader(string(reqBody)))
    if err != nil {
        t.Fatalf("Failed to send request: %v", err)
    }
    defer resp.Body.Close()

    if resp.StatusCode != http.StatusBadRequest {
        t.Errorf("Expected status code %d, got %d", http.StatusBadRequest, resp.StatusCode)
    }

    var apiResp APIResponse
    if err := json.NewDecoder(resp.Body).Decode(&apiResp); err != nil {
        t.Fatalf("Failed to decode response: %v", err)
    }

    if apiResp.Success {
        t.Error("Expected success false, got true")
    }

    if apiResp.Error == "" {
        t.Error("Expected error message, got empty string")
    }
}
