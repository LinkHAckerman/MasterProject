/**
 * MAGNUM OPUS // Web3, DeFi & Multi-Chain Operations Engine
 * Lead Architect Core JavaScript Application Suite
 */
(function () {
    'use strict';

    // Global Application State
    const state = {
        wallet: {
            connected: true,
            address: '0x71a48c9f2b1d3e4a5b6c7d8e9f0a1b2c3d4e5f6a',
            shortAddress: '0x71a4...5f6a',
            balanceEth: 14.852,
            balanceUsdt: 42500.00,
            balanceBtc: 0.65,
            balanceSol: 12.5,
            balanceOpus: 10000.0,
            chainId: '0x1',
            networkName: 'Ethereum Mainnet',
            tokens: [
                { symbol: 'ETH', name: 'Ethereum', balance: 14.852, decimals: 18, price: 3450.75, icon: 'ETH', change24h: 3.42 },
                { symbol: 'USDT', name: 'Tether USD', balance: 42500.00, decimals: 6, price: 1.00, icon: 'USDT', change24h: 0.01 },
                { symbol: 'BTC', name: 'Bitcoin', balance: 0.65, decimals: 8, price: 64200.00, icon: 'BTC', change24h: 1.85 },
                { symbol: 'SOL', name: 'Solana', balance: 12.5, decimals: 9, price: 145.20, icon: 'SOL', change24h: 6.12 },
                { symbol: 'OPUS', name: 'Magnum Opus Governance', balance: 10000.0, decimals: 18, price: 0.45, icon: 'OPUS', change24h: 12.40 }
            ]
        },
        gas: {
            slow: 12,
            standard: 18,
            fast: 24,
            current: 18,
            selectedTier: 'standard',
            unit: 'Gwei'
        },
        market: {
            selectedPair: 'ETH/USDT',
            price: 3450.75,
            change24h: 4.82,
            volume24h: 1284509000,
            high24h: 3520.00,
            low24h: 3310.50,
            timeframe: '24H',
            chartData: [
                { time: '00:00', price: 3310.50, volume: 120000 },
                { time: '04:00', price: 3350.00, volume: 150000 },
                { time: '08:00', price: 3400.25, volume: 110000 },
                { time: '12:00', price: 3380.00, volume: 180000 },
                { time: '16:00', price: 3420.50, volume: 200000 },
                { time: '20:00', price: 3450.75, volume: 250000 }
            ]
        },
        orderBook: {
            bids: [
                { price: 3450.50, amount: 1.25, total: 4313.12 },
                { price: 3450.25, amount: 0.85, total: 2932.71 },
                { price: 3449.00, amount: 2.10, total: 7242.90 },
                { price: 3448.50, amount: 4.50, total: 15518.25 },
                { price: 3447.10, amount: 1.95, total: 6721.84 }
            ],
            asks: [
                { price: 3451.00, amount: 0.80, total: 2760.80 },
                { price: 3451.25, amount: 1.50, total: 5176.87 },
                { price: 3452.50, amount: 0.35, total: 1208.37 },
                { price: 3453.80, amount: 3.20, total: 11052.16 },
                { price: 3455.00, amount: 5.00, total: 17275.00 }
            ],
            spread: 0.50
        },
        swap: {
            fromToken: 'ETH',
            toToken: 'USDT',
            fromAmount: '1.0',
            toAmount: '3450.75',
            slippage: 0.5,
            priceImpact: 0.04,
            routing: 'Magnum Smart Routing v2 (Uniswap v3 + Curve)'
        },
        staking: {
            stakedOpus: 2500.0,
            rewardRateApy: 18.5,
            pendingRewards: 14.8241,
            totalClaimed: 124.50,
            lockPeriodDays: 30,
            lastClaimed: Date.now() - 432000000
        },
        nfts: [
            {
                id: 1,
                name: 'Cyber Opus #001',
                collection: 'Opus Genesis',
                price: '2.5 ETH',
                priceVal: 2.5,
                rarity: 'Legendary',
                rank: 4,
                image: 'https://via.placeholder.com/300/030611/00ffcc?text=Cyber+Opus+001',
                attributes: [
                    { trait: 'Background', value: 'Neon Nebula' },
                    { trait: 'Core', value: 'Quantum Heart' },
                    { trait: 'Aura', value: 'Chrono Pulse' }
                ]
            },
            {
                id: 2,
                name: 'Cyber Opus #042',
                collection: 'Opus Genesis',
                price: '1.2 ETH',
                priceVal: 1.2,
                rarity: 'Rare',
                rank: 142,
                image: 'https://via.placeholder.com/300/030611/00ffcc?text=Cyber+Opus+042',
                attributes: [
                    { trait: 'Background', value: 'Deep Cyber' },
                    { trait: 'Core', value: 'Plasma Engine' },
                    { trait: 'Aura', value: 'Overclock' }
                ]
            },
            {
                id: 3,
                name: 'Aether Shield #108',
                collection: 'Relics of DeFi',
                price: '0.85 ETH',
                priceVal: 0.85,
                rarity: 'Epic',
                rank: 45,
                image: 'https://via.placeholder.com/300/030611/00ffcc?text=Aether+Shield+108',
                attributes: [
                    { trait: 'Power', value: 'Yield Multiplier 2.5x' },
                    { trait: 'Element', value: 'Starlight' }
                ]
            },
            {
                id: 4,
                name: 'Vortex Sentinel #777',
                collection: 'Relics of DeFi',
                price: '3.1 ETH',
                priceVal: 3.1,
                rarity: 'Mythic',
                rank: 1,
                image: 'https://via.placeholder.com/300/030611/00ffcc?text=Vortex+Sentinel+777',
                attributes: [
                    { trait: 'Power', value: 'Zero Gas Transmutation' },
                    { trait: 'Element', value: 'Dark Matter' }
                ]
            }
        ],
        transactions: [
            {
                hash: '0x71a48c9f2b1d3e4a5b6c7d8e9f0a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6e7f89e',
                displayHash: '0x71a...f89e',
                type: 'Swap',
                description: 'Swapped 1.5 ETH for 5,176.12 USDT',
                amount: '-1.5 ETH',
                status: 'Confirmed',
                timestamp: Date.now() - 3600000,
                blockNumber: 19842105
            },
            {
                hash: '0x32c81d7f6e5d4c3b2a1f0e9d8c7b6a5f4e3d2c1b0a9f8e7d6c5b4a3f2e1e11b',
                displayHash: '0x32c...e11b',
                type: 'Stake',
                description: 'Staked 2,500 OPUS in Yield Vault',
                amount: '2,500 OPUS',
                status: 'Confirmed',
                timestamp: Date.now() - 86400000,
                blockNumber: 19835012
            },
            {
                hash: '0x99f12a4b5c6d7e8f9a0b1c2d3e4f5a6b7c8d9e0f1a2b3c4d5e6f7a8b9c0d1e2f',
                displayHash: '0x99f...1e2f',
                type: 'Claim',
                description: 'Claimed Staking Rewards',
                amount: '+14.82 OPUS',
                status: 'Confirmed',
                timestamp: Date.now() - 172800000,
                blockNumber: 19821099
            }
        ],
        settings: {
            theme: 'dark',
            currency: 'USD',
            language: 'en',
            slippageTolerance: 0.5,
            enableSounds: true,
            autoRefreshInterval: 3000
        }
    };

    // Web Audio Synthesizer Engine for Cybernetic Feedback
    const SoundEngine = {
        ctx: null,
        init() {
            try {
                if (!this.ctx && typeof AudioContext !== 'undefined') {
                    this.ctx = new (window.AudioContext || window.webkitAudioContext)();
                }
            } catch (e) {
                console.warn('AudioContext not supported or blocked');
            }
        },
        play(type) {
            if (!state.settings.enableSounds) return;
            this.init();
            if (!this.ctx) return;
            if (this.ctx.state === 'suspended') {
                this.ctx.resume();
            }

            const now = this.ctx.currentTime;
            const osc = this.ctx.createOscillator();
            const gain = this.ctx.createGain();
            osc.connect(gain);
            gain.connect(this.ctx.destination);

            if (type === 'click') {
                osc.type = 'sine';
                osc.frequency.setValueAtTime(800, now);
                osc.frequency.exponentialRampToValueAtTime(400, now + 0.05);
                gain.gain.setValueAtTime(0.08, now);
                gain.gain.exponentialRampToValueAtTime(0.001, now + 0.05);
                osc.start(now);
                osc.stop(now + 0.05);
            } else if (type === 'success') {
                osc.type = 'triangle';
                osc.frequency.setValueAtTime(523.25, now); // C5
                osc.frequency.setValueAtTime(659.25, now + 0.08); // E5
                osc.frequency.setValueAtTime(783.99, now + 0.16); // G5
                gain.gain.setValueAtTime(0.1, now);
                gain.gain.exponentialRampToValueAtTime(0.001, now + 0.3);
                osc.start(now);
                osc.stop(now + 0.3);
            } else if (type === 'swap') {
                osc.type = 'sawtooth';
                osc.frequency.setValueAtTime(300, now);
                osc.frequency.linearRampToValueAtTime(1200, now + 0.15);
                gain.gain.setValueAtTime(0.05, now);
                gain.gain.exponentialRampToValueAtTime(0.001, now + 0.2);
                osc.start(now);
                osc.stop(now + 0.2);
            } else if (type === 'stake') {
                osc.type = 'sine';
                osc.frequency.setValueAtTime(440, now);
                osc.frequency.exponentialRampToValueAtTime(880, now + 0.25);
                gain.gain.setValueAtTime(0.09, now);
                gain.gain.exponentialRampToValueAtTime(0.001, now + 0.25);
                osc.start(now);
                osc.stop(now + 0.25);
            } else if (type === 'error') {
                osc.type = 'square';
                osc.frequency.setValueAtTime(180, now);
                osc.frequency.setValueAtTime(120, now + 0.1);
                gain.gain.setValueAtTime(0.08, now);
                gain.gain.exponentialRampToValueAtTime(0.001, now + 0.25);
                osc.start(now);
                osc.stop(now + 0.25);
            }
        }
    };

    // Toast Notification Manager
    const ToastManager = {
        container: null,
        init() {
            let el = document.getElementById('toast-container');
            if (!el) {
                el = document.createElement('div');
                el.id = 'toast-container';
                el.className = 'toast-container';
                document.body.appendChild(el);
            }
            this.container = el;
        },
        show(message, type = 'info', title = '') {
            if (!this.container) this.init();

            const toast = document.createElement('div');
            toast.className = `toast toast-${type} animate-slide-in`;

            const iconMap = {
                success: '✓',
                error: '✕',
                warning: '⚠',
                info: 'ℹ'
            };

            toast.innerHTML = `
                <div class="toast-icon">${iconMap[type] || 'ℹ'}</div>
                <div class="toast-body">
                    ${title ? `<div class="toast-title">${title}</div>` : ''}
                    <div class="toast-message">${message}</div>
                </div>
                <button class="toast-close">&times;</button>
            `;

            toast.querySelector('.toast-close').addEventListener('click', () => {
                toast.classList.add('animate-fade-out');
                setTimeout(() => toast.remove(), 300);
            });

            this.container.appendChild(toast);
            SoundEngine.play(type === 'error' ? 'error' : 'click');

            setTimeout(() => {
                if (toast.parentNode) {
                    toast.classList.add('animate-fade-out');
                    setTimeout(() => toast.remove(), 300);
                }
            }, 4500);
        }
    };

    // Canvas Charting Engine (Zero external dependencies)
    const ChartEngine = {
        renderPriceChart(canvasId, data) {
            const canvas = document.getElementById(canvasId);
            if (!canvas) return;
            const ctx = canvas.getContext('2d');
            if (!ctx) return;

            const rect = canvas.getBoundingClientRect();
            canvas.width = rect.width * (window.devicePixelRatio || 1);
            canvas.height = rect.height * (window.devicePixelRatio || 1);
            ctx.scale(window.devicePixelRatio || 1, window.devicePixelRatio || 1);

            const width = rect.width;
            const height = rect.height;
            const padding = { top: 20, right: 30, bottom: 30, left: 50 };

            ctx.clearRect(0, 0, width, height);

            if (!data || data.length === 0) return;

            const prices = data.map(d => d.price);
            const minPrice = Math.min(...prices) * 0.998;
            const maxPrice = Math.max(...prices) * 1.002;
            const priceRange = maxPrice - minPrice || 1;

            const graphWidth = width - padding.left - padding.right;
            const graphHeight = height - padding.top - padding.bottom;

            // Draw Background Grid Lines
            ctx.strokeStyle = 'rgba(255, 255, 255, 0.05)';
            ctx.lineWidth = 1;

            const gridSteps = 4;
            for (let i = 0; i <= gridSteps; i++) {
                const y = padding.top + (graphHeight / gridSteps) * i;
                ctx.beginPath();
                ctx.moveTo(padding.left, y);
                ctx.lineTo(width - padding.right, y);
                ctx.stroke();

                const pVal = maxPrice - (priceRange / gridSteps) * i;
                ctx.fillStyle = '#64748b';
                ctx.font = '10px Inter, sans-serif';
                ctx.textAlign = 'right';
                ctx.fillText(`$${pVal.toFixed(2)}`, padding.left - 8, y + 3);
            }

            // Generate points
            const points = data.map((d, index) => {
                const x = padding.left + (graphWidth / (data.length - 1)) * index;
                const y = padding.top + graphHeight - ((d.price - minPrice) / priceRange) * graphHeight;
                return { x, y, time: d.time, price: d.price };
            });

            // Gradient fill under chart line
            const gradient = ctx.createLinearGradient(0, padding.top, 0, height - padding.bottom);
            gradient.addColorStop(0, 'rgba(0, 255, 204, 0.25)');
            gradient.addColorStop(1, 'rgba(0, 255, 204, 0.0)');

            ctx.beginPath();
            ctx.moveTo(points[0].x, height - padding.bottom);
            points.forEach(p => ctx.lineTo(p.x, p.y));
            ctx.lineTo(points[points.length - 1].x, height - padding.bottom);
            ctx.closePath();
            ctx.fillStyle = gradient;
            ctx.fill();

            // Draw Price Line
            ctx.beginPath();
            ctx.moveTo(points[0].x, points[0].y);
            for (let i = 1; i < points.length; i++) {
                const xc = (points[i].x + points[i - 1].x) / 2;
                const yc = (points[i].y + points[i - 1].y) / 2;
                ctx.quadraticCurveTo(points[i - 1].x, points[i - 1].y, xc, yc);
            }
            ctx.lineTo(points[points.length - 1].x, points[points.length - 1].y);
            ctx.strokeStyle = '#00ffcc';
            ctx.lineWidth = 2.5;
            ctx.stroke();

            // Draw Data Points & Time Labels
            points.forEach((p) => {
                ctx.fillStyle = '#00ffcc';
                ctx.beginPath();
                ctx.arc(p.x, p.y, 4, 0, Math.PI * 2);
                ctx.fill();

                ctx.fillStyle = '#94a3b8';
                ctx.font = '10px Inter, sans-serif';
                ctx.textAlign = 'center';
                ctx.fillText(p.time, p.x, height - 10);
            });
        }
    };

    // UI Controller & Renderers
    const UI = {
        init() {
            this.bindEvents();
            this.renderAll();
            this.startRealtimeEngine();
        },

        bindEvents() {
            // Navigation tabs
            const navItems = document.querySelectorAll('[data-tab]');
            navItems.forEach(item => {
                item.addEventListener('click', (e) => {
                    e.preventDefault();
                    SoundEngine.play('click');
                    const targetTab = item.getAttribute('data-tab');
                    this.switchTab(targetTab);
                });
            });

            // Wallet Connect Button
            const connectBtn = document.getElementById('connect-wallet-btn');
            if (connectBtn) {
                connectBtn.addEventListener('click', () => {
                    this.toggleWalletConnection();
                });
            }

            // Copy Wallet Address
            const copyAddrBtn = document.getElementById('copy-address-btn');
            if (copyAddrBtn) {
                copyAddrBtn.addEventListener('click', () => {
                    navigator.clipboard.writeText(state.wallet.address);
                    ToastManager.show('Wallet address copied to clipboard', 'success');
                });
            }

            // Swap inputs & calculation
            const fromInput = document.getElementById('swap-from-amount');
            const fromSelect = document.getElementById('swap-from-token');
            const toSelect = document.getElementById('swap-to-token');
            const swapBtn = document.getElementById('execute-swap-btn');
            const reverseSwapBtn = document.getElementById('reverse-swap-btn');

            if (fromInput) {
                fromInput.addEventListener('input', (e) => {
                    state.swap.fromAmount = e.target.value;
                    this.calculateSwapOutput();
                });
            }

            if (fromSelect) {
                fromSelect.addEventListener('change', (e) => {
                    state.swap.fromToken = e.target.value;
                    this.calculateSwapOutput();
                });
            }

            if (toSelect) {
                toSelect.addEventListener('change', (e) => {
                    state.swap.toToken = e.target.value;
                    this.calculateSwapOutput();
                });
            }

            if (reverseSwapBtn) {
                reverseSwapBtn.addEventListener('click', () => {
                    SoundEngine.play('click');
                    const temp = state.swap.fromToken;
                    state.swap.fromToken = state.swap.toToken;
                    state.swap.toToken = temp;
                    if (fromSelect) fromSelect.value = state.swap.fromToken;
                    if (toSelect) toSelect.value = state.swap.toToken;
                    this.calculateSwapOutput();
                });
            }

            if (swapBtn) {
                swapBtn.addEventListener('click', () => {
                    this.executeSwap();
                });
            }

            // Staking Controls
            const stakeBtn = document.getElementById('execute-stake-btn');
            const unstakeBtn = document.getElementById('execute-unstake-btn');
            const claimBtn = document.getElementById('claim-rewards-btn');

            if (stakeBtn) stakeBtn.addEventListener('click', () => this.executeStake());
            if (unstakeBtn) unstakeBtn.addEventListener('click', () => this.executeUnstake());
            if (claimBtn) claimBtn.addEventListener('click', () => this.claimStakingRewards());

            // Gas Tier Selector
            const gasTiers = document.querySelectorAll('[data-gas-tier]');
            gasTiers.forEach(tier => {
                tier.addEventListener('click', () => {
                    SoundEngine.play('click');
                    gasTiers.forEach(t => t.classList.remove('active'));
                    tier.classList.add('active');
                    const selected = tier.getAttribute('data-gas-tier');
                    state.gas.selectedTier = selected;
                    state.gas.current = state.gas[selected] || 18;
                    this.renderGasTracker();
                });
            });

            // NFT Filter & Search
            const nftSearch = document.getElementById('nft-search');
            if (nftSearch) {
                nftSearch.addEventListener('input', (e) => {
                    this.renderNFTs(e.target.value);
                });
            }

            // Window Resize redraw chart
            window.addEventListener('resize', () => {
                ChartEngine.renderPriceChart('price-chart-canvas', state.market.chartData);
            });
        },

        switchTab(tabId) {
            document.querySelectorAll('[data-tab]').forEach(el => el.classList.remove('active'));
            document.querySelectorAll('.tab-content').forEach(el => el.classList.add('hidden'));

            const activeNav = document.querySelector(`[data-tab="${tabId}"]`);
            const activeContent = document.getElementById(`tab-${tabId}`);

            if (activeNav) activeNav.classList.add('active');
            if (activeContent) activeContent.classList.remove('hidden');

            if (tabId === 'dashboard' || tabId === 'analytics') {
                setTimeout(() => {
                    ChartEngine.renderPriceChart('price-chart-canvas', state.market.chartData);
                }, 50);
            }
        },

        toggleWalletConnection() {
            state.wallet.connected = !state.wallet.connected;
            SoundEngine.play('click');
            this.renderWalletState();
            if (state.wallet.connected) {
                ToastManager.show('Wallet successfully connected', 'success', 'Web3 Connected');
            } else {
                ToastManager.show('Wallet disconnected', 'info', 'Web3 Status');
            }
        },

        calculateSwapOutput() {
            const amount = parseFloat(state.swap.fromAmount) || 0;
            if (amount <= 0) {
                state.swap.toAmount = '0.00';
                this.renderSwapView();
                return;
            }

            const fromTokenObj = state.wallet.tokens.find(t => t.symbol === state.swap.fromToken);
            const toTokenObj = state.wallet.tokens.find(t => t.symbol === state.swap.toToken);

            if (!fromTokenObj || !toTokenObj) return;

            const fromUsd = amount * fromTokenObj.price;
            const toAmountVal = fromUsd / toTokenObj.price;
            state.swap.toAmount = toAmountVal.toFixed(6);

            // Calculate mock price impact
            state.swap.priceImpact = Math.min(2.5, Math.max(0.01, (amount / 100) * 0.1));

            this.renderSwapView();
        },

        executeSwap() {
            const amount = parseFloat(state.swap.fromAmount);
            if (!state.wallet.connected) {
                ToastManager.show('Please connect your Web3 wallet first', 'warning', 'Wallet Required');
                return;
            }
            if (!amount || amount <= 0) {
                ToastManager.show('Please enter a valid swap amount', 'error', 'Invalid Input');
                return;
            }

            const fromTokenObj = state.wallet.tokens.find(t => t.symbol === state.swap.fromToken);
            const toTokenObj = state.wallet.tokens.find(t => t.symbol === state.swap.toToken);

            if (fromTokenObj.balance < amount) {
                ToastManager.show(`Insufficient ${state.swap.fromToken} balance`, 'error', 'Transaction Failed');
                return;
            }

            // Perform swap balance mutation
            const toAmountVal = parseFloat(state.swap.toAmount);
            fromTokenObj.balance -= amount;
            toTokenObj.balance += toAmountVal;

            // Sync main state shortcuts
            if (state.swap.fromToken === 'ETH') state.wallet.balanceEth = fromTokenObj.balance;
            if (state.swap.toToken === 'ETH') state.wallet.balanceEth = toTokenObj.balance;

            // Record transaction
            const txHash = '0x' + Array.from({length: 64}, () => Math.floor(Math.random()*16).toString(16)).join('');
            const newTx = {
                hash: txHash,
                displayHash: `${txHash.substring(0, 5)}...${txHash.substring(60)}`,
                type: 'Swap',
                description: `Swapped ${amount} ${state.swap.fromToken} for ${toAmountVal.toFixed(4)} ${state.swap.toToken}`,
                amount: `-${amount} ${state.swap.fromToken}`,
                status: 'Confirmed',
                timestamp: Date.now(),
                blockNumber: 19842105 + state.transactions.length + 1
            };

            state.transactions.unshift(newTx);
            SoundEngine.play('swap');
            ToastManager.show(`Swapped ${amount} ${state.swap.fromToken} → ${toAmountVal.toFixed(4)} ${state.swap.toToken}`, 'success', 'Swap Executed');

            this.renderAll();
        },

        executeStake() {
            const input = document.getElementById('stake-amount-input');
            const amount = parseFloat(input ? input.value : 0);
            if (!state.wallet.connected) {
                ToastManager.show('Please connect wallet first', 'warning');
                return;
            }
            if (!amount || amount <= 0) {
                ToastManager.show('Enter a valid amount to stake', 'error');
                return;
            }
            const opusToken = state.wallet.tokens.find(t => t.symbol === 'OPUS');
            if (opusToken.balance < amount) {
                ToastManager.show('Insufficient OPUS balance', 'error');
                return;
            }

            opusToken.balance -= amount;
            state.staking.stakedOpus += amount;
            if (input) input.value = '';

            SoundEngine.play('stake');
            ToastManager.show(`Successfully staked ${amount} OPUS in Yield Vault`, 'success', 'Staking Complete');
            this.renderAll();
        },

        executeUnstake() {
            const input = document.getElementById('stake-amount-input');
            const amount = parseFloat(input ? input.value : 0);
            if (!state.wallet.connected) {
                ToastManager.show('Please connect wallet first', 'warning');
                return;
            }
            if (!amount || amount <= 0 || amount > state.staking.stakedOpus) {
                ToastManager.show('Invalid unstake amount', 'error');
                return;
            }

            const opusToken = state.wallet.tokens.find(t => t.symbol === 'OPUS');
            opusToken.balance += amount;
            state.staking.stakedOpus -= amount;
            if (input) input.value = '';

            SoundEngine.play('click');
            ToastManager.show(`Unstaked ${amount} OPUS to wallet`, 'info', 'Unstake Complete');
            this.renderAll();
        },

        claimStakingRewards() {
            if (state.staking.pendingRewards <= 0) {
                ToastManager.show('No rewards available to claim', 'info');
                return;
            }

            const claimed = state.staking.pendingRewards;
            const opusToken = state.wallet.tokens.find(t => t.symbol === 'OPUS');
            opusToken.balance += claimed;
            state.staking.totalClaimed += claimed;
            state.staking.pendingRewards = 0;

            SoundEngine.play('success');
            ToastManager.show(`Claimed ${claimed.toFixed(4)} OPUS rewards!`, 'success', 'Rewards Claimed');
            this.renderAll();
        },

        renderAll() {
            this.renderWalletState();
            this.renderPortfolio();
            this.renderGasTracker();
            this.renderSwapView();
            this.renderOrderBook();
            this.renderStakingView();
            this.renderNFTs();
            this.renderTransactions();
            ChartEngine.renderPriceChart('price-chart-canvas', state.market.chartData);
        },

        renderWalletState() {
            const btn = document.getElementById('connect-wallet-btn');
            const addrEl = document.getElementById('wallet-address-display');
            if (btn) {
                btn.textContent = state.wallet.connected ? state.wallet.shortAddress : 'Connect Wallet';
                btn.className = state.wallet.connected ? 'btn btn-secondary' : 'btn btn-primary';
            }
            if (addrEl) {
                addrEl.textContent = state.wallet.connected ? state.wallet.address : 'Not Connected';
            }
        },

        renderPortfolio() {
            const totalVal = state.wallet.tokens.reduce((acc, t) => acc + t.balance * t.price, 0);
            const portfolioEl = document.getElementById('portfolio-total-usd');
            if (portfolioEl) {
                portfolioEl.textContent = `$${totalVal.toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;
            }

            const tokenListEl = document.getElementById('token-balances-list');
            if (tokenListEl) {
                tokenListEl.innerHTML = state.wallet.tokens.map(token => `
                    <div class="token-row flex justify-between items-center py-2 border-b border-glass">
                        <div class="flex items-center space-x-3">
                            <div class="token-badge">${token.icon}</div>
                            <div>
                                <div class="font-bold">${token.name}</div>
                                <div class="text-xs text-muted">${token.symbol}</div>
                            </div>
                        </div>
                        <div class="text-right">
                            <div class="font-mono font-semibold">${token.balance.toLocaleString(undefined, { maximumFractionDigits: 4 })}</div>
                            <div class="text-xs text-muted">$${(token.balance * token.price).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}</div>
                        </div>
                    </div>
                `).join('');
            }
        },

        renderGasTracker() {
            const gasDisplay = document.getElementById('current-gas-display');
            if (gasDisplay) {
                gasDisplay.textContent = `${state.gas.current} ${state.gas.unit}`;
            }
        },

        renderSwapView() {
            const toInput = document.getElementById('swap-to-amount');
            const impactEl = document.getElementById('swap-price-impact');
            const routeEl = document.getElementById('swap-route-info');

            if (toInput) toInput.value = state.swap.toAmount;
            if (impactEl) impactEl.textContent = `${state.swap.priceImpact.toFixed(2)}%`;
            if (routeEl) routeEl.textContent = state.swap.routing;
        },

        renderOrderBook() {
            const bidsContainer = document.getElementById('orderbook-bids');
            const asksContainer = document.getElementById('orderbook-asks');

            if (bidsContainer) {
                bidsContainer.innerHTML = state.orderBook.bids.map(b => `
                    <div class="ob-row flex justify-between text-xs py-1 text-emerald-400 cursor-pointer hover:bg-glass">
                        <span>$${b.price.toFixed(2)}</span>
                        <span>${b.amount.toFixed(4)}</span>
                        <span class="text-muted">$${b.total.toFixed(2)}</span>
                    </div>
                `).join('');
            }

            if (asksContainer) {
                asksContainer.innerHTML = state.orderBook.asks.map(a => `
                    <div class="ob-row flex justify-between text-xs py-1 text-rose-400 cursor-pointer hover:bg-glass">
                        <span>$${a.price.toFixed(2)}</span>
                        <span>${a.amount.toFixed(4)}</span>
                        <span class="text-muted">$${a.total.toFixed(2)}</span>
                    </div>
                `).join('');
            }
        },

        renderStakingView() {
            const stakedEl = document.getElementById('staked-opus-amount');
            const rewardEl = document.getElementById('pending-rewards-amount');
            const apyEl = document.getElementById('staking-apy-val');

            if (stakedEl) stakedEl.textContent = `${state.staking.stakedOpus.toLocaleString()} OPUS`;
            if (rewardEl) rewardEl.textContent = `${state.staking.pendingRewards.toFixed(4)} OPUS`;
            if (apyEl) apyEl.textContent = `${state.staking.rewardRateApy}% APY`;
        },

        renderNFTs(searchQuery = '') {
            const grid = document.getElementById('nft-grid-container');
            if (!grid) return;

            const filtered = state.nfts.filter(nft => 
                nft.name.toLowerCase().includes(searchQuery.toLowerCase()) ||
                nft.collection.toLowerCase().includes(searchQuery.toLowerCase())
            );

            grid.innerHTML = filtered.map(nft => `
                <div class="nft-card bg-card p-4 rounded-xl border border-glass hover:border-accent transition-all">
                    <img src="${nft.image}" alt="${nft.name}" class="w-full h-48 object-cover rounded-lg mb-3"/>
                    <div class="text-xs text-accent font-semibold">${nft.collection}</div>
                    <div class="font-bold text-lg mb-1">${nft.name}</div>
                    <div class="flex justify-between items-center mt-3">
                        <div>
                            <div class="text-xs text-muted">Price</div>
                            <div class="font-mono font-bold text-emerald-400">${nft.price}</div>
                        </div>
                        <button class="btn btn-sm btn-primary buy-nft-btn" data-nft-id="${nft.id}">Buy Now</button>
                    </div>
                </div>
            `).join('');

            grid.querySelectorAll('.buy-nft-btn').forEach(btn => {
                btn.addEventListener('click', (e) => {
                    const id = parseInt(e.target.getAttribute('data-nft-id'));
                    this.buyNFT(id);
                });
            });
        },

        buyNFT(id) {
            const nft = state.nfts.find(n => n.id === id);
            if (!nft) return;
            if (!state.wallet.connected) {
                ToastManager.show('Please connect wallet first', 'warning');
                return;
            }

            const ethToken = state.wallet.tokens.find(t => t.symbol === 'ETH');
            if (ethToken.balance < nft.priceVal) {
                ToastManager.show(`Insufficient ETH for ${nft.name}`, 'error');
                return;
            }

            ethToken.balance -= nft.priceVal;
            state.nfts = state.nfts.filter(n => n.id !== id);

            SoundEngine.play('success');
            ToastManager.show(`Acquired ${nft.name} for ${nft.price}!`, 'success', 'NFT Purchased');
            this.renderAll();
        },

        renderTransactions() {
            const container = document.getElementById('transaction-history-list');
            if (!container) return;

            container.innerHTML = state.transactions.map(tx => `
                <div class="tx-row flex justify-between items-center p-3 mb-2 bg-glass rounded-lg border border-glass">
                    <div class="flex items-center space-x-3">
                        <div class="tx-badge font-bold text-xs uppercase px-2 py-1 rounded bg-secondary">${tx.type}</div>
                        <div>
                            <div class="font-semibold text-sm">${tx.description}</div>
                            <div class="text-xs text-muted font-mono">${tx.displayHash} • Block #${tx.blockNumber}</div>
                        </div>
                    </div>
                    <div class="text-right">
                        <div class="font-mono font-bold ${tx.amount.startsWith('+') ? 'text-emerald-400' : 'text-slate-200'}">${tx.amount}</div>
                        <div class="text-xs text-emerald-400 font-semibold">${tx.status}</div>
                    </div>
                </div>
            `).join('');
        },

        startRealtimeEngine() {
            setInterval(() => {
                // Live market price fluctuation
                const delta = (Math.random() - 0.49) * 4.5;
                state.market.price = Math.max(100, state.market.price + delta);
                
                const ethToken = state.wallet.tokens.find(t => t.symbol === 'ETH');
                if (ethToken) ethToken.price = state.market.price;

                // Push new chart data point
                const now = new Date();
                const timeStr = `${String(now.getHours()).padStart(2, '0')}:${String(now.getMinutes()).padStart(2, '0')}:${String(now.getSeconds()).padStart(2, '0')}`;
                
                if (state.market.chartData.length >= 15) {
                    state.market.chartData.shift();
                }
                state.market.chartData.push({
                    time: timeStr,
                    price: state.market.price,
                    volume: Math.floor(100000 + Math.random() * 50000)
                });

                // Fluctuate Order Book
                if (state.orderBook.bids[0]) {
                    state.orderBook.bids[0].price = state.market.price - 0.25;
                    state.orderBook.bids[0].amount = Number((Math.random() * 2 + 0.1).toFixed(4));
                }
                if (state.orderBook.asks[0]) {
                    state.orderBook.asks[0].price = state.market.price + 0.25;
                    state.orderBook.asks[0].amount = Number((Math.random() * 2 + 0.1).toFixed(4));
                }

                // Staking pending rewards tick
                if (state.staking.stakedOpus > 0) {
                    const rewardTick = (state.staking.stakedOpus * (state.staking.rewardRateApy / 100)) / (365 * 86400 / 3);
                    state.staking.pendingRewards += rewardTick;
                }

                // Gas volatility
                state.gas.slow = Math.max(8, state.gas.slow + Math.floor((Math.random() - 0.5) * 3));
                state.gas.standard = state.gas.slow + 6;
                state.gas.fast = state.gas.standard + 6;
                state.gas.current = state.gas[state.gas.selectedTier] || state.gas.standard;

                this.renderAll();
            }, state.settings.autoRefreshInterval);
        }
    };

    // Initialize application on DOM content loaded
    if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', () => UI.init());
    } else {
        UI.init();
    }

    // Expose Magnum Opus global API for debugging or external modules
    window.MagnumOpus = {
        state,
        SoundEngine,
        ToastManager,
        UI
    };
})();