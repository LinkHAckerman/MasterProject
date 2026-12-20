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
    if metrics.TotalRequests != 0 {
        t.Errorf("Expected total requests 0, got %d", metrics.TotalRequests)
    }

    if metrics.TotalTransfers != 0 {
        t.Errorf("Expected total transfers 0, got %d", metrics.TotalTransfers)
    }
}

func TestHandleCreateWallet(t *testing.T) {
    store := NewWalletStore()
    router := mux.NewRouter()
    router.HandleFunc("/wallets", store.HandleCreateWallet).Methods("POST")

    addr := "0x1234567890123456789012345678901234567890"
    reqBody := CreateWalletRequest{Address: addr}
    body, _ := json.Marshal(reqBody)

    req, _ := http.NewRequest("POST", "/wallets", strings.NewReader(string(body)))
    req.Header.Set("Content-Type", "application/json")
    rr := httptest.NewRecorder()

    router.ServeHTTP(rr, req)

    if rr.Code != http.StatusOK {
        t.Errorf("Expected status code %d, got %d", http.StatusOK, rr.Code)
    }

    var resp APIResponse
    json.Unmarshal(rr.Body.Bytes(), &resp)

    if !resp.Success {
        t.Error("Expected success response, got false")
    }

    wallet, ok := resp.Data.(map[string]interface{})
    if !ok {
        t.Error("Expected wallet data in response")
    }

    if wallet["address"] != strings.ToLower(addr) {
        t.Errorf("Expected wallet address %s, got %s", strings.ToLower(addr), wallet["address"])
    }
}

func TestHandleTransfer(t *testing.T) {
    store := NewWalletStore()
    router := mux.NewRouter()
    router.HandleFunc("/transfers", store.HandleTransfer).Methods("POST")

    from := "0x71C7656EC7ab88b098defB751B7401B5f6d8976F"
    to := "0xF39Fd6e51aad88F6F4ce6aB8827279cffFb92266"
    token := "OPUS"
    amount := 10.0
    reqBody := TransferRequest{From: from, To: to, Token: token, Amount: amount}
    body, _ := json.Marshal(reqBody)

    req, _ := http.NewRequest("POST", "/transfers", strings.NewReader(string(body)))
    req.Header.Set("Content-Type", "application/json")
    rr := httptest.NewRecorder()

    router.ServeHTTP(rr, req)

    if rr.Code != http.StatusOK {
        t.Errorf("Expected status code %d, got %d", http.StatusOK, rr.Code)
    }

    var resp APIResponse
    json.Unmarshal(rr.Body.Bytes(), &resp)

    if !resp.Success {
        t.Error("Expected success response, got false")
    }

    tx, ok := resp.Data.(map[string]interface{})
    if !ok {
        t.Error("Expected transaction data in response")
    }

    if tx["status"] != string(StatusPending) {
        t.Errorf("Expected transaction status %s, got %s", StatusPending, tx["status"])
    }

    if tx["amount"] != amount {
        t.Errorf("Expected transaction amount %f, got %f", amount, tx["amount"])
    }
}

func TestHandleRelayTx(t *testing.T) {
    store := NewWalletStore()
    router := mux.NewRouter()
    router.HandleFunc("/relay", store.HandleRelayTx).Methods("POST")

    from := "0x71C7656EC7ab88b098defB751B7401B5f6d8976F"
    to := "0xF39Fd6e51aad88F6F4ce6aB8827279cffFb92266"
    token := "OPUS"
    amount := 10.0
    fee := 0.1
    nonce := uint64(0)
    signature := "test_signature"
    reqBody := RelayTxRequest{From: from, To: to, Token: token, Amount: amount, Fee: fee, Nonce: nonce, Signature: signature}
    body, _ := json.Marshal(reqBody)

    req, _ := http.NewRequest("POST", "/relay", strings.NewReader(string(body)))
    req.Header.Set("Content-Type", "application/json")
    rr := httptest.NewRecorder()

    router.ServeHTTP(rr, req)

    if rr.Code != http.StatusOK {
        t.Errorf("Expected status code %d, got %d", http.StatusOK, rr.Code)
    }

    var resp APIResponse
    json.Unmarshal(rr.Body.Bytes(), &resp)

    if !resp.Success {
        t.Error("Expected success response, got false")
    }

    tx, ok := resp.Data.(map[string]interface{})
    if !ok {
        t.Error("Expected transaction data in response")
    }

    if tx["status"] != string(StatusPending) {
        t.Errorf("Expected transaction status %s, got %s", StatusPending, tx["status"])
    }

    if tx["amount"] != amount {
        t.Errorf("Expected transaction amount %f, got %f", amount, tx["amount"])
    }

    if tx["fee"] != fee {
        t.Errorf("Expected transaction fee %f, got %f", fee, tx["fee"])
    }
}

func TestHandleGetWallet(t *testing.T) {
    store := NewWalletStore()
    router := mux.NewRouter()
    router.HandleFunc("/wallets/{address}", store.HandleGetWallet).Methods("GET")

    addr := "0x71C7656EC7ab88b098defB751B7401B5f6d8976F"
    req, _ := http.NewRequest("GET", "/wallets/"+addr, nil)
    rr := httptest.NewRecorder()

    router.ServeHTTP(rr, req)

    if rr.Code != http.StatusOK {
        t.Errorf("Expected status code %d, got %d", http.StatusOK, rr.Code)
    }

    var resp APIResponse
    json.Unmarshal(rr.Body.Bytes(), &resp)

    if !resp.Success {
        t.Error("Expected success response, got false")
    }

    wallet, ok := resp.Data.(map[string]interface{})
    if !ok {
        t.Error("Expected wallet data in response")
    }

    if wallet["address"] != strings.ToLower(addr) {
        t.Errorf("Expected wallet address %s, got %s", strings.ToLower(addr), wallet["address"])
    }
}

func TestHandleGetMetrics(t *testing.T) {
    store := NewWalletStore()
    router := mux.NewRouter()
    router.HandleFunc("/metrics", store.HandleGetMetrics).Methods("GET")

    req, _ := http.NewRequest("GET", "/metrics", nil)
    rr := httptest.NewRecorder()

    router.ServeHTTP(rr, req)

    if rr.Code != http.StatusOK {
        t.Errorf("Expected status code %d, got %d", http.StatusOK, rr.Code)
    }

    var resp APIResponse
    json.Unmarshal(rr.Body.Bytes(), &resp)

    if !resp.Success {
        t.Error("Expected success response, got false")
    }

    metrics, ok := resp.Data.(map[string]interface{})
    if !ok {
        t.Error("Expected metrics data in response")
    }

    if metrics["total_requests"] != float64(0) {
        t.Errorf("Expected total requests 0, got %f", metrics["total_requests"])
    }

    if metrics["total_transfers"] != float64(0) {
        t.Errorf("Expected total transfers 0, got %f", metrics["total_transfers"])
    }
}
