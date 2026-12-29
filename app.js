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
            } else {
                // simple fallback beep
                osc.type = 'square';
                osc.frequency.setValueAtTime(440, now);
                gain.gain.setValueAtTime(0.05, now);
                gain.gain.exponentialRampToValueAtTime(0.001, now + 0.1);
                osc.start(now);
                osc.stop(now + 0.1);
            }
        }
    };

    // Utility: format numbers with fixed decimals and commas
    function formatNumber(num, decimals = 2) {
        if (typeof num !== 'number') return num;
        return num.toLocaleString(undefined, { minimumFractionDigits: decimals, maximumFractionDigits: decimals });
    }

    // Update wallet UI (balances, address, token list)
    function updateWalletUI() {
        const addrEl = document.getElementById('wallet-address');
        if (addrEl) addrEl.textContent = state.wallet.shortAddress;

        const balEl = document.getElementById('wallet-balance');
        if (balEl) balEl.textContent = `${formatNumber(state.wallet.balanceEth, 4)} ETH`;

        const tokenContainer = document.getElementById('token-list');
        if (tokenContainer) {
            tokenContainer.innerHTML = '';
            state.wallet.tokens.forEach(tok => {
                const div = document.createElement('div');
                div.className = 'token-item';
                div.innerHTML = `<span class="token-symbol">${tok.symbol}</span> <span class="token-balance">${formatNumber(tok.balance, 4)}</span> <span class="token-price">$${formatNumber(tok.price, 2)}</span>`;
                tokenContainer.appendChild(div);
            });
        }
    }

    // Update market UI (price, change, chart placeholder)
    function updateMarketUI() {
        const priceEl = document.getElementById('market-price');
        if (priceEl) priceEl.textContent = `$${formatNumber(state.market.price, 2)}`;
        const changeEl = document.getElementById('market-change');
        if (changeEl) {
            const sign = state.market.change24h >= 0 ? '+' : '';
            changeEl.textContent = `${sign}${formatNumber(state.market.change24h, 2)}%`;
            changeEl.style.color = state.market.change24h >= 0 ? '#4caf50' : '#f44336';
        }
        // Simple chart mock: just update a placeholder text
        const chartEl = document.getElementById('market-chart');
        if (chartEl) chartEl.textContent = `Latest price: $${formatNumber(state.market.price, 2)} (updated ${new Date().toLocaleTimeString()})`;
    }

    // Render recent transactions list
    function renderTransactions() {
        const txContainer = document.getElementById('tx-list');
        if (!txContainer) return;
        txContainer.innerHTML = '';
        state.transactions.slice().reverse().forEach(tx => {
            const div = document.createElement('div');
            div.className = 'tx-item';
            const date = new Date(tx.timestamp).toLocaleString();
            div.innerHTML = `
                <div class="tx-hash">${tx.displayHash}</div>
                <div class="tx-type">${tx.type}</div>
                <div class="tx-amount">${tx.amount}</div>
                <div class="tx-status ${tx.status.toLowerCase()}">${tx.status}</div>
                <div class="tx-time">${date}</div>
            `;
            txContainer.appendChild(div);
        });
    }

    // Copy wallet address to clipboard
    function copyAddress() {
        navigator.clipboard.writeText(state.wallet.address).then(() => {
            const toast = document.createElement('div');
            toast.className = 'toast success';
            toast.textContent = 'Address copied to clipboard!';
            document.body.appendChild(toast);
            setTimeout(() => toast.remove(), 2000);
        }).catch(err => {
            console.error('Clipboard copy failed', err);
        });
    }

    // Toggle dark/light theme
    function toggleTheme() {
        const root = document.documentElement;
        if (state.settings.theme === 'dark') {
            state.settings.theme = 'light';
            root.classList.remove('theme-dark');
            root.classList.add('theme-light');
        } else {
            state.settings.theme = 'dark';
            root.classList.remove('theme-light');
            root.classList.add('theme-dark');
        }
    }

    // Attach DOM event listeners after content is loaded
    document.addEventListener('DOMContentLoaded', () => {
        updateWalletUI();
        updateMarketUI();
        renderTransactions();

        const copyBtn = document.getElementById('copy-address');
        if (copyBtn) copyBtn.addEventListener('click', () => { copyAddress(); SoundEngine.play('click'); });

        const themeToggle = document.getElementById('theme-toggle');
        if (themeToggle) themeToggle.addEventListener('click', () => { toggleTheme(); SoundEngine.play('click'); });
    });

    // Periodic market price refresh based on settings.autoRefreshInterval
    setInterval(() => {
        // Simulate a small random price drift
        const drift = (Math.random() - 0.5) * 0.02; // +/-1%
        state.market.price = +(state.market.price * (1 + drift)).toFixed(2);
        // Simulate 24h change update
        state.market.change24h = +(state.market.change24h + drift * 100).toFixed(2);
        updateMarketUI();
    }, state.settings.autoRefreshInterval);

})();