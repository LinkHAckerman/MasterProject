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
    nonce := uint64(0)
    signature := "test_signature"

    tx, err := store.RelayTx(RelayTxRequest{From: from, To: to, Token: token, Amount: amount, Fee: fee, Nonce: nonce, Signature: signature})
    if err != nil {
        t.Fatalf("RelayTx failed: %v", err)
    }

    if tx.Status != StatusRelayed {
        t.Errorf("Expected transaction status RELAYED, got %s", tx.Status)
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

func TestGetTxHistoryNonExistentWallet(t *testing.T) {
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
}

func TestGetBlockNonExistent(t *testing.T) {
    store := NewWalletStore()
    blockNumber := uint64(1000001)

    _, exists := store.GetBlock(blockNumber)
    if exists {
        t.Error("Expected block to not exist, got true")
    }
}

func TestGetTx(t *testing.T) {
    store := NewWalletStore()
    txHash := "test_tx_hash"

    tx, exists := store.GetTx(txHash)
    if exists {
        t.Error("Expected transaction to not exist, got true")
    }
}

func TestGetTxNonExistent(t *testing.T) {
    store := NewWalletStore()
    txHash := "test_tx_hash"

    _, exists := store.GetTx(txHash)
    if exists {
        t.Error("Expected transaction to not exist, got true")
    }
}

func TestCreateWalletHandler(t *testing.T) {
    store := NewWalletStore()
    router := mux.NewRouter()
    router.HandleFunc("/wallets", store.CreateWalletHandler).Methods("POST")

    addr := "0x1234567890123456789012345678901234567890"
    reqBody := fmt.Sprintf("{\"address\": \"%s\"}", addr)
    req := httptest.NewRequest("POST", "/wallets", strings.NewReader(reqBody))
    req.Header.Set("Content-Type", "application/json")
    w := httptest.NewRecorder()

    router.ServeHTTP(w, req)

    if w.Code != http.StatusOK {
        t.Errorf("Expected status code %d, got %d", http.StatusOK, w.Code)
    }

    var response APIResponse
    if err := json.Unmarshal(w.Body.Bytes(), &response); err != nil {
        t.Fatalf("Failed to unmarshal response: %v", err)
    }

    if !response.Success {
        t.Error("Expected success response, got false")
    }

    wallet, ok := response.Data.(map[string]interface{})
    if !ok {
        t.Fatal("Expected wallet data in response")
    }

    if wallet["address"].(string) != strings.ToLower(addr) {
        t.Errorf("Expected wallet address %s, got %s", strings.ToLower(addr), wallet["address"].(string))
    }
}

func TestCreateWalletHandlerInvalidAddress(t *testing.T) {
    store := NewWalletStore()
    router := mux.NewRouter()
    router.HandleFunc("/wallets", store.CreateWalletHandler).Methods("POST")

    addr := "invalid_address"
    reqBody := fmt.Sprintf("{\"address\": \"%s\"}", addr)
    req := httptest.NewRequest("POST", "/wallets", strings.NewReader(reqBody))
    req.Header.Set("Content-Type", "application/json")
    w := httptest.NewRecorder()

    router.ServeHTTP(w, req)

    if w.Code != http.StatusBadRequest {
        t.Errorf("Expected status code %d, got %d", http.StatusBadRequest, w.Code)
    }

    var response APIResponse
    if err := json.Unmarshal(w.Body.Bytes(), &response); err != nil {
        t.Fatalf("Failed to unmarshal response: %v", err)
    }

    if response.Success {
        t.Error("Expected failure response, got true")
    }

    if response.Error == "" {
        t.Error("Expected error message in response")
    }
}

func TestTransferHandler(t *testing.T) {
    store := NewWalletStore()
    router := mux.NewRouter()
    router.HandleFunc("/transfers", store.TransferHandler).Methods("POST")

    from := "0x71C7656EC7ab88b098defB751B7401B5f6d8976F"
    to := "0xF39Fd6e51aad88F6F4ce6aB8827279cffFb92266"
    token := "OPUS"
    amount := 10.0
    reqBody := fmt.Sprintf("{\"from\": \"%s\", \"to\": \"%s\", \"token\": \"%s\", \"amount\": %f}", from, to, token, amount)
    req := httptest.NewRequest("POST", "/transfers", strings.NewReader(reqBody))
    req.Header.Set("Content-Type", "application/json")
    w := httptest.NewRecorder()

    router.ServeHTTP(w, req)

    if w.Code != http.StatusOK {
        t.Errorf("Expected status code %d, got %d", http.StatusOK, w.Code)
    }

    var response APIResponse
    if err := json.Unmarshal(w.Body.Bytes(), &response); err != nil {
        t.Fatalf("Failed to unmarshal response: %v", err)
    }

    if !response.Success {
        t.Error("Expected success response, got false")
    }

    tx, ok := response.Data.(map[string]interface{})
    if !ok {
        t.Fatal("Expected transaction data in response")
    }

    if tx["status"].(string) != string(StatusPending) {
        t.Errorf("Expected transaction status %s, got %s", StatusPending, tx["status"].(string))
    }

    if tx["amount"].(float64) != amount {
        t.Errorf("Expected transaction amount %f, got %f", amount, tx["amount"].(float64))
    }
}

func TestTransferHandlerInsufficientBalance(t *testing.T) {
    store := NewWalletStore()
    router := mux.NewRouter()
    router.HandleFunc("/transfers", store.TransferHandler).Methods("POST")

    from := "0x71C7656EC7ab88b098defB751B7401B5f6d8976F"
    to := "0xF39Fd6e51aad88F6F4ce6aB8827279cffFb92266"
    token := "OPUS"
    amount := 100000.0
    reqBody := fmt.Sprintf("{\"from\": \"%s\", \"to\": \"%s\", \"token\": \"%s\", \"amount\": %f}", from, to, token, amount)
    req := httptest.NewRequest("POST", "/transfers", strings.NewReader(reqBody))
    req.Header.Set("Content-Type", "application/json")
    w := httptest.NewRecorder()

    router.ServeHTTP(w, req)

    if w.Code != http.StatusBadRequest {
        t.Errorf("Expected status code %d, got %d", http.StatusBadRequest, w.Code)
    }

    var response APIResponse
    if err := json.Unmarshal(w.Body.Bytes(), &response); err != nil {
        t.Fatalf("Failed to unmarshal response: %v", err)
    }

    if response.Success {
        t.Error("Expected failure response, got true")
    }

    if response.Error == "" {
        t.Error("Expected error message in response")
    }
}

func TestRelayTxHandler(t *testing.T) {
    store := NewWalletStore()
    router := mux.NewRouter()
    router.HandleFunc("/relay", store.RelayTxHandler).Methods("POST")

    from := "0x71C7656EC7ab88b098defB751B7401B5f6d8976F"
    to := "0xF39Fd6e51aad88F6F4ce6aB8827279cffFb92266"
    token := "OPUS"
    amount := 10.0
    fee := 0.1
    nonce := uint64(0)
    signature := "test_signature"
    reqBody := fmt.Sprintf("{\"from\": \"%s\", \"to\": \"%s\", \"token\": \"%s\", \"amount\": %f, \"fee\": %f, \"nonce\": %d, \"signature\": \"%s\"}", from, to, token, amount, fee, nonce, signature)
    req := httptest.NewRequest("POST", "/relay", strings.NewReader(reqBody))
    req.Header.Set("Content-Type", "application/json")
    w := httptest.NewRecorder()

    router.ServeHTTP(w, req)

    if w.Code != http.StatusOK {
        t.Errorf("Expected status code %d, got %d", http.StatusOK, w.Code)
    }

    var response APIResponse
    if err := json.Unmarshal(w.Body.Bytes(), &response); err != nil {
        t.Fatalf("Failed to unmarshal response: %v", err)
    }

    if !response.Success {
        t.Error("Expected success response, got false")
    }

    tx, ok := response.Data.(map[string]interface{})
    if !ok {
        t.Fatal("Expected transaction data in response")
    }

    if tx["status"].(string) != string(StatusRelayed) {
        t.Errorf("Expected transaction status %s, got %s", StatusRelayed, tx["status"].(string))
    }

    if tx["amount"].(float64) != amount {
        t.Errorf("Expected transaction amount %f, got %f", amount, tx["amount"].(float64))
    }

    if tx["fee"].(float64) != fee {
        t.Errorf("Expected transaction fee %f, got %f", fee, tx["fee"].(float64))
    }
}

func TestRelayTxHandlerInvalidNonce(t *testing.T) {
    store := NewWalletStore()
    router := mux.NewRouter()
    router.HandleFunc("/relay", store.RelayTxHandler).Methods("POST")

    from := "0x71C7656EC7ab88b098defB751B7401B5f6d8976F"
    to := "0xF39Fd6e51aad88F6F4ce6aB8827279cffFb92266"
    token := "OPUS"
    amount := 10.0
    fee := 0.1
    nonce := uint64(100)
    signature := "test_signature"
    reqBody := fmt.Sprintf("{\"from\": \"%s\", \"to\": \"%s\", \"token\": \"%s\", \"amount\": %f, \"fee\": %f, \"nonce\": %d, \"signature\": \"%s\"}", from, to, token, amount, fee, nonce, signature)
    req := httptest.NewRequest("POST", "/relay", strings.NewReader(reqBody))
    req.Header.Set("Content-Type", "application/json")
    w := httptest.NewRecorder()

    router.ServeHTTP(w, req)

    if w.Code != http.StatusBadRequest {
        t.Errorf("Expected status code %d, got %d", http.StatusBadRequest, w.Code)
    }

    var response APIResponse
    if err := json.Unmarshal(w.Body.Bytes(), &response); err != nil {
        t.Fatalf("Failed to unmarshal response: %v", err)
    }

    if response.Success {
        t.Error("Expected failure response, got true")
    }

    if response.Error == "" {
        t.Error("Expected error message in response")
    }
}

func TestGetWalletHandler(t *testing.T) {
    store := NewWalletStore()
    router := mux.NewRouter()
    router.HandleFunc("/wallets/{address}", store.GetWalletHandler).Methods("GET")

    addr := "0x71C7656EC7ab88b098defB751B7401B5f6d8976F"
    req := httptest.NewRequest("GET", fmt.Sprintf("/wallets/%s", addr), nil)
    w := httptest.NewRecorder()

    router.ServeHTTP(w, req)

    if w.Code != http.StatusOK {
        t.Errorf("Expected status code %d, got %d", http.StatusOK, w.Code)
    }

    var response APIResponse
    if err := json.Unmarshal(w.Body.Bytes(), &response); err != nil {
        t.Fatalf("Failed to unmarshal response: %v", err)
    }

    if !response.Success {
        t.Error("Expected success response, got false")
    }

    wallet, ok := response.Data.(map[string]interface{})
    if !ok {
        t.Fatal("Expected wallet data in response")
    }

    if wallet["address"].(string) != strings.ToLower(addr) {
        t.Errorf("Expected wallet address %s, got %s", strings.ToLower(addr), wallet["address"].(string))
    }
}

func TestGetWalletHandlerNonExistent(t *testing.T) {
    store := NewWalletStore()
    router := mux.NewRouter()
    router.HandleFunc("/wallets/{address}", store.GetWalletHandler).Methods("GET")

    addr := "0x1234567890123456789012345678901234567890"
    req := httptest.NewRequest("GET", fmt.Sprintf("/wallets/%s", addr), nil)
    w := httptest.NewRecorder()

    router.ServeHTTP(w, req)

    if w.Code != http.StatusNotFound {
        t.Errorf("Expected status code %d, got %d", http.StatusNotFound, w.Code)
    }

    var response APIResponse
    if err := json.Unmarshal(w.Body.Bytes(), &response); err != nil {
        t.Fatalf("Failed to unmarshal response: %v", err)
    }

    if response.Success {
        t.Error("Expected failure response, got true")
    }

    if response.Error == "" {
        t.Error("Expected error message in response")
    }
}

func TestGetMetricsHandler(t *testing.T) {
    store := NewWalletStore()
    router := mux.NewRouter()
    router.HandleFunc("/metrics", store.GetMetricsHandler).Methods("GET")

    req := httptest.NewRequest("GET", "/metrics", nil)
    w := httptest.NewRecorder()

    router.ServeHTTP(w, req)

    if w.Code != http.StatusOK {
        t.Errorf("Expected status code %d, got %d", http.StatusOK, w.Code)
    }

    var response APIResponse
    if err := json.Unmarshal(w.Body.Bytes(), &response); err != nil {
        t.Fatalf("Failed to unmarshal response: %v", err)
    }

    if !response.Success {
        t.Error("Expected success response, got false")
    }

    metrics, ok := response.Data.(map[string]interface{})
    if !ok {
        t.Fatal("Expected metrics data in response")
    }

    if metrics["active_wallets"].(float64) != 3 {
        t.Errorf("Expected 3 active wallets, got %f", metrics["active_wallets"].(float64))
    }
}

func TestGetTxHistoryHandler(t *testing.T) {
    store := NewWalletStore()
    router := mux.NewRouter()
    router.HandleFunc("/wallets/{address}/transactions", store.GetTxHistoryHandler).Methods("GET")

    addr := "0x71C7656EC7ab88b098defB751B7401B5f6d8976F"
    req := httptest.NewRequest("GET", fmt.Sprintf("/wallets/%s/transactions", addr), nil)
    w := httptest.NewRecorder()

    router.ServeHTTP(w, req)

    if w.Code != http.StatusOK {
        t.Errorf("Expected status code %d, got %d", http.StatusOK, w.Code)
    }

    var response APIResponse
    if err := json.Unmarshal(w.Body.Bytes(), &response); err != nil {
        t.Fatalf("Failed to unmarshal response: %v", err)
    }

    if !response.Success {
        t.Error("Expected success response, got false")
    }

    txHistory, ok := response.Data.([]interface{})
    if !ok {
        t.Fatal("Expected transaction history data in response")
    }

    if len(txHistory) != 0 {
        t.Errorf("Expected 0 transactions, got %d", len(txHistory))
    }
}

func TestGetTxHistoryHandlerNonExistentWallet(t *testing.T) {
    store := NewWalletStore()
    router := mux.NewRouter()
    router.HandleFunc("/wallets/{address}/transactions", store.GetTxHistoryHandler).Methods("GET")

    addr := "0x1234567890123456789012345678901234567890"
    req := httptest.NewRequest("GET", fmt.Sprintf("/wallets/%s/transactions", addr), nil)
    w := httptest.NewRecorder()

    router.ServeHTTP(w, req)

    if w.Code != http.StatusNotFound {
        t.Errorf("Expected status code %d, got %d", http.StatusNotFound, w.Code)
    }

    var response APIResponse
    if err := json.Unmarshal(w.Body.Bytes(), &response); err != nil {
        t.Fatalf("Failed to unmarshal response: %v", err)
    }

    if response.Success {
        t.Error("Expected failure response, got true")
    }

    if response.Error == "" {
        t.Error("Expected error message in response")
    }
}

func TestGetMempoolHandler(t *testing.T) {
    store := NewWalletStore()
    router := mux.NewRouter()
    router.HandleFunc("/mempool", store.GetMempoolHandler).Methods("GET")

    req := httptest.NewRequest("GET", "/mempool", nil)
    w := httptest.NewRecorder()

    router.ServeHTTP(w, req)

    if w.Code != http.StatusOK {
        t.Errorf("Expected status code %d, got %d", http.StatusOK, w.Code)
    }

    var response APIResponse
    if err := json.Unmarshal(w.Body.Bytes(), &response); err != nil {
        t.Fatalf("Failed to unmarshal response: %v", err)
    }

    if !response.Success {
        t.Error("Expected success response, got false")
    }

    mempool, ok := response.Data.([]interface{})
    if !ok {
        t.Fatal("Expected mempool data in response")
    }

    if len(mempool) != 0 {
        t.Errorf("Expected 0 transactions in mempool, got %d", len(mempool))
    }
}

func TestGetBlocksHandler(t *testing.T) {
    store := NewWalletStore()
    router := mux.NewRouter()
    router.HandleFunc("/blocks", store.GetBlocksHandler).Methods("GET")

    req := httptest.NewRequest("GET", "/blocks", nil)
    w := httptest.NewRecorder()

    router.ServeHTTP(w, req)

    if w.Code != http.StatusOK {
        t.Errorf("Expected status code %d, got %d", http.StatusOK, w.Code)
    }

    var response APIResponse
    if err := json.Unmarshal(w.Body.Bytes(), &response); err != nil {
        t.Fatalf("Failed to unmarshal response: %v", err)
    }

    if !response.Success {
        t.Error("Expected success response, got false")
    }

    blocks, ok := response.Data.([]interface{})
    if !ok {
        t.Fatal("Expected blocks data in response")
    }

    if len(blocks) != 0 {
        t.Errorf("Expected 0 blocks, got %d", len(blocks))
    }
}

func TestGetBlockHandler(t *testing.T) {
    store := NewWalletStore()
    router := mux.NewRouter()
    router.HandleFunc("/blocks/{blockNumber}", store.GetBlockHandler).Methods("GET")

    blockNumber := uint64(1000000)
    req := httptest.NewRequest("GET", fmt.Sprintf("/blocks/%d", blockNumber), nil)
    w := httptest.NewRecorder()

    router.ServeHTTP(w, req)

    if w.Code != http.StatusNotFound {
        t.Errorf("Expected status code %d, got %d", http.StatusNotFound, w.Code)
    }

    var response APIResponse
    if err := json.Unmarshal(w.Body.Bytes(), &response); err != nil {
        t.Fatalf("Failed to unmarshal response: %v", err)
    }

    if response.Success {
        t.Error("Expected failure response, got true")
    }

    if response.Error == "" {
        t.Error("Expected error message in response")
    }
}

func TestGetTxHandler(t *testing.T) {
    store := NewWalletStore()
    router := mux.NewRouter()
    router.HandleFunc("/transactions/{txHash}", store.GetTxHandler).Methods("GET")

    txHash := "test_tx_hash"
    req := httptest.NewRequest("GET", fmt.Sprintf("/transactions/%s", txHash), nil)
    w := httptest.NewRecorder()

    router.ServeHTTP(w, req)

    if w.Code != http.StatusNotFound {
        t.Errorf("Expected status code %d, got %d", http.StatusNotFound, w.Code)
    }

    var response APIResponse
    if err := json.Unmarshal(w.Body.Bytes(), &response); err != nil {
        t.Fatalf("Failed to unmarshal response: %v", err)
    }

    if response.Success {
        t.Error("Expected failure response, got true")
    }

    if response.Error == "" {
        t.Error("Expected error message in response")
    }
}
