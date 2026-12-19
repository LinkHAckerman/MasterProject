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

-- Example static partitions for the current year (generated via create_monthly_tx_partition)
DO $$
DECLARE
    yr INT := EXTRACT(YEAR FROM CURRENT_DATE)::INT;
    mo INT;
BEGIN
    FOR mo IN 1..12 LOOP
        PERFORM create_monthly_tx_partition(yr, mo);
    END LOOP;
END $$;

-- -----------------------------------------------------------------------------
-- 5. NFT Collections & Tokens
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS nft_collections (
    id VARCHAR(255) PRIMARY KEY DEFAULT generate_nft_id(),
    creator_user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    name VARCHAR(255) NOT NULL,
    symbol VARCHAR(32),
    description TEXT,
    royalty_percent NUMERIC(5,2) DEFAULT 0,
    chain_family chain_family NOT NULL,
    contract_address VARCHAR(255) NOT NULL,
    metadata JSONB DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

DROP TRIGGER IF EXISTS trg_nft_collections_updated_at ON nft_collections;
CREATE TRIGGER trg_nft_collections_updated_at
BEFORE UPDATE ON nft_collections
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

CREATE TABLE IF NOT EXISTS nfts (
    id VARCHAR(255) PRIMARY KEY DEFAULT generate_nft_id(),
    collection_id VARCHAR(255) NOT NULL REFERENCES nft_collections(id) ON DELETE CASCADE,
    token_id BIGINT NOT NULL,
    owner_wallet_id VARCHAR(255) REFERENCES wallets(id) ON DELETE SET NULL,
    rarity nft_rarity NOT NULL DEFAULT 'common',
    metadata JSONB DEFAULT '{}'::jsonb,
    minted_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (collection_id, token_id)
);

DROP TRIGGER IF EXISTS trg_nfts_updated_at ON nfts;
CREATE TRIGGER trg_nfts_updated_at
BEFORE UPDATE ON nfts
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

-- -----------------------------------------------------------------------------
-- 6. Order Book & Trade History
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS orders (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    wallet_id VARCHAR(255) NOT NULL REFERENCES wallets(id) ON DELETE CASCADE,
    pair VARCHAR(31) NOT NULL, -- e.g., ETH/USDC
    side order_side NOT NULL,
    type order_type NOT NULL,
    price NUMERIC(38,18) NOT NULL,
    amount NUMERIC(38,18) NOT NULL,
    filled_amount NUMERIC(38,18) DEFAULT 0,
    status order_status NOT NULL DEFAULT 'open',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb
);

DROP TRIGGER IF EXISTS trg_orders_updated_at ON orders;
CREATE TRIGGER trg_orders_updated_at
BEFORE UPDATE ON orders
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

CREATE TABLE IF NOT EXISTS trades (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    buy_order_id UUID NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
    sell_order_id UUID NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
    price NUMERIC(38,18) NOT NULL,
    amount NUMERIC(38,18) NOT NULL,
    executed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb
);

-- Indexes for fast lookup
CREATE INDEX IF NOT EXISTS idx_orders_pair_side_status ON orders(pair, side, status);
CREATE INDEX IF NOT EXISTS idx_trades_executed_at ON trades(executed_at);

-- -----------------------------------------------------------------------------
-- 7. Liquidity Pools & Staking
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS liquidity_pools (
    id VARCHAR(255) PRIMARY KEY DEFAULT generate_pool_id(),
    name VARCHAR(255) NOT NULL,
    pair VARCHAR(31) NOT NULL,
    chain_family chain_family NOT NULL,
    status pool_status NOT NULL DEFAULT 'active',
    total_liquidity NUMERIC(38,18) DEFAULT 0,
    fee_percent NUMERIC(5,2) DEFAULT 0.3,
    metadata JSONB DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

DROP TRIGGER IF EXISTS trg_liquidity_pools_updated_at ON liquidity_pools;
CREATE TRIGGER trg_liquidity_pools_updated_at
BEFORE UPDATE ON liquidity_pools
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

CREATE TABLE IF NOT EXISTS pool_positions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    pool_id VARCHAR(255) NOT NULL REFERENCES liquidity_pools(id) ON DELETE CASCADE,
    wallet_id VARCHAR(255) NOT NULL REFERENCES wallets(id) ON DELETE CASCADE,
    deposited_amount NUMERIC(38,18) NOT NULL,
    share_percent NUMERIC(5,4) NOT NULL,
    status position_status NOT NULL DEFAULT 'active',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

DROP TRIGGER IF EXISTS trg_pool_positions_updated_at ON pool_positions;
CREATE TRIGGER trg_pool_positions_updated_at
BEFORE UPDATE ON pool_positions
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

-- -----------------------------------------------------------------------------
-- 8. Governance Proposals & Voting
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS proposals (
    id VARCHAR(255) PRIMARY KEY DEFAULT generate_proposal_id(),
    creator_wallet_id VARCHAR(255) NOT NULL REFERENCES wallets(id) ON DELETE CASCADE,
    title VARCHAR(255) NOT NULL,
    description TEXT,
    status proposal_status NOT NULL DEFAULT 'draft',
    start_timestamp TIMESTAMPTZ,
    end_timestamp TIMESTAMPTZ,
    metadata JSONB DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

DROP TRIGGER IF EXISTS trg_proposals_updated_at ON proposals;
CREATE TRIGGER trg_proposals_updated_at
BEFORE UPDATE ON proposals
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

CREATE TABLE IF NOT EXISTS proposal_votes (
    proposal_id VARCHAR(255) NOT NULL REFERENCES proposals(id) ON DELETE CASCADE,
    voter_wallet_id VARCHAR(255) NOT NULL REFERENCES wallets(id) ON DELETE CASCADE,
    vote_power vote_power NOT NULL,
    weight NUMERIC(38,18) NOT NULL,
    voted_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (proposal_id, voter_wallet_id)
);

-- -----------------------------------------------------------------------------
-- 9. Cross-Chain Bridge Transfers
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS bridge_transfers (
    id VARCHAR(255) PRIMARY KEY DEFAULT generate_bridge_id(),
    source_chain chain_family NOT NULL,
    destination_chain chain_family NOT NULL,
    source_wallet_id VARCHAR(255) NOT NULL REFERENCES wallets(id) ON DELETE CASCADE,
    destination_wallet_address VARCHAR(255) NOT NULL,
    asset_symbol VARCHAR(31) NOT NULL,
    amount NUMERIC(38,18) NOT NULL,
    status bridge_status NOT NULL DEFAULT 'initiated',
    tx_hash_source VARCHAR(255),
    tx_hash_destination VARCHAR(255),
    metadata JSONB DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

DROP TRIGGER IF EXISTS trg_bridge_transfers_updated_at ON bridge_transfers;
CREATE TRIGGER trg_bridge_transfers_updated_at
BEFORE UPDATE ON bridge_transfers
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

-- -----------------------------------------------------------------------------
-- 10. Indexes & Performance Optimizations
-- -----------------------------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_wallets_user_id ON wallets(user_id);
CREATE INDEX IF NOT EXISTS idx_transactions_wallet_id ON transactions(wallet_id);
CREATE INDEX IF NOT EXISTS idx_transactions_status_created ON transactions(status, created_at);
CREATE INDEX IF NOT EXISTS idx_nfts_collection_id ON nfts(collection_id);
CREATE INDEX IF NOT EXISTS idx_proposals_status ON proposals(status);

-- -----------------------------------------------------------------------------
-- 11. Data Retention & Archival Policies (example)
-- -----------------------------------------------------------------------------
-- Archive transactions older than 5 years into a separate schema (archived_transactions)
CREATE SCHEMA IF NOT EXISTS archived_transactions;

CREATE TABLE IF NOT EXISTS archived_transactions.transactions_archive (
    LIKE transactions INCLUDING ALL
) PARTITION BY RANGE (created_at);

-- Function to move old partitions to archive schema
CREATE OR REPLACE FUNCTION archive_old_transactions(p_cutoff DATE)
RETURNS VOID AS $$
DECLARE
    part RECORD;
BEGIN
    FOR part IN
        SELECT inhrelid::regclass AS part_name
        FROM pg_inherits
        WHERE inhparent = 'public.transactions'::regclass
    LOOP
        EXECUTE format('ALTER TABLE %I SET SCHEMA archived_transactions', part.part_name);
    END LOOP;
END;
$$ LANGUAGE plpgsql;

-- -----------------------------------------------------------------------------
-- End of Schema
-- -----------------------------------------------------------------------------
