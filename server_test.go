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

func TestTransferNegativeAmount(t *testing.T) {
    store := NewWalletStore()
    from := "0x71C7656EC7ab88b098defB751B7401B5f6d8976F"
    to := "0xF39Fd6e51aad88F6F4ce6aB8827279cffFb92266"
    token := "OPUS"
    amount := -10.0

    _, err := store.Transfer(TransferRequest{From: from, To: to, Token: token, Amount: amount})
    if err == nil {
        t.Error("Expected error for negative amount, got nil")
    }
}

func TestGetWallet(t *testing.T) {
    store := NewWalletStore()
    addr := "0x71C7656EC7ab88b098defB751B7401B5f6d8976F"

    wallet, exists := store.GetWallet(addr)
    if !exists {
        t.Error("Expected wallet to exist, got nil")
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

func TestAddToMempool(t *testing.T) {
    store := NewWalletStore()
    tx := &RelayedTx{
        TxHash:    "0x1234567890123456789012345678901234567890",
        From:      "0x71C7656EC7ab88b098defB751B7401B5f6d8976F",
        To:        "0xF39Fd6e51aad88F6F4ce6aB8827279cffFb92266",
        Token:     "OPUS",
        Amount:    10.0,
        Status:    StatusPending,
        Timestamp: time.Now(),
    }

    store.addToMempool(tx)

    if len(store.mempool) != 1 {
        t.Errorf("Expected mempool size 1, got %d", len(store.mempool))
    }

    if store.metrics.MempoolSize != 1 {
        t.Errorf("Expected mempool size metric 1, got %d", store.metrics.MempoolSize)
    }
}

func TestProcessMempool(t *testing.T) {
    store := NewWalletStore()
    tx := &RelayedTx{
        TxHash:    "0x1234567890123456789012345678901234567890",
        From:      "0x71C7656EC7ab88b098defB751B7401B5f6d8976F",
        To:        "0xF39Fd6e51aad88F6F4ce6aB8827279cffFb92266",
        Token:     "OPUS",
        Amount:    10.0,
        Status:    StatusPending,
        Timestamp: time.Now(),
    }

    store.addToMempool(tx)

    // Wait for the mempool to be processed
    time.Sleep(1 * time.Second)

    if len(store.mempool) != 0 {
        t.Errorf("Expected mempool size 0, got %d", len(store.mempool))
    }

    if store.metrics.MempoolSize != 0 {
        t.Errorf("Expected mempool size metric 0, got %d", store.metrics.MempoolSize)
    }
}

func TestUpdateUptime(t *testing.T) {
    store := NewWalletStore()

    // Wait for the uptime to be updated
    time.Sleep(1 * time.Second)

    if store.metrics.UptimeSeconds == 0 {
        t.Error("Expected uptime to be updated, got 0")
    }
}

func TestBroadcastWS(t *testing.T) {
    store := NewWalletStore()
    msg := WebSocketMessage{
        Type:      "test",
        Payload:   "test payload",
        Timestamp: time.Now(),
    }

    // Create a test server
    ts := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
        conn, err := upgrader.Upgrade(w, r, nil)
        if err != nil {
            t.Fatalf("Failed to upgrade connection: %v", err)
        }
        defer conn.Close()

        store.wsMu.Lock()
        store.wsClients[conn] = true
        store.wsMu.Unlock()

        // Read the message
        _, p, err := conn.ReadMessage()
        if err != nil {
            t.Fatalf("Failed to read message: %v", err)
        }

        var receivedMsg WebSocketMessage
        if err := json.Unmarshal(p, &receivedMsg); err != nil {
            t.Fatalf("Failed to unmarshal message: %v", err)
        }

        if receivedMsg.Type != msg.Type {
            t.Errorf("Expected message type %s, got %s", msg.Type, receivedMsg.Type)
        }

        if receivedMsg.Payload != msg.Payload {
            t.Errorf("Expected message payload %s, got %s", msg.Payload, receivedMsg.Payload)
        }
    }))
    defer ts.Close()

    // Connect to the test server
    u := "ws" + strings.TrimPrefix(ts.URL, "http")
    conn, _, err := websocket.DefaultDialer.Dial(u, nil)
    if err != nil {
        t.Fatalf("Failed to connect to test server: %v", err)
    }
    defer conn.Close()

    // Broadcast the message
    store.broadcastWS(msg)

    // Wait for the message to be received
    time.Sleep(1 * time.Second)
}
