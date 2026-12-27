-- ============================================================================
-- MAGNUM OPUS // Multi-Chain DeFi, NFT & Web3 Nexus Platform
-- PostgreSQL Production Schema Definition
-- ============================================================================

-- -----------------------------------------------------------------------------
-- 0. Extensions & Settings
-- -----------------------------------------------------------------------------
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- -----------------------------------------------------------------------------
-- 1. Enumerations & Custom Domain Types
-- -----------------------------------------------------------------------------
DO $$ BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'tx_status') THEN
        CREATE TYPE tx_status AS ENUM ('pending', 'submitted', 'confirmed', 'failed', 'reverted', 'dropped');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'tx_type') THEN
        CREATE TYPE tx_type AS ENUM (
            'transfer', 'swap', 'stake', 'unstake', 'deposit', 'withdraw',
            'mint', 'burn', 'liquidation', 'bridge', 'borrow', 'repay', 'claim_rewards'
        );
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'order_side') THEN
        CREATE TYPE order_side AS ENUM ('buy', 'sell');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'order_type') THEN
        CREATE TYPE order_type AS ENUM ('limit', 'market', 'stop_loss', 'take_profit');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'order_status') THEN
        CREATE TYPE order_status AS ENUM ('open', 'filled', 'partially_filled', 'cancelled', 'expired');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'position_status') THEN
        CREATE TYPE position_status AS ENUM ('active', 'closed', 'liquidated');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'lending_action') THEN
        CREATE TYPE lending_action AS ENUM ('supply', 'borrow', 'repay', 'withdraw', 'liquidate');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'proposal_status') THEN
        CREATE TYPE proposal_status AS ENUM ('draft', 'active', 'succeeded', 'defeated', 'executed', 'cancelled');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'bridge_status') THEN
        CREATE TYPE bridge_status AS ENUM ('initiated', 'pending_lock', 'verified', 'completed', 'failed', 'refunded');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'nft_rarity') THEN
        CREATE TYPE nft_rarity AS ENUM ('common', 'uncommon', 'rare', 'epic', 'legendary', 'mythic');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'pool_status') THEN
        CREATE TYPE pool_status AS ENUM ('active', 'paused', 'retired');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'vote_power') THEN
        CREATE TYPE vote_power AS ENUM ('yes', 'no', 'abstain');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'chain_family') THEN
        CREATE TYPE chain_family AS ENUM ('evm', 'solana', 'bitcoin', 'substrate', 'cosmos');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'auction_type') THEN
        CREATE TYPE auction_type AS ENUM ('fixed_price', 'english_auction', 'dutch_auction');
    END IF;
END $$;

-- -----------------------------------------------------------------------------
-- 2. Core Helper Functions
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION set_updated_at()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION generate_tx_id()
RETURNS VARCHAR AS $$
BEGIN
    RETURN 'TX-' || UPPER(SUBSTRING(MD5(CAST(NOW() AS TEXT) || CAST(RANDOM() AS TEXT)) FROM 1 FOR 16));
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION generate_wallet_id()
RETURNS VARCHAR AS $$
BEGIN
    RETURN 'WALLET-' || UPPER(SUBSTRING(MD5(CAST(NOW() AS TEXT) || CAST(RANDOM() AS TEXT)) FROM 1 FOR 16));
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION generate_nft_id()
RETURNS VARCHAR AS $$
BEGIN
    RETURN 'NFT-' || UPPER(SUBSTRING(MD5(CAST(NOW() AS TEXT) || CAST(RANDOM() AS TEXT)) FROM 1 FOR 16));
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION generate_pool_id()
RETURNS VARCHAR AS $$
BEGIN
    RETURN 'POOL-' || UPPER(SUBSTRING(MD5(CAST(NOW() AS TEXT) || CAST(RANDOM() AS TEXT)) FROM 1 FOR 16));
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION generate_proposal_id()
RETURNS VARCHAR AS $$
BEGIN
    RETURN 'PROP-' || UPPER(SUBSTRING(MD5(CAST(NOW() AS TEXT) || CAST(RANDOM() AS TEXT)) FROM 1 FOR 16));
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION generate_bridge_id()
RETURNS VARCHAR AS $$
BEGIN
    RETURN 'BRIDGE-' || UPPER(SUBSTRING(MD5(CAST(NOW() AS TEXT) || CAST(RANDOM() AS TEXT)) FROM 1 FOR 16));
END;
$$ LANGUAGE plpgsql;

-- Function to create a new monthly partition for the transactions table.
CREATE OR REPLACE FUNCTION create_monthly_tx_partition(p_year INT, p_month INT)
RETURNS VOID AS $$
DECLARE
    start_date DATE := make_date(p_year, p_month, 1);
    end_date   DATE := (start_date + INTERVAL '1 month')::DATE;
    part_name  TEXT := format('transactions_%s_%02s', p_year, p_month);
    sql        TEXT;
BEGIN
    sql := format(
        'CREATE TABLE IF NOT EXISTS %I PARTITION OF transactions FOR VALUES FROM (%L) TO (%L);',
        part_name,
        start_date,
        end_date
    );
    EXECUTE sql;
END;
$$ LANGUAGE plpgsql;

-- -----------------------------------------------------------------------------
-- 3. Core Users, Authentication & Sessions
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS users (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    email VARCHAR(255) NOT NULL UNIQUE,
    password_hash VARCHAR(255) NOT NULL,
    full_name VARCHAR(255),
    status VARCHAR(20) NOT NULL DEFAULT 'active',
    is_verified BOOLEAN NOT NULL DEFAULT FALSE,
    verification_token VARCHAR(255),
    verification_expires TIMESTAMPTZ,
    two_factor_enabled BOOLEAN NOT NULL DEFAULT FALSE,
    two_factor_secret VARCHAR(255),
    backup_codes TEXT[],
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb,
    CONSTRAINT chk_user_status CHECK (status IN ('active', 'suspended', 'deleted', 'verified'))
);

DROP TRIGGER IF EXISTS trg_users_updated_at ON users;
CREATE TRIGGER trg_users_updated_at
BEFORE UPDATE ON users
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

CREATE TABLE IF NOT EXISTS user_sessions (
    session_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    ip_address VARCHAR(45),
    user_agent TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    expires_at TIMESTAMPTZ,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    metadata JSONB DEFAULT '{}'::jsonb
);

-- -----------------------------------------------------------------------------
-- 4. Wallets & Transactions
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS wallets (
    id VARCHAR(255) PRIMARY KEY DEFAULT generate_wallet_id(),
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    chain_family chain_family NOT NULL,
    address VARCHAR(255) NOT NULL,
    public_key TEXT,
    private_key_encrypted TEXT,
    is_default BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb,
    CONSTRAINT unique_wallet_address UNIQUE (chain_family, address)
);

DROP TRIGGER IF EXISTS trg_wallets_updated_at ON wallets;
CREATE TRIGGER trg_wallets_updated_at
BEFORE UPDATE ON wallets
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

CREATE TABLE IF NOT EXISTS transactions (
    id VARCHAR(255) PRIMARY KEY DEFAULT generate_tx_id(),
    wallet_id VARCHAR(255) NOT NULL REFERENCES wallets(id) ON DELETE CASCADE,
    tx_hash VARCHAR(255),
    tx_type tx_type NOT NULL,
    status tx_status NOT NULL DEFAULT 'pending',
    from_address VARCHAR(255),
    to_address VARCHAR(255),
    amount DECIMAL(38,18),
    fee DECIMAL(38,18),
    nonce BIGINT,
    gas_limit BIGINT,
    gas_price DECIMAL(38,18),
    data BYTEA,
    block_number BIGINT,
    block_hash VARCHAR(255),
    transaction_index BIGINT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb
) PARTITION BY RANGE (created_at);

DROP TRIGGER IF EXISTS trg_transactions_updated_at ON transactions;
CREATE TRIGGER trg_transactions_updated_at
BEFORE UPDATE ON transactions
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

-- -----------------------------------------------------------------------------
-- 5. NFTs & Collections
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS nft_collections (
    id VARCHAR(255) PRIMARY KEY DEFAULT generate_nft_id(),
    name VARCHAR(255) NOT NULL,
    symbol VARCHAR(255) NOT NULL,
    description TEXT,
    image_url VARCHAR(255),
    external_link VARCHAR(255),
    seller_fee_basis_points INT,
    fee_recipient VARCHAR(255),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb,
    CONSTRAINT unique_collection_name UNIQUE (name)
);

DROP TRIGGER IF EXISTS trg_nft_collections_updated_at ON nft_collections;
CREATE TRIGGER trg_nft_collections_updated_at
BEFORE UPDATE ON nft_collections
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

CREATE TABLE IF NOT EXISTS nfts (
    id VARCHAR(255) PRIMARY KEY DEFAULT generate_nft_id(),
    collection_id VARCHAR(255) REFERENCES nft_collections(id) ON DELETE CASCADE,
    token_id VARCHAR(255) NOT NULL,
    name VARCHAR(255) NOT NULL,
    description TEXT,
    image_url VARCHAR(255),
    external_url VARCHAR(255),
    attributes JSONB,
    rarity nft_rarity,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb,
    CONSTRAINT unique_nft_token UNIQUE (collection_id, token_id)
);

DROP TRIGGER IF EXISTS trg_nfts_updated_at ON nfts;
CREATE TRIGGER trg_nfts_updated_at
BEFORE UPDATE ON nfts
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

CREATE TABLE IF NOT EXISTS nft_owners (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    nft_id VARCHAR(255) NOT NULL REFERENCES nfts(id) ON DELETE CASCADE,
    owner_address VARCHAR(255) NOT NULL,
    balance DECIMAL(38,18) NOT NULL DEFAULT 1,
    acquired_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb,
    CONSTRAINT unique_nft_owner UNIQUE (nft_id, owner_address)
);

DROP TRIGGER IF EXISTS trg_nft_owners_updated_at ON nft_owners;
CREATE TRIGGER trg_nft_owners_updated_at
BEFORE UPDATE ON nft_owners
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

-- -----------------------------------------------------------------------------
-- 6. DeFi Pools & Liquidity
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS defi_pools (
    id VARCHAR(255) PRIMARY KEY DEFAULT generate_pool_id(),
    name VARCHAR(255) NOT NULL,
    description TEXT,
    status pool_status NOT NULL DEFAULT 'active',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb,
    CONSTRAINT unique_pool_name UNIQUE (name)
);

DROP TRIGGER IF EXISTS trg_defi_pools_updated_at ON defi_pools;
CREATE TRIGGER trg_defi_pools_updated_at
BEFORE UPDATE ON defi_pools
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

CREATE TABLE IF NOT EXISTS pool_tokens (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    pool_id VARCHAR(255) NOT NULL REFERENCES defi_pools(id) ON DELETE CASCADE,
    token_address VARCHAR(255) NOT NULL,
    token_name VARCHAR(255) NOT NULL,
    token_symbol VARCHAR(255) NOT NULL,
    token_decimals INT NOT NULL,
    weight DECIMAL(38,18) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb,
    CONSTRAINT unique_pool_token UNIQUE (pool_id, token_address)
);

DROP TRIGGER IF EXISTS trg_pool_tokens_updated_at ON pool_tokens;
CREATE TRIGGER trg_pool_tokens_updated_at
BEFORE UPDATE ON pool_tokens
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

CREATE TABLE IF NOT EXISTS pool_liquidity (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    pool_id VARCHAR(255) NOT NULL REFERENCES defi_pools(id) ON DELETE CASCADE,
    provider_address VARCHAR(255) NOT NULL,
    token_address VARCHAR(255) NOT NULL,
    amount DECIMAL(38,18) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb,
    CONSTRAINT unique_pool_liquidity UNIQUE (pool_id, provider_address, token_address)
);

DROP TRIGGER IF EXISTS trg_pool_liquidity_updated_at ON pool_liquidity;
CREATE TRIGGER trg_pool_liquidity_updated_at
BEFORE UPDATE ON pool_liquidity
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

-- -----------------------------------------------------------------------------
-- 7. Orders & Trading
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS orders (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    wallet_id VARCHAR(255) NOT NULL REFERENCES wallets(id) ON DELETE CASCADE,
    order_type order_type NOT NULL,
    order_side order_side NOT NULL,
    status order_status NOT NULL DEFAULT 'open',
    token_in VARCHAR(255) NOT NULL,
    token_out VARCHAR(255) NOT NULL,
    amount_in DECIMAL(38,18) NOT NULL,
    amount_out DECIMAL(38,18),
    price DECIMAL(38,18),
    filled_amount DECIMAL(38,18) NOT NULL DEFAULT 0,
    expires_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb
);

DROP TRIGGER IF EXISTS trg_orders_updated_at ON orders;
CREATE TRIGGER trg_orders_updated_at
BEFORE UPDATE ON orders
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

CREATE TABLE IF NOT EXISTS order_fills (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    order_id UUID NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
    tx_id VARCHAR(255) NOT NULL REFERENCES transactions(id) ON DELETE CASCADE,
    filled_amount DECIMAL(38,18) NOT NULL,
    price DECIMAL(38,18) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb
);

-- -----------------------------------------------------------------------------
-- 8. Lending & Borrowing
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS lending_positions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    wallet_id VARCHAR(255) NOT NULL REFERENCES wallets(id) ON DELETE CASCADE,
    token_address VARCHAR(255) NOT NULL,
    action lending_action NOT NULL,
    amount DECIMAL(38,18) NOT NULL,
    status position_status NOT NULL DEFAULT 'active',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb
);

DROP TRIGGER IF EXISTS trg_lending_positions_updated_at ON lending_positions;
CREATE TRIGGER trg_lending_positions_updated_at
BEFORE UPDATE ON lending_positions
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

-- -----------------------------------------------------------------------------
-- 9. Governance & Proposals
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS governance_proposals (
    id VARCHAR(255) PRIMARY KEY DEFAULT generate_proposal_id(),
    title VARCHAR(255) NOT NULL,
    description TEXT NOT NULL,
    proposer_address VARCHAR(255) NOT NULL,
    status proposal_status NOT NULL DEFAULT 'draft',
    start_time TIMESTAMPTZ NOT NULL,
    end_time TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb
);

DROP TRIGGER IF EXISTS trg_governance_proposals_updated_at ON governance_proposals;
CREATE TRIGGER trg_governance_proposals_updated_at
BEFORE UPDATE ON governance_proposals
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

CREATE TABLE IF NOT EXISTS proposal_votes (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    proposal_id VARCHAR(255) NOT NULL REFERENCES governance_proposals(id) ON DELETE CASCADE,
    voter_address VARCHAR(255) NOT NULL,
    vote_power vote_power NOT NULL,
    weight DECIMAL(38,18) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb,
    CONSTRAINT unique_proposal_vote UNIQUE (proposal_id, voter_address)
);

-- -----------------------------------------------------------------------------
-- 10. Cross-Chain Bridging
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS cross_chain_bridges (
    id VARCHAR(255) PRIMARY KEY DEFAULT generate_bridge_id(),
    from_chain chain_family NOT NULL,
    to_chain chain_family NOT NULL,
    from_address VARCHAR(255) NOT NULL,
    to_address VARCHAR(255) NOT NULL,
    token_address VARCHAR(255) NOT NULL,
    amount DECIMAL(38,18) NOT NULL,
    status bridge_status NOT NULL DEFAULT 'initiated',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb
);

DROP TRIGGER IF EXISTS trg_cross_chain_bridges_updated_at ON cross_chain_bridges;
CREATE TRIGGER trg_cross_chain_bridges_updated_at
BEFORE UPDATE ON cross_chain_bridges
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

-- -----------------------------------------------------------------------------
-- 11. Auctions
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS auctions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    nft_id VARCHAR(255) NOT NULL REFERENCES nfts(id) ON DELETE CASCADE,
    auction_type auction_type NOT NULL,
    start_price DECIMAL(38,18) NOT NULL,
    end_price DECIMAL(38,18),
    duration INTERVAL NOT NULL,
    start_time TIMESTAMPTZ NOT NULL,
    end_time TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb
);

DROP TRIGGER IF EXISTS trg_auctions_updated_at ON auctions;
CREATE TRIGGER trg_auctions_updated_at
BEFORE UPDATE ON auctions
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

CREATE TABLE IF NOT EXISTS auction_bids (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    auction_id UUID NOT NULL REFERENCES auctions(id) ON DELETE CASCADE,
    bidder_address VARCHAR(255) NOT NULL,
    amount DECIMAL(38,18) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb
);

-- -----------------------------------------------------------------------------
-- 12. Indexes for Performance Optimization
-- -----------------------------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_users_email ON users(email);
CREATE INDEX IF NOT EXISTS idx_user_sessions_user_id ON user_sessions(user_id);
CREATE INDEX IF NOT EXISTS idx_wallets_user_id ON wallets(user_id);
CREATE INDEX IF NOT EXISTS idx_wallets_chain_family_address ON wallets(chain_family, address);
CREATE INDEX IF NOT EXISTS idx_transactions_wallet_id ON transactions(wallet_id);
CREATE INDEX IF NOT EXISTS idx_transactions_status ON transactions(status);
CREATE INDEX IF NOT EXISTS idx_transactions_created_at ON transactions(created_at);
CREATE INDEX IF NOT EXISTS idx_nft_collections_name ON nft_collections(name);
CREATE INDEX IF NOT EXISTS idx_nfts_collection_id ON nfts(collection_id);
CREATE INDEX IF NOT EXISTS idx_nfts_token_id ON nfts(token_id);
CREATE INDEX IF NOT EXISTS idx_nft_owners_nft_id ON nft_owners(nft_id);
CREATE INDEX IF NOT EXISTS idx_nft_owners_owner_address ON nft_owners(owner_address);
CREATE INDEX IF NOT EXISTS idx_defi_pools_name ON defi_pools(name);
CREATE INDEX IF NOT EXISTS idx_pool_tokens_pool_id ON pool_tokens(pool_id);
CREATE INDEX IF NOT EXISTS idx_pool_tokens_token_address ON pool_tokens(token_address);
CREATE INDEX IF NOT EXISTS idx_pool_liquidity_pool_id ON pool_liquidity(pool_id);
CREATE INDEX IF NOT EXISTS idx_pool_liquidity_provider_address ON pool_liquidity(provider_address);
CREATE INDEX IF NOT EXISTS idx_orders_wallet_id ON orders(wallet_id);
CREATE INDEX IF NOT EXISTS idx_orders_status ON orders(status);
CREATE INDEX IF NOT EXISTS idx_order_fills_order_id ON order_fills(order_id);
CREATE INDEX IF NOT EXISTS idx_lending_positions_wallet_id ON lending_positions(wallet_id);
CREATE INDEX IF NOT EXISTS idx_lending_positions_status ON lending_positions(status);
CREATE INDEX IF NOT EXISTS idx_governance_proposals_status ON governance_proposals(status);
CREATE INDEX IF NOT EXISTS idx_proposal_votes_proposal_id ON proposal_votes(proposal_id);
CREATE INDEX IF NOT EXISTS idx_cross_chain_bridges_status ON cross_chain_bridges(status);
CREATE INDEX IF NOT EXISTS idx_auctions_nft_id ON auctions(nft_id);
CREATE INDEX IF NOT EXISTS idx_auction_bids_auction_id ON auction_bids(auction_id);

-- -----------------------------------------------------------------------------
-- 13. Views for Simplified Queries
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW user_wallets AS
SELECT
    u.id AS user_id,
    u.email,
    u.full_name,
    w.id AS wallet_id,
    w.chain_family,
    w.address,
    w.is_default
FROM
    users u
JOIN
    wallets w ON u.id = w.user_id;

CREATE OR REPLACE VIEW wallet_transactions AS
SELECT
    w.id AS wallet_id,
    w.chain_family,
    w.address,
    t.id AS transaction_id,
    t.tx_hash,
    t.tx_type,
    t.status,
    t.from_address,
    t.to_address,
    t.amount,
    t.fee,
    t.created_at
FROM
    wallets w
JOIN
    transactions t ON w.id = t.wallet_id;

CREATE OR REPLACE VIEW nft_collection_details AS
SELECT
    nc.id AS collection_id,
    nc.name AS collection_name,
    nc.symbol,
    nc.description,
    nc.image_url,
    nc.external_link,
    nc.seller_fee_basis_points,
    nc.fee_recipient,
    COUNT(n.id) AS total_nfts
FROM
    nft_collections nc
LEFT JOIN
    nfts n ON nc.id = n.collection_id
GROUP BY
    nc.id, nc.name, nc.symbol, nc.description, nc.image_url, nc.external_link, nc.seller_fee_basis_points, nc.fee_recipient;

CREATE OR REPLACE VIEW nft_owner_details AS
SELECT
    n.id AS nft_id,
    n.name AS nft_name,
    n.description AS nft_description,
    n.image_url AS nft_image_url,
    n.rarity,
    nc.id AS collection_id,
    nc.name AS collection_name,
    no.owner_address,
    no.balance,
    no.acquired_at
FROM
    nfts n
JOIN
    nft_collections nc ON n.collection_id = nc.id
JOIN
    nft_owners no ON n.id = no.nft_id;

CREATE OR REPLACE VIEW defi_pool_details AS
SELECT
    dp.id AS pool_id,
    dp.name AS pool_name,
    dp.description AS pool_description,
    dp.status,
    pt.token_address,
    pt.token_name,
    pt.token_symbol,
    pt.token_decimals,
    pt.weight
FROM
    defi_pools dp
JOIN
    pool_tokens pt ON dp.id = pt.pool_id;

CREATE OR REPLACE VIEW pool_liquidity_details AS
SELECT
    dp.id AS pool_id,
    dp.name AS pool_name,
    pl.provider_address,
    pl.token_address,
    pl.amount,
    pt.token_name,
    pt.token_symbol,
    pt.token_decimals
FROM
    defi_pools dp
JOIN
    pool_liquidity pl ON dp.id = pl.pool_id
JOIN
    pool_tokens pt ON dp.id = pt.pool_id AND pl.token_address = pt.token_address;

CREATE OR REPLACE VIEW order_details AS
SELECT
    o.id AS order_id,
    o.wallet_id,
    o.order_type,
    o.order_side,
    o.status,
    o.token_in,
    o.token_out,
    o.amount_in,
    o.amount_out,
    o.price,
    o.filled_amount,
    o.expires_at,
    o.created_at,
    w.address AS wallet_address
FROM
    orders o
JOIN
    wallets w ON o.wallet_id = w.id;

CREATE OR REPLACE VIEW lending_position_details AS
SELECT
    lp.id AS position_id,
    lp.wallet_id,
    lp.token_address,
    lp.action,
    lp.amount,
    lp.status,
    lp.created_at,
    w.address AS wallet_address
FROM
    lending_positions lp
JOIN
    wallets w ON lp.wallet_id = w.id;

CREATE OR REPLACE VIEW governance_proposal_details AS
SELECT
    gp.id AS proposal_id,
    gp.title,
    gp.description,
    gp.proposer_address,
    gp.status,
    gp.start_time,
    gp.end_time,
    gp.created_at,
    COUNT(pv.id) AS total_votes,
    SUM(CASE WHEN pv.vote_power = 'yes' THEN pv.weight ELSE 0 END) AS yes_votes,
    SUM(CASE WHEN pv.vote_power = 'no' THEN pv.weight ELSE 0 END) AS no_votes,
    SUM(CASE WHEN pv.vote_power = 'abstain' THEN pv.weight ELSE 0 END) AS abstain_votes
FROM
    governance_proposals gp
LEFT JOIN
    proposal_votes pv ON gp.id = pv.proposal_id
GROUP BY
    gp.id, gp.title, gp.description, gp.proposer_address, gp.status, gp.start_time, gp.end_time, gp.created_at;

CREATE OR REPLACE VIEW cross_chain_bridge_details AS
SELECT
    ccb.id AS bridge_id,
    ccb.from_chain,
    ccb.to_chain,
    ccb.from_address,
    ccb.to_address,
    ccb.token_address,
    ccb.amount,
    ccb.status,
    ccb.created_at
FROM
    cross_chain_bridges ccb;

CREATE OR REPLACE VIEW auction_details AS
SELECT
    a.id AS auction_id,
    a.nft_id,
    a.auction_type,
    a.start_price,
    a.end_price,
    a.duration,
    a.start_time,
    a.end_time,
    a.created_at,
    n.name AS nft_name,
    n.description AS nft_description,
    n.image_url AS nft_image_url,
    nc.id AS collection_id,
    nc.name AS collection_name
FROM
    auctions a
JOIN
    nfts n ON a.nft_id = n.id
JOIN
    nft_collections nc ON n.collection_id = nc.id;

CREATE OR REPLACE VIEW auction_bid_details AS
SELECT
    ab.id AS bid_id,
    ab.auction_id,
    ab.bidder_address,
    ab.amount,
    ab.created_at,
    a.nft_id,
    a.auction_type,
    a.start_time,
    a.end_time,
    n.name AS nft_name,
    n.description AS nft_description,
    n.image_url AS nft_image_url,
    nc.id AS collection_id,
    nc.name AS collection_name
FROM
    auction_bids ab
JOIN
    auctions a ON ab.auction_id = a.id
JOIN
    nfts n ON a.nft_id = n.id
JOIN
    nft_collections nc ON n.collection_id = nc.id;
