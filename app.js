(function () {
    'use strict';

    // Global State Management
    const state = {
        wallet: {
            connected: false,
            address: '0x71a48c9f2b1d3e4a5b6c7d8e9f0a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6e7f89e',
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
            chartData: {
                labels: ['00:00', '04:00', '08:00', '12:00', '16:00', '20:00'],
                prices: [3310.50, 3350.00, 3400.25, 3380.00, 3420.50, 3450.75],
                volumes: [120000, 150000, 110000, 180000, 200000, 250000]
            }
        },
        orderBook: {
            bids: [
                { price: 3450.50, amount: 1.2 },
                { price: 3450.25, amount: 0.5 },
                { price: 3449.00, amount: 2.1 }
            ],
            asks: [
                { price: 3451.00, amount: 0.8 },
                { price: 3451.25, amount: 1.5 },
                { price: 3452.50, amount: 0.3 }
            ],
            maxDepth: 12,
            spread: 0.5
        },
        swap: {
            fromToken: 'ETH',
            toToken: 'USDT',
            fromAmount: '',
            toAmount: '',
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
            }
        }
    };

    // UI Controller
    const UI = {
        init() {
            this.bindEvents();
            this.renderDashboard();
            this.startRealtimeUpdates();
        },

        bindEvents() {
            document.addEventListener('DOMContentLoaded', () => {
                this.renderDashboard();
                this.setupEventListeners();
            });

            window.addEventListener('resize', () => {
                this.handleResize();
            });
        },

        setupEventListeners() {
            // Wallet Connect Button
            const connectBtn = document.getElementById('connect-wallet');
            if (connectBtn) {
                connectBtn.addEventListener('click', () => {
                    SoundEngine.play('click');
                    this.connectWallet();
                });
            }

            // Theme Toggle
            const themeToggle = document.getElementById('theme-toggle');
            if (themeToggle) {
                themeToggle.addEventListener('click', () => {
                    SoundEngine.play('click');
                    this.toggleTheme();
                });
            }

            // Settings Button
            const settingsBtn = document.getElementById('settings-button');
            if (settingsBtn) {
                settingsBtn.addEventListener('click', () => {
                    SoundEngine.play('click');
                    this.toggleSettings();
                });
            }

            // Token Selector
            const tokenSelectors = document.querySelectorAll('.token-selector');
            tokenSelectors.forEach(selector => {
                selector.addEventListener('click', (e) => {
                    SoundEngine.play('click');
                    this.showTokenSelector(e.target.closest('.token-selector').dataset.type);
                });
            });

            // Swap Button
            const swapBtn = document.getElementById('swap-button');
            if (swapBtn) {
                swapBtn.addEventListener('click', () => {
                    SoundEngine.play('swap');
                    this.executeSwap();
                });
            }

            // Stake Button
            const stakeBtn = document.getElementById('stake-button');
            if (stakeBtn) {
                stakeBtn.addEventListener('click', () => {
                    SoundEngine.play('click');
                    this.stakeOpus();
                });
            }

            // Claim Button
            const claimBtn = document.getElementById('claim-button');
            if (claimBtn) {
                claimBtn.addEventListener('click', () => {
                    SoundEngine.play('success');
                    this.claimRewards();
                });
            }

            // NFT Filters
            const nftFilters = document.querySelectorAll('.nft-filter');
            nftFilters.forEach(filter => {
                filter.addEventListener('click', (e) => {
                    SoundEngine.play('click');
                    this.filterNFTs(e.target.dataset.filter);
                });
            });

            // Transaction Filters
            const txFilters = document.querySelectorAll('.tx-filter');
            txFilters.forEach(filter => {
                filter.addEventListener('click', (e) => {
                    SoundEngine.play('click');
                    this.filterTransactions(e.target.dataset.filter);
                });
            });

            // Swap Input Handlers
            const swapFrom = document.getElementById('swap-from-amount');
            const swapTo = document.getElementById('swap-to-amount');
            if (swapFrom) {
                swapFrom.addEventListener('input', (e) => {
                    const val = e.target.value;
                    state.swap.fromAmount = val;
                    this.calculateSwap(val, 'from');
                });
            }
            if (swapTo) {
                swapTo.addEventListener('input', (e) => {
                    const val = e.target.value;
                    state.swap.toAmount = val;
                    this.calculateSwap(val, 'to');
                });
            }
        },

        connectWallet() {
            // Placeholder for wallet connection logic
            state.wallet.connected = true;
            state.wallet.address = '0x' + Math.random().toString(16).substring(2, 42);
            this.renderDashboard();
            SoundEngine.play('success');
        },

        toggleTheme() {
            const html = document.documentElement;
            const current = html.getAttribute('data-theme');
            const newTheme = current === 'dark' ? 'light' : 'dark';
            html.setAttribute('data-theme', newTheme);
            state.settings.theme = newTheme;
            localStorage.setItem('theme', newTheme);
            this.renderDashboard();
        },

        toggleSettings() {
            // Toggle settings panel visibility
            const panel = document.getElementById('settings-panel');
            if (panel) {
                panel.classList.toggle('hidden');
            }
        },

        showTokenSelector(type) {
            // Show token selector UI for the given type
            console.log('Showing token selector for:', type);
        },

        calculateSwap(fromOrTo, direction) {
            // Calculate swap amount based on input
            const fromAmount = parseFloat(state.swap.fromAmount) || 0;
            const toAmount = parseFloat(state.swap.toAmount) || 0;
            const price = state.market.price;
            let calculated;

            if (direction === 'from') {
                calculated = fromAmount * price;
                state.swap.toAmount = calculated.toFixed(2);
            } else {
                calculated = toAmount / price;
                state.swap.fromAmount = calculated.toFixed(4);
            }
            this.renderDashboard();
        },

        filterNFTs(filter) {
            // Filter NFTs by rarity or attribute
            console.log('Filtering NFTs by:', filter);
            // Apply filter logic to NFT display
        },

        filterTransactions(filter) {
            // Filter transactions by type/status
            console.log('Filtering transactions by:', filter);
            // Apply filter logic to transaction display
        },

        renderDashboard() {
            // Render the main dashboard UI
            const html = [];

            // Wallet section
            html.push('<div class="dashboard-section wallet-section">');
            html.push('<h2>Wallet</h2>');
            html.push('<p>Connected: ' + (state.wallet.connected ? 'Yes' : 'No') + '</p>');
            if (state.wallet.connected) {
                html.push('<p>Address: ' + state.wallet.address + '</p>');
                html.push('<p>ETH: ' + state.wallet.balanceEth + ' ETH</p>');
                html.push('<p>OPUS: ' + state.wallet.balanceOpus + ' OPUS</p>');
            }
            html.push('</div>');

            // Market section
            html.push('<div class="dashboard-section market-section">');
            html.push('<h2>Market</h2>');
            html.push('<p>ETH/USDT: $' + state.market.price.toLocaleString() + '</p>');
            html.push('</div>');

            // Order Book section
            html.push('<div class="dashboard-section orderbook-section">');
            html.push('<h2>Order Book</h2>');
            html.push('<div class="bids">');
            state.orderBook.bids.forEach(bid => {
                html.push('<div class="order-entry">' + bid.price + ' - ' + bid.amount + '</div>');
            });
            html.push('</div>');
            html.push('<div class="asks">');
            state.orderBook.asks.forEach(ask => {
                html.push('<div class="order-entry">' + ask.price + ' - ' + ask.amount + '</div>');
            });
            html.push('</div>');
            html.push('</div>');

            // Staking section
            html.push('<div class="dashboard-section staking-section">');
            html.push('<h2>Staking</h2>');
            html.push('<p>Staked OPUS: ' + state.staking.stakedOpus + '</p>');
            html.push('<p>APY: ' + state.staking.rewardRateApy + '%</p>');
            html.push('<p>Pending Rewards: ' + state.staking.pendingRewards + ' OPUS</p>');
            html.push('</div>');

            // NFTs section
            html.push('<div class="dashboard-section nfts-section">');
            html.push('<h2>NFTs</h2>');
            state.nfts.forEach(nft => {
                html.push('<div class="nft-card">');
                html.push('<img src="' + nft.image + '" alt="' + nft.name + '">');
                html.push('<div class="nft-info">');
                html.push('<h3>' + nft.name + '</h3>');
                html.push('<p>Price: ' + nft.price + '</p>');
                html.push('</div>');
                html.push('</div>');
            });
            html.push('</div>');

            // Transactions section
            html.push('<div class="dashboard-section tx-section">');
            html.push('<h2>Recent Transactions</h2>');
            state.transactions.forEach(tx => {
                html.push('<div class="tx-entry">');
                html.push('<span>' + tx.displayHash + '</span>');
                html.push('<span>' + tx.description + '</span>');
                html.push('</div>');
            });
            html.push('</div>');

            // Settings section
            html.push('<div class="dashboard-section settings-section">');
            html.push('<h2>Settings</h2>');
            html.push('<button id="settings-button" class="btn-small">Settings</button>');
            html.push('</div>');

            document.getElementById('dashboard').innerHTML = html.join('');
        },

        startRealtimeUpdates() {
            // Start periodic real-time data updates
            setInterval(() => {
                this.renderDashboard();
            }, state.settings.autoRefreshInterval);
        },

        handleResize() {
            // Handle window resize for responsive layout
            const chartCanvas = document.getElementById('market-chart');
            if (chartCanvas) {
                chartCanvas.width = chartCanvas.offsetWidth;
                // Re-render chart with new dimensions
            }
        }
    };

    // Initialize application on DOM load
    document.addEventListener('DOMContentLoaded', () => {
        SoundEngine.init();
        UI.init();
    });

})();