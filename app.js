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
                gain.gain.exponentialRampToValueAtTime(0.001, now + 0.24);
                osc.start(now);
                osc.stop(now + 0.24);
            } else if (type === 'error') {
                osc.type = 'sawtooth';
                osc.frequency.setValueAtTime(440, now); // A4
                osc.frequency.exponentialRampToValueAtTime(220, now + 0.1); // A3
                gain.gain.setValueAtTime(0.1, now);
                gain.gain.exponentialRampToValueAtTime(0.001, now + 0.1);
                osc.start(now);
                osc.stop(now + 0.1);
            }
        }
    };

    // DOM Element Cache
    const elements = {
        wallet: {
            address: document.getElementById('wallet-address'),
            balanceEth: document.getElementById('wallet-balance-eth'),
            balanceUsdt: document.getElementById('wallet-balance-usdt'),
            balanceBtc: document.getElementById('wallet-balance-btc'),
            balanceSol: document.getElementById('wallet-balance-sol'),
            balanceOpus: document.getElementById('wallet-balance-opus'),
            network: document.getElementById('wallet-network'),
            connectButton: document.getElementById('connect-wallet-button')
        },
        gas: {
            slow: document.getElementById('gas-slow'),
            standard: document.getElementById('gas-standard'),
            fast: document.getElementById('gas-fast'),
            current: document.getElementById('gas-current'),
            unit: document.getElementById('gas-unit')
        },
        market: {
            selectedPair: document.getElementById('market-selected-pair'),
            price: document.getElementById('market-price'),
            change24h: document.getElementById('market-change-24h'),
            volume24h: document.getElementById('market-volume-24h'),
            high24h: document.getElementById('market-high-24h'),
            low24h: document.getElementById('market-low-24h'),
            timeframe: document.getElementById('market-timeframe'),
            chart: document.getElementById('market-chart')
        },
        orderBook: {
            bids: document.getElementById('order-book-bids'),
            asks: document.getElementById('order-book-asks'),
            spread: document.getElementById('order-book-spread')
        },
        swap: {
            fromToken: document.getElementById('swap-from-token'),
            toToken: document.getElementById('swap-to-token'),
            fromAmount: document.getElementById('swap-from-amount'),
            toAmount: document.getElementById('swap-to-amount'),
            slippage: document.getElementById('swap-slippage'),
            priceImpact: document.getElementById('swap-price-impact'),
            routing: document.getElementById('swap-routing'),
            swapButton: document.getElementById('swap-button')
        },
        staking: {
            stakedOpus: document.getElementById('staking-staked-opus'),
            rewardRateApy: document.getElementById('staking-reward-rate-apy'),
            pendingRewards: document.getElementById('staking-pending-rewards'),
            totalClaimed: document.getElementById('staking-total-claimed'),
            lockPeriodDays: document.getElementById('staking-lock-period-days'),
            lastClaimed: document.getElementById('staking-last-claimed'),
            claimButton: document.getElementById('staking-claim-button')
        },
        nfts: {
            container: document.getElementById('nfts-container'),
            detail: document.getElementById('nft-detail')
        },
        transactions: {
            container: document.getElementById('transactions-container')
        },
        settings: {
            theme: document.getElementById('settings-theme'),
            currency: document.getElementById('settings-currency'),
            language: document.getElementById('settings-language'),
            slippageTolerance: document.getElementById('settings-slippage-tolerance'),
            enableSounds: document.getElementById('settings-enable-sounds'),
            autoRefreshInterval: document.getElementById('settings-auto-refresh-interval')
        }
    };

    // Utility Functions
    const utils = {
        formatNumber: (num, decimals = 2) => {
            return num.toLocaleString('en-US', {
                minimumFractionDigits: decimals,
                maximumFractionDigits: decimals
            });
        },
        formatCurrency: (num, currency = 'USD', decimals = 2) => {
            return num.toLocaleString('en-US', {
                style: 'currency',
                currency: currency,
                minimumFractionDigits: decimals,
                maximumFractionDigits: decimals
            });
        },
        formatPercentage: (num, decimals = 2) => {
            return num.toLocaleString('en-US', {
                style: 'percent',
                minimumFractionDigits: decimals,
                maximumFractionDigits: decimals
            });
        },
        formatDate: (timestamp, options = {}) => {
            return new Date(timestamp).toLocaleString('en-US', {
                ...options,
                timeZone: 'UTC'
            });
        },
        truncateAddress: (address, length = 6) => {
            if (!address) return '';
            return `${address.substring(0, length)}...${address.substring(address.length - length)}`;
        },
        debounce: (func, wait) => {
            let timeout;
            return function() {
                const context = this;
                const args = arguments;
                clearTimeout(timeout);
                timeout = setTimeout(() => {
                    func.apply(context, args);
                }, wait);
            };
        },
        throttle: (func, limit) => {
            let lastFunc;
            let lastRan;
            return function() {
                const context = this;
                const args = arguments;
                if (!lastRan) {
                    func.apply(context, args);
                    lastRan = Date.now();
                } else {
                    clearTimeout(lastFunc);
                    lastFunc = setTimeout(() => {
                        if ((Date.now() - lastRan) >= limit) {
                            func.apply(context, args);
                            lastRan = Date.now();
                        }
                    }, limit - (Date.now() - lastRan));
                }
            };
        }
    };

    // Event Handlers
    const handlers = {
        wallet: {
            connect: () => {
                SoundEngine.play('click');
                // Simulate wallet connection
                setTimeout(() => {
                    state.wallet.connected = true;
                    render.wallet();
                    SoundEngine.play('success');
                }, 1000);
            }
        },
        gas: {
            selectTier: (tier) => {
                SoundEngine.play('click');
                state.gas.selectedTier = tier;
                state.gas.current = state.gas[tier];
                render.gas();
            }
        },
        market: {
            selectPair: (pair) => {
                SoundEngine.play('click');
                state.market.selectedPair = pair;
                // Simulate market data update
                setTimeout(() => {
                    state.market.price = Math.random() * 1000 + 3000;
                    state.market.change24h = (Math.random() * 10 - 5).toFixed(2);
                    state.market.volume24h = Math.floor(Math.random() * 1000000000);
                    state.market.high24h = state.market.price + (Math.random() * 100);
                    state.market.low24h = state.market.price - (Math.random() * 100);
                    state.market.chartData = state.market.chartData.map((data, index) => ({
                        time: data.time,
                        price: state.market.price - (Math.random() * 100) + (index * 10),
                        volume: Math.floor(Math.random() * 300000)
                    }));
                    render.market();
                }, 500);
            },
            selectTimeframe: (timeframe) => {
                SoundEngine.play('click');
                state.market.timeframe = timeframe;
                // Simulate chart data update
                setTimeout(() => {
                    state.market.chartData = state.market.chartData.map((data, index) => ({
                        time: `${index * 4}:00`,
                        price: state.market.price - (Math.random() * 100) + (index * 10),
                        volume: Math.floor(Math.random() * 300000)
                    }));
                    render.market();
                }, 500);
            }
        },
        orderBook: {
            update: () => {
                // Simulate order book update
                state.orderBook.bids = state.orderBook.bids.map(bid => ({
                    price: bid.price - (Math.random() * 0.5),
                    amount: bid.amount - (Math.random() * 0.1),
                    total: bid.total - (Math.random() * 50)
                }));
                state.orderBook.asks = state.orderBook.asks.map(ask => ({
                    price: ask.price + (Math.random() * 0.5),
                    amount: ask.amount - (Math.random() * 0.1),
                    total: ask.total + (Math.random() * 50)
                }));
                state.orderBook.spread = state.orderBook.asks[0].price - state.orderBook.bids[0].price;
                render.orderBook();
            }
        },
        swap: {
            selectToken: (type, token) => {
                SoundEngine.play('click');
                state.swap[`${type}Token`] = token;
                // Simulate swap rate update
                setTimeout(() => {
                    state.swap.toAmount = (parseFloat(state.swap.fromAmount) * (Math.random() * 2 + 1)).toFixed(2);
                    state.swap.priceImpact = (Math.random() * 0.1).toFixed(2);
                    render.swap();
                }, 500);
            },
            updateAmount: (type, amount) => {
                state.swap[`${type}Amount`] = amount;
                // Simulate swap rate update
                setTimeout(() => {
                    state.swap.toAmount = (parseFloat(state.swap.fromAmount) * (Math.random() * 2 + 1)).toFixed(2);
                    state.swap.priceImpact = (Math.random() * 0.1).toFixed(2);
                    render.swap();
                }, 500);
            },
            execute: () => {
                SoundEngine.play('click');
                // Simulate swap execution
                setTimeout(() => {
                    const fromToken = state.wallet.tokens.find(token => token.symbol === state.swap.fromToken);
                    const toToken = state.wallet.tokens.find(token => token.symbol === state.swap.toToken);

                    if (fromToken && toToken) {
                        fromToken.balance -= parseFloat(state.swap.fromAmount);
                        toToken.balance += parseFloat(state.swap.toAmount);

                        const transaction = {
                            hash: `0x${Math.random().toString(16).substring(2, 66)}`,
                            displayHash: utils.truncateAddress(`0x${Math.random().toString(16).substring(2, 66)}`, 4),
                            type: 'Swap',
                            description: `Swapped ${state.swap.fromAmount} ${state.swap.fromToken} for ${state.swap.toAmount} ${state.swap.toToken}`,
                            amount: `-${state.swap.fromAmount} ${state.swap.fromToken}`,
                            status: 'Confirmed',
                            timestamp: Date.now(),
                            blockNumber: Math.floor(Math.random() * 10000000)
                        };

                        state.transactions.unshift(transaction);
                        state.swap.fromAmount = '0.0';
                        state.swap.toAmount = '0.0';

                        render.wallet();
                        render.swap();
                        render.transactions();
                        SoundEngine.play('success');
                    } else {
                        SoundEngine.play('error');
                    }
                }, 1000);
            }
        },
        staking: {
            claimRewards: () => {
                SoundEngine.play('click');
                // Simulate reward claiming
                setTimeout(() => {
                    const rewards = state.staking.pendingRewards;
                    state.staking.pendingRewards = 0;
                    state.staking.totalClaimed += rewards;
                    state.staking.lastClaimed = Date.now();

                    const transaction = {
                        hash: `0x${Math.random().toString(16).substring(2, 66)}`,
                        displayHash: utils.truncateAddress(`0x${Math.random().toString(16).substring(2, 66)}`, 4),
                        type: 'Claim',
                        description: 'Claimed Staking Rewards',
                        amount: `+${rewards} OPUS`,
                        status: 'Confirmed',
                        timestamp: Date.now(),
                        blockNumber: Math.floor(Math.random() * 10000000)
                    };

                    state.transactions.unshift(transaction);
                    state.wallet.balanceOpus += rewards;

                    render.staking();
                    render.wallet();
                    render.transactions();
                    SoundEngine.play('success');
                }, 1000);
            }
        },
        nfts: {
            showDetail: (nftId) => {
                SoundEngine.play('click');
                const nft = state.nfts.find(n => n.id === nftId);
                if (nft) {
                    render.nfts.detail(nft);
                }
            }
        },
        settings: {
            update: (setting, value) => {
                SoundEngine.play('click');
                state.settings[setting] = value;
                render.settings();
            }
        }
    };

    // Render Functions
    const render = {
        wallet: () => {
            if (state.wallet.connected) {
                elements.wallet.address.textContent = state.wallet.shortAddress;
                elements.wallet.balanceEth.textContent = `${utils.formatNumber(state.wallet.balanceEth, 4)} ETH`;
                elements.wallet.balanceUsdt.textContent = `${utils.formatNumber(state.wallet.balanceUsdt, 2)} USDT`;
                elements.wallet.balanceBtc.textContent = `${utils.formatNumber(state.wallet.balanceBtc, 4)} BTC`;
                elements.wallet.balanceSol.textContent = `${utils.formatNumber(state.wallet.balanceSol, 4)} SOL`;
                elements.wallet.balanceOpus.textContent = `${utils.formatNumber(state.wallet.balanceOpus, 2)} OPUS`;
                elements.wallet.network.textContent = state.wallet.networkName;
                elements.wallet.connectButton.textContent = 'Connected';
                elements.wallet.connectButton.classList.add('connected');
            } else {
                elements.wallet.address.textContent = 'Not Connected';
                elements.wallet.balanceEth.textContent = '0.0000 ETH';
                elements.wallet.balanceUsdt.textContent = '0.00 USDT';
                elements.wallet.balanceBtc.textContent = '0.0000 BTC';
                elements.wallet.balanceSol.textContent = '0.0000 SOL';
                elements.wallet.balanceOpus.textContent = '0.00 OPUS';
                elements.wallet.network.textContent = 'Not Connected';
                elements.wallet.connectButton.textContent = 'Connect Wallet';
                elements.wallet.connectButton.classList.remove('connected');
            }
        },
        gas: () => {
            elements.gas.slow.textContent = `${state.gas.slow} ${state.gas.unit}`;
            elements.gas.standard.textContent = `${state.gas.standard} ${state.gas.unit}`;
            elements.gas.fast.textContent = `${state.gas.fast} ${state.gas.unit}`;
            elements.gas.current.textContent = `${state.gas.current} ${state.gas.unit}`;
            elements.gas.unit.textContent = state.gas.unit;

            // Update selected tier styling
            document.querySelectorAll('.gas-tier').forEach(tier => {
                tier.classList.remove('selected');
            });
            document.getElementById(`gas-${state.gas.selectedTier}`).classList.add('selected');
        },
        market: () => {
            elements.market.selectedPair.textContent = state.market.selectedPair;
            elements.market.price.textContent = utils.formatCurrency(state.market.price, state.settings.currency, 2);
            elements.market.change24h.textContent = `${utils.formatPercentage(state.market.change24h / 100, 2)}`;
            elements.market.change24h.classList.toggle('positive', state.market.change24h > 0);
            elements.market.change24h.classList.toggle('negative', state.market.change24h < 0);
            elements.market.volume24h.textContent = utils.formatNumber(state.market.volume24h, 0);
            elements.market.high24h.textContent = utils.formatCurrency(state.market.high24h, state.settings.currency, 2);
            elements.market.low24h.textContent = utils.formatCurrency(state.market.low24h, state.settings.currency, 2);
            elements.market.timeframe.textContent = state.market.timeframe;

            // Render chart (simplified)
            const chartData = state.market.chartData.map(data => data.price);
            const maxPrice = Math.max(...chartData);
            const minPrice = Math.min(...chartData);
            const chartHeight = elements.market.chart.clientHeight;
            const chartWidth = elements.market.chart.clientWidth;
            const path = document.createElementNS('http://www.w3.org/2000/svg', 'path');
            const d = chartData.map((price, index) => {
                const x = (index / (chartData.length - 1)) * chartWidth;
                const y = chartHeight - ((price - minPrice) / (maxPrice - minPrice)) * chartHeight;
                return `${index === 0 ? 'M' : 'L'} ${x} ${y}`;
            }).join(' ');

            path.setAttribute('d', d);
            path.setAttribute('fill', 'none');
            path.setAttribute('stroke', '#00ffcc');
            path.setAttribute('stroke-width', '2');

            elements.market.chart.innerHTML = '';
            elements.market.chart.appendChild(path);
        },
        orderBook: () => {
            elements.orderBook.bids.innerHTML = state.orderBook.bids.map(bid => {
                return `<div class="order-book-row">
                    <span class="price positive">${utils.formatCurrency(bid.price, state.settings.currency, 2)}</span>
                    <span class="amount">${utils.formatNumber(bid.amount, 4)}</span>
                    <span class="total">${utils.formatNumber(bid.total, 2)}</span>
                </div>`;
            }).join('');

            elements.orderBook.asks.innerHTML = state.orderBook.asks.map(ask => {
                return `<div class="order-book-row">
                    <span class="price negative">${utils.formatCurrency(ask.price, state.settings.currency, 2)}</span>
                    <span class="amount">${utils.formatNumber(ask.amount, 4)}</span>
                    <span class="total">${utils.formatNumber(ask.total, 2)}</span>
                </div>`;
            }).join('');

            elements.orderBook.spread.textContent = utils.formatCurrency(state.orderBook.spread, state.settings.currency, 2);
        },
        swap: () => {
            elements.swap.fromToken.textContent = state.swap.fromToken;
            elements.swap.toToken.textContent = state.swap.toToken;
            elements.swap.fromAmount.value = state.swap.fromAmount;
            elements.swap.toAmount.textContent = state.swap.toAmount;
            elements.swap.slippage.textContent = `${state.swap.slippage}%`;
            elements.swap.priceImpact.textContent = `${state.swap.priceImpact}%`;
            elements.swap.routing.textContent = state.swap.routing;
        },
        staking: () => {
            elements.staking.stakedOpus.textContent = utils.formatNumber(state.staking.stakedOpus, 2);
            elements.staking.rewardRateApy.textContent = `${state.staking.rewardRateApy}%`;
            elements.staking.pendingRewards.textContent = utils.formatNumber(state.staking.pendingRewards, 4);
            elements.staking.totalClaimed.textContent = utils.formatNumber(state.staking.totalClaimed, 2);
            elements.staking.lockPeriodDays.textContent = state.staking.lockPeriodDays;
            elements.staking.lastClaimed.textContent = utils.formatDate(state.staking.lastClaimed, { year: 'numeric', month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit' });
        },
        nfts: {
            list: () => {
                elements.nfts.container.innerHTML = state.nfts.map(nft => {
                    return `<div class="nft-card" data-id="${nft.id}">
                        <img src="${nft.image}" alt="${nft.name}">
                        <div class="nft-info">
                            <h3>${nft.name}</h3>
                            <p class="collection">${nft.collection}</p>
                            <p class="price">${nft.price}</p>
                            <p class="rarity">Rarity: ${nft.rarity}</p>
                            <p class="rank">Rank: ${nft.rank}</p>
                        </div>
                    </div>`;
                }).join('');

                // Add event listeners to NFT cards
                document.querySelectorAll('.nft-card').forEach(card => {
                    card.addEventListener('click', () => {
                        handlers.nfts.showDetail(parseInt(card.getAttribute('data-id')));
                    });
                });
            },
            detail: (nft) => {
                elements.nfts.detail.innerHTML = `
                    <div class="nft-detail-card">
                        <img src="${nft.image}" alt="${nft.name}">
                        <div class="nft-detail-info">
                            <h2>${nft.name}</h2>
                            <p class="collection">${nft.collection}</p>
                            <p class="price">${nft.price}</p>
                            <p class="rarity">Rarity: ${nft.rarity}</p>
                            <p class="rank">Rank: ${nft.rank}</p>
                            <div class="attributes">
                                ${nft.attributes.map(attr => {
                                    return `<div class="attribute">
                                        <span class="trait">${attr.trait}</span>
                                        <span class="value">${attr.value}</span>
                                    </div>`;
                                }).join('')}
                            </div>
                            <button class="buy-button">Buy Now</button>
                        </div>
                    </div>`;
            }
        },
        transactions: () => {
            elements.transactions.container.innerHTML = state.transactions.map(tx => {
                return `<div class="transaction-row">
                    <span class="hash">${tx.displayHash}</span>
                    <span class="type">${tx.type}</span>
                    <span class="description">${tx.description}</span>
                    <span class="amount">${tx.amount}</span>
                    <span class="status ${tx.status.toLowerCase()}">${tx.status}</span>
                    <span class="timestamp">${utils.formatDate(tx.timestamp, { hour: '2-digit', minute: '2-digit' })}</span>
                    <span class="block-number">${tx.blockNumber}</span>
                </div>`;
            }).join('');
        },
        settings: () => {
            elements.settings.theme.value = state.settings.theme;
            elements.settings.currency.value = state.settings.currency;
            elements.settings.language.value = state.settings.language;
            elements.settings.slippageTolerance.value = state.settings.slippageTolerance;
            elements.settings.enableSounds.checked = state.settings.enableSounds;
            elements.settings.autoRefreshInterval.value = state.settings.autoRefreshInterval;
        },
        all: () => {
            render.wallet();
            render.gas();
            render.market();
            render.orderBook();
            render.swap();
            render.staking();
            render.nfts.list();
            render.transactions();
            render.settings();
        }
    };

    // Initialize Application
    const init = () => {
        // Initialize Sound Engine
        SoundEngine.init();

        // Set up event listeners
        elements.wallet.connectButton.addEventListener('click', handlers.wallet.connect);
        document.querySelectorAll('.gas-tier').forEach(tier => {
            tier.addEventListener('click', () => {
                handlers.gas.selectTier(tier.getAttribute('data-tier'));
            });
        });
        document.querySelectorAll('.market-pair').forEach(pair => {
            pair.addEventListener('click', () => {
                handlers.market.selectPair(pair.getAttribute('data-pair'));
            });
        });
        document.querySelectorAll('.market-timeframe').forEach(timeframe => {
            timeframe.addEventListener('click', () => {
                handlers.market.selectTimeframe(timeframe.getAttribute('data-timeframe'));
            });
        });
        document.querySelectorAll('.swap-token-selector').forEach(selector => {
            selector.addEventListener('change', (e) => {
                handlers.swap.selectToken(selector.getAttribute('data-type'), e.target.value);
            });
        });
        elements.swap.fromAmount.addEventListener('input', utils.debounce((e) => {
            handlers.swap.updateAmount('from', e.target.value);
        }, 500));
        elements.swap.swapButton.addEventListener('click', handlers.swap.execute);
        elements.staking.claimButton.addEventListener('click', handlers.staking.claimRewards);
        elements.settings.theme.addEventListener('change', (e) => {
            handlers.settings.update('theme', e.target.value);
        });
        elements.settings.currency.addEventListener('change', (e) => {
            handlers.settings.update('currency', e.target.value);
        });
        elements.settings.language.addEventListener('change', (e) => {
            handlers.settings.update('language', e.target.value);
        });
        elements.settings.slippageTolerance.addEventListener('change', (e) => {
            handlers.settings.update('slippageTolerance', e.target.value);
        });
        elements.settings.enableSounds.addEventListener('change', (e) => {
            handlers.settings.update('enableSounds', e.target.checked);
        });
        elements.settings.autoRefreshInterval.addEventListener('change', (e) => {
            handlers.settings.update('autoRefreshInterval', e.target.value);
        });

        // Initial render
        render.all();

        // Set up auto-refresh for order book
        setInterval(handlers.orderBook.update, state.settings.autoRefreshInterval);
    };

    // Start the application
    init();
})();