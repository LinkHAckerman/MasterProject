package main

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"log"
	"net/http"
	"os"
	"os/signal"
	"regexp"
	"strings"
	"sync"
	"sync/atomic"
	"syscall"
	"time"

	"github.com/gorilla/mux"
	"github.com/gorilla/websocket"
	"golang.org/x/time/rate"
)

// ------------------------------------------------------------
// Types & Constants
// ------------------------------------------------------------

type TransactionStatus string

const (
	StatusPending   TransactionStatus = "PENDING"
	StatusRelayed   TransactionStatus = "RELAYED"
	StatusConfirmed TransactionStatus = "CONFIRMED"
	StatusFailed    TransactionStatus = "FAILED"
)

var SupportedTokens = []string{"OPUS", "ETH", "BTC", "SOL", "USDC"}

var addressRegex = regexp.MustCompile(`^0x[a-fA-F0-9]{40}$`)

var upgrader = websocket.Upgrader{
	CheckOrigin: func(r *http.Request) bool { return true },
	ReadBufferSize:  1024,
	WriteBufferSize: 1024,
}

// RelayedTx models an on-chain or meta-transaction handled by the relay microservice.
type RelayedTx struct {
	TxHash    string            `json:"tx_hash"`
	From      string            `json:"from"`
	To        string            `json:"to"`
	Token     string            `json:"token"`
	Amount    float64           `json:"amount"`
	Fee       float64           `json:"fee,omitempty"`
	Nonce     uint64            `json:"nonce"`
	Signature string            `json:"signature,omitempty"`
	Status    TransactionStatus `json:"status"`
	Timestamp time.Time         `json:"timestamp"`
	BlockNum  uint64            `json:"block_number,omitempty"`
	ErrorMsg  string            `json:"error_msg,omitempty"`
}

// Wallet models a Web3 account holding multiple token assets with nonce tracking.
type Wallet struct {
	Address   string             `json:"address"`
	Balance   map[string]float64 `json:"balance"`
	Nonce     uint64             `json:"nonce"`
	CreatedAt time.Time          `json:"created_at"`
	UpdatedAt time.Time          `json:"updated_at"`
}

// Metrics tracks real-time telemetry of the microservice.
type Metrics struct {
	TotalRequests   uint64 `json:"total_requests"`
	TotalTransfers  uint64 `json:"total_transfers"`
	TotalRelayed    uint64 `json:"total_relayed"`
	FailedTransfers uint64 `json:"failed_transfers"`
	ActiveWallets   uint64 `json:"active_wallets"`
	MempoolSize     uint64 `json:"mempool_size"`
	UptimeSeconds   uint64 `json:"uptime_seconds"`
}

// WebSocketMessage represents a real-time update pushed to clients.
type WebSocketMessage struct {
	Type      string      `json:"type"`
	Payload   interface{} `json:"payload"`
	Timestamp time.Time   `json:"timestamp"`
}

// APIResponse standardized response envelope.
type APIResponse struct {
	Success bool        `json:"success"`
	Data    interface{} `json:"data,omitempty"`
	Error   string      `json:"error,omitempty"`
}

// CreateWalletRequest request payload for creating a wallet.
type CreateWalletRequest struct {
	Address string `json:"address"`
}

// TransferRequest request payload for standard transfer.
type TransferRequest struct {
	From   string  `json:"from"`
	To     string  `json:"to"`
	Token  string  `json:"token"`
	Amount float64 `json:"amount"`
}

// RelayTxRequest payload for meta-transactions.
type RelayTxRequest struct {
	From      string  `json:"from"`
	To        string  `json:"to"`
	Token     string  `json:"token"`
	Amount    float64 `json:"amount"`
	Fee       float64 `json:"fee"`
	Nonce     uint64  `json:"nonce"`
	Signature string  `json:"signature"`
}

// BlockInfo metadata about a mined block.
type BlockInfo struct {
	BlockNumber uint64       `json:"block_number"`
	BlockHash   string       `json:"block_hash"`
	TxCount     int          `json:"tx_count"`
	Timestamp   time.Time    `json:"timestamp"`
	Txs         []*RelayedTx `json:"transactions"`
}

// WalletStore handles concurrent wallet storage, transaction indexing, and mempool relaying.
type WalletStore struct {
	mu           sync.RWMutex
	wallets      map[string]*Wallet
	txHistory    map[string][]*RelayedTx
	allTxs       map[string]*RelayedTx
	mempool      []*RelayedTx
	blocks       []*BlockInfo
	metrics      Metrics
	startTime    time.Time
	currentBlock uint64
	wsClients    map[*websocket.Conn]bool
	wsMu         sync.Mutex
	limiter      *rate.Limiter
}

// ------------------------------------------------------------
// Store Construction & Helpers
// ------------------------------------------------------------

func NewWalletStore() *WalletStore {
	store := &WalletStore{
		wallets:      make(map[string]*Wallet),
		txHistory:    make(map[string][]*RelayedTx),
		allTxs:       make(map[string]*RelayedTx),
		mempool:      make([]*RelayedTx, 0),
		blocks:       make([]*BlockInfo, 0),
		startTime:    time.Now(),
		currentBlock: 1000000,
		wsClients:    make(map[*websocket.Conn]bool),
		limiter:      rate.NewLimiter(rate.Every(time.Second/100), 200),
	}
	store.seedDemoData()
	go store.processMempool()
	go store.updateUptime()
	return store
}

func (s *WalletStore) seedDemoData() {
	demoAddrs := []string{
		"0x71C7656EC7ab88b098defB751B7401B5f6d8976F",
		"0xF39Fd6e51aad88F6F4ce6aB8827279cffFb92266",
		"0x70997970C51812dc3A010C7d01b50e0d17dc79C8",
	}
	for i, addr := range demoAddrs {
		w := &Wallet{
			Address: strings.ToLower(addr),
			Balance: map[string]float64{
				"OPUS": float64(10000 * (i + 1)),
				"ETH":  float64(50 * (i + 1)),
				"BTC":  float64(2.5 * (i + 1)),
				"SOL":  float64(250 * (i + 1)),
				"USDC": float64(50000 * (i + 1)),
			},
			Nonce:     uint64(i * 5),
			CreatedAt: time.Now().Add(-24 * time.Hour * time.Duration(i+1)),
			UpdatedAt: time.Now(),
		}
		s.wallets[w.Address] = w
		s.txHistory[w.Address] = make([]*RelayedTx, 0)
	}
	s.metrics.ActiveWallets = uint64(len(s.wallets))
}

func isValidAddress(addr string) bool {
	return addressRegex.MatchString(addr)
}

func isSupportedToken(token string) bool {
	for _, t := range SupportedTokens {
		if strings.EqualFold(t, token) {
			return true
		}
	}
	return false
}

func computeHash(data string) string {
	h := sha256.Sum256([]byte(data))
	return "0x" + hex.EncodeToString(h[:])
}

// ------------------------------------------------------------
// Wallet & Transaction Methods
// ------------------------------------------------------------

func (s *WalletStore) GetOrCreateWallet(addr string) (*Wallet, error) {
	norm := strings.ToLower(addr)
	if !isValidAddress(norm) {
		return nil, fmt.Errorf("invalid Ethereum address format")
	}

	s.mu.Lock()
	defer s.mu.Unlock()

	if w, exists := s.wallets[norm]; exists {
		return w, nil
	}

	w := &Wallet{
		Address:   norm,
		Balance:   map[string]float64{"OPUS": 100.0, "ETH": 1.0, "BTC": 0.0, "SOL": 0.0, "USDC": 500.0},
		Nonce:     0,
		CreatedAt: time.Now(),
		UpdatedAt: time.Now(),
	}
	s.wallets[norm] = w
	s.txHistory[norm] = make([]*RelayedTx, 0)
	s.metrics.ActiveWallets = uint64(len(s.wallets))
	return w, nil
}

func (s *WalletStore) GetWallet(addr string) (*Wallet, bool) {
	norm := strings.ToLower(addr)
	s.mu.RLock()
	defer s.mu.RUnlock()
	w, ok := s.wallets[norm]
	return w, ok
}

func (s *WalletStore) addToMempool(tx *RelayedTx) {
	s.mu.Lock()
	s.mempool = append(s.mempool, tx)
	s.metrics.MempoolSize = uint64(len(s.mempool))
	s.mu.Unlock()
	s.broadcastWS(WebSocketMessage{Type: "mempool_update", Payload: tx, Timestamp: time.Now()})
}

func (s *WalletStore) Transfer(req TransferRequest) (*RelayedTx, error) {
	from := strings.ToLower(req.From)
	to := strings.ToLower(req.To)
	token := strings.ToUpper(req.Token)

	if !isValidAddress(from) || !isValidAddress(to) {
		atomic.AddUint64(&s.metrics.FailedTransfers, 1)
		return nil, fmt.Errorf("invalid sender or recipient address")
	}
	if !isSupportedToken(token) {
		atomic.AddUint64(&s.metrics.FailedTransfers, 1)
		return nil, fmt.Errorf("unsupported token symbol: %s", token)
	}
	if req.Amount <= 0 {
		atomic.AddUint64(&s.metrics.FailedTransfers, 1)
		return nil, fmt.Errorf("transfer amount must be positive")
	}

	s.mu.Lock()
	defer s.mu.Unlock()

	sender, ok := s.wallets[from]
	if !ok {
		atomic.AddUint64(&s.metrics.FailedTransfers, 1)
		return nil, fmt.Errorf("sender wallet does not exist")
	}
	if sender.Balance[token] < req.Amount {
		atomic.AddUint64(&s.metrics.FailedTransfers, 1)
		return nil, fmt.Errorf("insufficient balance for %s: have %f, want %f", token, sender.Balance[token], req.Amount)
	}

	recipient, exists := s.wallets[to]
	if !exists {
		recipient = &Wallet{
			Address:   to,
			Balance:   map[string]float64{"OPUS": 0.0, "ETH": 0.0, "BTC": 0.0, "SOL": 0.0, "USDC": 0.0},
			Nonce:     0,
			CreatedAt: time.Now(),
			UpdatedAt: time.Now(),
		}
		s.wallets[to] = recipient
		s.txHistory[to] = make([]*RelayedTx, 0)
		s.metrics.ActiveWallets = uint64(len(s.wallets))
	}

	sender.Balance[token] -= req.Amount
	sender.Nonce++
	sender.UpdatedAt = time.Now()

	recipient.Balance[token] += req.Amount
	recipient.UpdatedAt = time.Now()

	txHash := computeHash(fmt.Sprintf("%s:%s:%s:%f:%d:%d", from, to, token, req.Amount, sender.Nonce, time.Now().UnixNano()))
	tx := &RelayedTx{
		TxHash:    txHash,
		From:      from,
		To:        to,
		Token:     token,
		Amount:    req.Amount,
		Fee:       0.001,
		Nonce:     sender.Nonce,
		Status:    StatusPending,
		Timestamp: time.Now(),
	}

	s.txHistory[from] = append(s.txHistory[from], tx)
	s.txHistory[to] = append(s.txHistory[to], tx)
	s.allTxs[txHash] = tx
	s.mempool = append(s.mempool, tx)
	s.metrics.MempoolSize = uint64(len(s.mempool))
	s.metrics.TotalTransfers++

	go s.broadcastWS(WebSocketMessage{Type: "new_transfer", Payload: tx, Timestamp: time.Now()})
	return tx, nil
}

func (s *WalletStore) RelayMetaTx(req RelayTxRequest) (*RelayedTx, error) {
	from := strings.ToLower(req.From)
	to := strings.ToLower(req.To)
	token := strings.ToUpper(req.Token)

	if !isValidAddress(from) || !isValidAddress(to) {
		atomic.AddUint64(&s.metrics.FailedTransfers, 1)
		return nil, fmt.Errorf("invalid sender or recipient address")
	}
	if !isSupportedToken(token) {
		atomic.AddUint64(&s.metrics.FailedTransfers, 1)
		return nil, fmt.Errorf("unsupported token symbol: %s", token)
	}
	if req.Amount <= 0 {
		atomic.AddUint64(&s.metrics.FailedTransfers, 1)
		return nil, fmt.Errorf("transfer amount must be positive")
	}
	if strings.TrimSpace(req.Signature) == "" {
		atomic.AddUint64(&s.metrics.FailedTransfers, 1)
		return nil, fmt.Errorf("meta-transaction requires a valid cryptographic signature")
	}

	s.mu.Lock()
	defer s.mu.Unlock()

	sender, ok := s.wallets[from]
	if !ok {
		atomic.AddUint64(&s.metrics.FailedTransfers, 1)
		return nil, fmt.Errorf("sender wallet does not exist")
	}
	if req.Nonce != sender.Nonce+1 {
		atomic.AddUint64(&s.metrics.FailedTransfers, 1)
		return nil, fmt.Errorf("invalid nonce: expected %d, got %d", sender.Nonce+1, req.Nonce)
	}
	totalRequired := req.Amount + req.Fee
	if sender.Balance[token] < totalRequired {
		atomic.AddUint64(&s.metrics.FailedTransfers, 1)
		return nil, fmt.Errorf("insufficient balance for amount + fee: have %f, want %f", sender.Balance[token], totalRequired)
	}

	recipient, exists := s.wallets[to]
	if !exists {
		recipient = &Wallet{
			Address:   to,
			Balance:   map[string]float64{"OPUS": 0.0, "ETH": 0.0, "BTC": 0.0, "SOL": 0.0, "USDC": 0.0},
			Nonce:     0,
			CreatedAt: time.Now(),
			UpdatedAt: time.Now(),
		}
		s.wallets[to] = recipient
		s.txHistory[to] = make([]*RelayedTx, 0)
		s.metrics.ActiveWallets = uint64(len(s.wallets))
	}

	sender.Balance[token] -= totalRequired
	sender.Nonce = req.Nonce
	sender.UpdatedAt = time.Now()

	recipient.Balance[token] += req.Amount
	recipient.UpdatedAt = time.Now()

	txHash := computeHash(fmt.Sprintf("meta:%s:%s:%s:%f:%f:%d:%s", from, to, token, req.Amount, req.Fee, req.Nonce, req.Signature))
	tx := &RelayedTx{
		TxHash:    txHash,
		From:      from,
		To:        to,
		Token:     token,
		Amount:    req.Amount,
		Fee:       req.Fee,
		Nonce:     req.Nonce,
		Signature: req.Signature,
		Status:    StatusRelayed,
		Timestamp: time.Now(),
	}

	s.txHistory[from] = append(s.txHistory[from], tx)
	s.txHistory[to] = append(s.txHistory[to], tx)
	s.allTxs[txHash] = tx
	s.mempool = append(s.mempool, tx)
	s.metrics.MempoolSize = uint64(len(s.mempool))
	s.metrics.TotalRelayed++

	go s.broadcastWS(WebSocketMessage{Type: "meta_tx_relayed", Payload: tx, Timestamp: time.Now()})
	return tx, nil
}

func (s *WalletStore) processMempool() {
	ticker := time.NewTicker(3 * time.Second)
	defer ticker.Stop()

	for range ticker.C {
		s.mu.Lock()
		if len(s.mempool) == 0 {
			s.mu.Unlock()
			continue
		}

		batchSize := 10
		if len(s.mempool) < batchSize {
			batchSize = len(s.mempool)
		}

		batch := s.mempool[:batchSize]
		s.mempool = s.mempool[batchSize:]
		s.metrics.MempoolSize = uint64(len(s.mempool))

		blockNum := atomic.AddUint64(&s.currentBlock, 1)
		var txConcat strings.Builder
		for _, tx := range batch {
			tx.Status = StatusConfirmed
			tx.BlockNum = blockNum
			txConcat.WriteString(tx.TxHash)
		}

		blockHash := computeHash(fmt.Sprintf("blk:%d:%s:%d", blockNum, txConcat.String(), time.Now().UnixNano()))
		block := &BlockInfo{
			BlockNumber: blockNum,
			BlockHash:   blockHash,
			TxCount:     len(batch),
			Timestamp:   time.Now(),
			Txs:         batch,
		}

		s.blocks = append(s.blocks, block)
		if len(s.blocks) > 100 {
			s.blocks = s.blocks[len(s.blocks)-100:]
		}
		s.mu.Unlock()

		s.broadcastWS(WebSocketMessage{
			Type:      "block_mined",
			Payload:   block,
			Timestamp: time.Now(),
		})
	}
}

func (s *WalletStore) updateUptime() {
	ticker := time.NewTicker(1 * time.Second)
	defer ticker.Stop()
	for range ticker.C {
		s.mu.Lock()
		s.metrics.UptimeSeconds = uint64(time.Since(s.startTime).Seconds())
		s.mu.Unlock()
	}
}

func (s *WalletStore) GetTxHistory(addr string) []*RelayedTx {
	norm := strings.ToLower(addr)
	s.mu.RLock()
	defer s.mu.RUnlock()
	if history, ok := s.txHistory[norm]; ok {
		res := make([]*RelayedTx, len(history))
		copy(res, history)
		return res
	}
	return []*RelayedTx{}
}

func (s *WalletStore) GetTx(txHash string) (*RelayedTx, bool) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	tx, ok := s.allTxs[txHash]
	return tx, ok
}

func (s *WalletStore) GetMempool() []*RelayedTx {
	s.mu.RLock()
	defer s.mu.RUnlock()
	res := make([]*RelayedTx, len(s.mempool))
	copy(res, s.mempool)
	return res
}

func (s *WalletStore) GetBlocks() []*BlockInfo {
	s.mu.RLock()
	defer s.mu.RUnlock()
	res := make([]*BlockInfo, len(s.blocks))
	copy(res, s.blocks)
	return res
}

func (s *WalletStore) GetMetrics() Metrics {
	s.mu.RLock()
	defer s.mu.RUnlock()
	m := s.metrics
	m.ActiveWallets = uint64(len(s.wallets))
	m.MempoolSize = uint64(len(s.mempool))
	m.UptimeSeconds = uint64(time.Since(s.startTime).Seconds())
	return m
}

func (s *WalletStore) broadcastWS(msg WebSocketMessage) {
	s.wsMu.Lock()
	defer s.wsMu.Unlock()
	for conn := range s.wsClients {
		if err := conn.WriteJSON(msg); err != nil {
			conn.Close()
			delete(s.wsClients, conn)
		}
	}
}

// ------------------------------------------------------------
// HTTP Handlers & Router
// ------------------------------------------------------------

func respondJSON(w http.ResponseWriter, status int, data interface{}) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(APIResponse{Success: status >= 200 && status < 300, Data: data})
}

func respondError(w http.ResponseWriter, status int, msg string) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(APIResponse{Success: false, Error: msg})
}

func (s *WalletStore) handleGetWallet(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	addr := vars["address"]
	wallet, ok := s.GetWallet(addr)
	if !ok {
		respondError(w, http.StatusNotFound, fmt.Sprintf("wallet %s not found", addr))
		return
	}
	respondJSON(w, http.StatusOK, wallet)
}

func (s *WalletStore) handleCreateWallet(w http.ResponseWriter, r *http.Request) {
	var req CreateWalletRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		respondError(w, http.StatusBadRequest, "malformed request payload")
		return
	}
	wallet, err := s.GetOrCreateWallet(req.Address)
	if err != nil {
		respondError(w, http.StatusBadRequest, err.Error())
		return
	}
	respondJSON(w, http.StatusCreated, wallet)
}

func (s *WalletStore) handleTransfer(w http.ResponseWriter, r *http.Request) {
	var req TransferRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		respondError(w, http.StatusBadRequest, "malformed request payload")
		return
	}
	tx, err := s.Transfer(req)
	if err != nil {
		respondError(w, http.StatusBadRequest, err.Error())
		return
	}
	respondJSON(w, http.StatusAccepted, tx)
}

func (s *WalletStore) handleRelayTx(w http.ResponseWriter, r *http.Request) {
	var req RelayTxRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		respondError(w, http.StatusBadRequest, "malformed meta-tx payload")
		return
	}
	tx, err := s.RelayMetaTx(req)
	if err != nil {
		respondError(w, http.StatusBadRequest, err.Error())
		return
	}
	respondJSON(w, http.StatusAccepted, tx)
}

func (s *WalletStore) handleGetHistory(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	addr := vars["address"]
	if !isValidAddress(addr) {
		respondError(w, http.StatusBadRequest, "invalid address")
		return
	}
	history := s.GetTxHistory(addr)
	respondJSON(w, http.StatusOK, history)
}

func (s *WalletStore) handleGetTx(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	hash := vars["hash"]
	tx, ok := s.GetTx(hash)
	if !ok {
		respondError(w, http.StatusNotFound, "transaction hash not found")
		return
	}
	respondJSON(w, http.StatusOK, tx)
}

func (s *WalletStore) handleGetMempool(w http.ResponseWriter, r *http.Request) {
	respondJSON(w, http.StatusOK, s.GetMempool())
}

func (s *WalletStore) handleGetBlocks(w http.ResponseWriter, r *http.Request) {
	respondJSON(w, http.StatusOK, s.GetBlocks())
}

func (s *WalletStore) handleGetMetrics(w http.ResponseWriter, r *http.Request) {
	respondJSON(w, http.StatusOK, s.GetMetrics())
}

func (s *WalletStore) handleHealth(w http.ResponseWriter, r *http.Request) {
	respondJSON(w, http.StatusOK, map[string]interface{}{
		"status":    "healthy",
		"service":   "magnum-opus-relay",
		"timestamp": time.Now().UTC(),
	})
}

func (s *WalletStore) handleWebSocket(w http.ResponseWriter, r *http.Request) {
	conn, err := upgrader.Upgrade(w, r, nil)
	if err != nil {
		log.Printf("[WS] Upgrade error: %v", err)
		return
	}

	s.wsMu.Lock()
	s.wsClients[conn] = true
	s.wsMu.Unlock()

	_ = conn.WriteJSON(WebSocketMessage{
		Type:      "connected",
		Payload:   map[string]string{"status": "connected to Magnum Opus Relay node"},
		Timestamp: time.Now(),
	})

	go func() {
		defer func() {
			s.wsMu.Lock()
			delete(s.wsClients, conn)
			s.wsMu.Unlock()
			conn.Close()
		}()
		for {
			_, _, readErr := conn.ReadMessage()
			if readErr != nil {
				break
			}
		}
	}()
}

// ------------------------------------------------------------
// Middlewares
// ------------------------------------------------------------

func (s *WalletStore) metricsAndRateLimitMiddleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		atomic.AddUint64(&s.metrics.TotalRequests, 1)
		if !s.limiter.Allow() {
			respondError(w, http.StatusTooManyRequests, "rate limit exceeded")
			return
		}

		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.Header().Set("Access-Control-Allow-Methods", "GET, POST, OPTIONS, PUT, DELETE")
		w.Header().Set("Access-Control-Allow-Headers", "Content-Type, Authorization, X-Requested-With")

		if r.Method == http.MethodOptions {
			w.WriteHeader(http.StatusOK)
			return
		}

		next.ServeHTTP(w, r)
	})
}

// ------------------------------------------------------------
// Server Entrypoint
// ------------------------------------------------------------

func main() {
	store := NewWalletStore()
	r := mux.NewRouter()

	api := r.PathPrefix("/api/v1").Subrouter()
	api.HandleFunc("/health", store.handleHealth).Methods(http.MethodGet, http.MethodOptions)
	api.HandleFunc("/wallets/{address}", store.handleGetWallet).Methods(http.MethodGet, http.MethodOptions)
	api.HandleFunc("/wallets", store.handleCreateWallet).Methods(http.MethodPost, http.MethodOptions)
	api.HandleFunc("/wallets/{address}/history", store.handleGetHistory).Methods(http.MethodGet, http.MethodOptions)
	api.HandleFunc("/transfer", store.handleTransfer).Methods(http.MethodPost, http.MethodOptions)
	api.HandleFunc("/relay", store.handleRelayTx).Methods(http.MethodPost, http.MethodOptions)
	api.HandleFunc("/tx/{hash}", store.handleGetTx).Methods(http.MethodGet, http.MethodOptions)
	api.HandleFunc("/mempool", store.handleGetMempool).Methods(http.MethodGet, http.MethodOptions)
	api.HandleFunc("/blocks", store.handleGetBlocks).Methods(http.MethodGet, http.MethodOptions)
	api.HandleFunc("/metrics", store.handleGetMetrics).Methods(http.MethodGet, http.MethodOptions)
	r.HandleFunc("/ws", store.handleWebSocket)

	r.Use(store.metricsAndRateLimitMiddleware)

	port := os.Getenv("PORT")
	if port == "" {
		port = "8080"
	}

	srv := &http.Server{
		Addr:         ":" + port,
		Handler:      r,
		ReadTimeout:  15 * time.Second,
		WriteTimeout: 15 * time.Second,
		IdleTimeout:  60 * time.Second,
	}

	go func() {
		log.Printf("[MAGNUM OPUS RELAY] Microservice online on port %s", port)
		if err := srv.ListenAndServe(); err != nil && err != http.ErrServerClosed {
			log.Fatalf("[FATAL] Server listen error: %v", err)
		}
	}()

	quit := make(chan os.Signal, 1)
	signal.Notify(quit, syscall.SIGINT, syscall.SIGTERM)
	<-quit
	log.Println("[MAGNUM OPUS RELAY] Shutting down microservice gracefully...")

	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	if err := srv.Shutdown(ctx); err != nil {
		log.Fatalf("[FATAL] Microservice forced shutdown: %v", err)
	}
	log.Println("[MAGNUM OPUS RELAY] Microservice exited safely.")
}
