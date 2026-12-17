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
            tokens: document.getElementById('wallet-tokens')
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
            button: document.getElementById('swap-button')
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

    // Initialize the application
    function init() {
        // Initialize sound engine
        SoundEngine.init();

        // Load initial state
        loadState();

        // Set up event listeners
        setupEventListeners();

        // Start auto-refresh
        startAutoRefresh();
    }

    // Load state into the UI
    function loadState() {
        // Wallet
        elements.wallet.address.textContent = state.wallet.shortAddress;
        elements.wallet.balanceEth.textContent = state.wallet.balanceEth.toFixed(4);
        elements.wallet.balanceUsdt.textContent = state.wallet.balanceUsdt.toFixed(2);
        elements.wallet.balanceBtc.textContent = state.wallet.balanceBtc.toFixed(4);
        elements.wallet.balanceSol.textContent = state.wallet.balanceSol.toFixed(2);
        elements.wallet.balanceOpus.textContent = state.wallet.balanceOpus.toFixed(2);
        elements.wallet.network.textContent = state.wallet.networkName;

        // Gas
        elements.gas.slow.textContent = state.gas.slow;
        elements.gas.standard.textContent = state.gas.standard;
        elements.gas.fast.textContent = state.gas.fast;
        elements.gas.current.textContent = state.gas.current;
        elements.gas.unit.textContent = state.gas.unit;

        // Market
        elements.market.selectedPair.textContent = state.market.selectedPair;
        elements.market.price.textContent = state.market.price.toFixed(2);
        elements.market.change24h.textContent = `${state.market.change24h.toFixed(2)}%`;
        elements.market.volume24h.textContent = formatVolume(state.market.volume24h);
        elements.market.high24h.textContent = state.market.high24h.toFixed(2);
        elements.market.low24h.textContent = state.market.low24h.toFixed(2);
        elements.market.timeframe.textContent = state.market.timeframe;

        // Order Book
        updateOrderBook();

        // Swap
        elements.swap.fromToken.textContent = state.swap.fromToken;
        elements.swap.toToken.textContent = state.swap.toToken;
        elements.swap.fromAmount.value = state.swap.fromAmount;
        elements.swap.toAmount.textContent = state.swap.toAmount;
        elements.swap.slippage.textContent = `${state.swap.slippage}%`;
        elements.swap.priceImpact.textContent = `${state.swap.priceImpact}%`;
        elements.swap.routing.textContent = state.swap.routing;

        // Staking
        elements.staking.stakedOpus.textContent = state.staking.stakedOpus.toFixed(2);
        elements.staking.rewardRateApy.textContent = `${state.staking.rewardRateApy}%`;
        elements.staking.pendingRewards.textContent = state.staking.pendingRewards.toFixed(4);
        elements.staking.totalClaimed.textContent = state.staking.totalClaimed.toFixed(2);
        elements.staking.lockPeriodDays.textContent = state.staking.lockPeriodDays;
        elements.staking.lastClaimed.textContent = formatTimeAgo(state.staking.lastClaimed);

        // NFTs
        updateNFTs();

        // Transactions
        updateTransactions();

        // Settings
        elements.settings.theme.value = state.settings.theme;
        elements.settings.currency.value = state.settings.currency;
        elements.settings.language.value = state.settings.language;
        elements.settings.slippageTolerance.value = state.settings.slippageTolerance;
        elements.settings.enableSounds.checked = state.settings.enableSounds;
        elements.settings.autoRefreshInterval.value = state.settings.autoRefreshInterval;
    }

    // Update the order book UI
    function updateOrderBook() {
        // Clear existing entries
        elements.orderBook.bids.innerHTML = '';
        elements.orderBook.asks.innerHTML = '';

        // Add bids
        state.orderBook.bids.forEach(bid => {
            const bidElement = document.createElement('div');
            bidElement.className = 'order-book-entry bid';
            bidElement.innerHTML = `
                <span class="price">${bid.price.toFixed(2)}</span>
                <span class="amount">${bid.amount.toFixed(4)}</span>
                <span class="total">${bid.total.toFixed(2)}</span>
            `;
            elements.orderBook.bids.appendChild(bidElement);
        });

        // Add asks
        state.orderBook.asks.forEach(ask => {
            const askElement = document.createElement('div');
            askElement.className = 'order-book-entry ask';
            askElement.innerHTML = `
                <span class="price">${ask.price.toFixed(2)}</span>
                <span class="amount">${ask.amount.toFixed(4)}</span>
                <span class="total">${ask.total.toFixed(2)}</span>
            `;
            elements.orderBook.asks.appendChild(askElement);
        });

        // Update spread
        elements.orderBook.spread.textContent = state.orderBook.spread.toFixed(2);
    }

    // Update the NFTs UI
    function updateNFTs() {
        // Clear existing NFTs
        elements.nfts.container.innerHTML = '';

        // Add NFTs
        state.nfts.forEach(nft => {
            const nftElement = document.createElement('div');
            nftElement.className = 'nft-card';
            nftElement.innerHTML = `
                <img src="${nft.image}" alt="${nft.name}">
                <div class="nft-info">
                    <h3>${nft.name}</h3>
                    <p class="collection">${nft.collection}</p>
                    <p class="price">${nft.price}</p>
                    <p class="rarity">Rarity: ${nft.rarity}</p>
                    <p class="rank">Rank: ${nft.rank}</p>
                </div>
            `;
            nftElement.addEventListener('click', () => showNFTDetail(nft));
            elements.nfts.container.appendChild(nftElement);
        });
    }

    // Show NFT detail
    function showNFTDetail(nft) {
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
                        ${nft.attributes.map(attr => `
                            <div class="attribute">
                                <span class="trait">${attr.trait}</span>
                                <span class="value">${attr.value}</span>
                            </div>
                        `).join('')}
                    </div>
                    <button class="buy-button">Buy Now</button>
                </div>
            </div>
        `;
        elements.nfts.detail.style.display = 'block';
    }

    // Update the transactions UI
    function updateTransactions() {
        // Clear existing transactions
        elements.transactions.container.innerHTML = '';

        // Add transactions
        state.transactions.forEach(tx => {
            const txElement = document.createElement('div');
            txElement.className = `transaction ${tx.status.toLowerCase()}`;
            txElement.innerHTML = `
                <div class="tx-type">${tx.type}</div>
                <div class="tx-description">${tx.description}</div>
                <div class="tx-amount">${tx.amount}</div>
                <div class="tx-status">${tx.status}</div>
                <div class="tx-time">${formatTimeAgo(tx.timestamp)}</div>
            `;
            elements.transactions.container.appendChild(txElement);
        });
    }

    // Format volume for display
    function formatVolume(volume) {
        if (volume >= 1000000) {
            return `${(volume / 1000000).toFixed(2)}M`;
        } else if (volume >= 1000) {
            return `${(volume / 1000).toFixed(2)}K`;
        } else {
            return volume.toFixed(2);
        }
    }

    // Format time ago for display
    function formatTimeAgo(timestamp) {
        const now = Date.now();
        const diff = now - timestamp;

        if (diff < 60000) {
            return 'Just now';
        } else if (diff < 3600000) {
            const minutes = Math.floor(diff / 60000);
            return `${minutes} minute${minutes !== 1 ? 's' : ''} ago`;
        } else if (diff < 86400000) {
            const hours = Math.floor(diff / 3600000);
            return `${hours} hour${hours !== 1 ? 's' : ''} ago`;
        } else {
            const days = Math.floor(diff / 86400000);
            return `${days} day${days !== 1 ? 's' : ''} ago`;
        }
    }

    // Set up event listeners
    function setupEventListeners() {
        // Wallet
        elements.wallet.address.addEventListener('click', () => {
            SoundEngine.play('click');
            copyToClipboard(state.wallet.address);
            showNotification('Address copied to clipboard');
        });

        // Gas
        elements.gas.slow.addEventListener('click', () => setGasTier('slow'));
        elements.gas.standard.addEventListener('click', () => setGasTier('standard'));
        elements.gas.fast.addEventListener('click', () => setGasTier('fast'));

        // Market
        elements.market.selectedPair.addEventListener('click', () => {
            SoundEngine.play('click');
            // TODO: Implement pair selection
        });

        elements.market.timeframe.addEventListener('click', () => {
            SoundEngine.play('click');
            // TODO: Implement timeframe selection
        });

        // Swap
        elements.swap.fromToken.addEventListener('click', () => {
            SoundEngine.play('click');
            // TODO: Implement token selection
        });

        elements.swap.toToken.addEventListener('click', () => {
            SoundEngine.play('click');
            // TODO: Implement token selection
        });

        elements.swap.fromAmount.addEventListener('input', () => {
            // TODO: Implement amount calculation
        });

        elements.swap.button.addEventListener('click', () => {
            SoundEngine.play('click');
            // TODO: Implement swap functionality
        });

        // Staking
        elements.staking.claimButton.addEventListener('click', () => {
            SoundEngine.play('click');
            // TODO: Implement claim functionality
        });

        // Settings
        elements.settings.theme.addEventListener('change', (e) => {
            state.settings.theme = e.target.value;
            document.documentElement.setAttribute('data-theme', state.settings.theme);
        });

        elements.settings.currency.addEventListener('change', (e) => {
            state.settings.currency = e.target.value;
            // TODO: Update currency display
        });

        elements.settings.language.addEventListener('change', (e) => {
            state.settings.language = e.target.value;
            // TODO: Update language
        });

        elements.settings.slippageTolerance.addEventListener('change', (e) => {
            state.settings.slippageTolerance = parseFloat(e.target.value);
            state.swap.slippage = state.settings.slippageTolerance;
            elements.swap.slippage.textContent = `${state.swap.slippage}%`;
        });

        elements.settings.enableSounds.addEventListener('change', (e) => {
            state.settings.enableSounds = e.target.checked;
        });

        elements.settings.autoRefreshInterval.addEventListener('change', (e) => {
            state.settings.autoRefreshInterval = parseInt(e.target.value);
            stopAutoRefresh();
            startAutoRefresh();
        });
    }

    // Set gas tier
    function setGasTier(tier) {
        SoundEngine.play('click');
        state.gas.selectedTier = tier;
        state.gas.current = state.gas[tier];
        elements.gas.current.textContent = state.gas.current;
        showNotification(`Gas tier set to ${tier}`);
    }

    // Copy to clipboard
    function copyToClipboard(text) {
        navigator.clipboard.writeText(text).then(() => {
            console.log('Text copied to clipboard');
        }).catch(err => {
            console.error('Failed to copy text: ', err);
        });
    }

    // Show notification
    function showNotification(message) {
        const notification = document.createElement('div');
        notification.className = 'notification';
        notification.textContent = message;
        document.body.appendChild(notification);

        setTimeout(() => {
            notification.classList.add('show');
        }, 10);

        setTimeout(() => {
            notification.classList.remove('show');
            setTimeout(() => {
                document.body.removeChild(notification);
            }, 300);
        }, 3000);
    }

    // Start auto-refresh
    let autoRefreshInterval;
    function startAutoRefresh() {
        if (autoRefreshInterval) {
            clearInterval(autoRefreshInterval);
        }
        autoRefreshInterval = setInterval(() => {
            // TODO: Implement data refresh
            console.log('Auto-refreshing data...');
        }, state.settings.autoRefreshInterval);
    }

    // Stop auto-refresh
    function stopAutoRefresh() {
        if (autoRefreshInterval) {
            clearInterval(autoRefreshInterval);
        }
    }

    // Initialize the application when the DOM is loaded
    document.addEventListener('DOMContentLoaded', init);
})();