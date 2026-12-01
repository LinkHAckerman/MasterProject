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
    expires_at TIMESTAMPTZ NOT NULL,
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

-- Example static partitions for the current year (auto-generated via cron or pgAgent)
CREATE TABLE IF NOT EXISTS transactions_2024_01 PARTITION OF transactions FOR VALUES FROM ('2024-01-01') TO ('2024-02-01');
CREATE TABLE IF NOT EXISTS transactions_2024_02 PARTITION OF transactions FOR VALUES FROM ('2024-02-01') TO ('2024-03-01');
-- Additional partitions will be created by the create_monthly_tx_partition function.

-- Indexes for fast lookup
CREATE INDEX IF NOT EXISTS idx_transactions_wallet_id ON transactions(wallet_id);
CREATE INDEX IF NOT EXISTS idx_transactions_tx_hash ON transactions(tx_hash);
CREATE INDEX IF NOT EXISTS idx_transactions_status ON transactions(status);
CREATE INDEX IF NOT EXISTS idx_transactions_created_at ON transactions(created_at);
CREATE INDEX IF NOT EXISTS idx_transactions_updated_at ON transactions(updated_at);

-- -----------------------------------------------------------------------------
-- 5. NFTs & Collections
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS nft_collections (
    id VARCHAR(255) PRIMARY KEY DEFAULT generate_pool_id(),
    name VARCHAR(255) NOT NULL,
    symbol VARCHAR(255) NOT NULL,
    description TEXT,
    image_url VARCHAR(255),
    external_link VARCHAR(255),
    seller_fee_basis_points INTEGER,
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
    collection_id VARCHAR(255) NOT NULL REFERENCES nft_collections(id) ON DELETE CASCADE,
    token_id VARCHAR(255) NOT NULL,
    owner_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    name VARCHAR(255),
    description TEXT,
    image_url VARCHAR(255),
    external_url VARCHAR(255),
    attributes JSONB,
    rarity nft_rarity,
    is_listed BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb,
    CONSTRAINT unique_nft_token_id UNIQUE (collection_id, token_id)
);

DROP TRIGGER IF EXISTS trg_nfts_updated_at ON nfts;
CREATE TRIGGER trg_nfts_updated_at
BEFORE UPDATE ON nfts
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

-- Indexes for fast lookup
CREATE INDEX IF NOT EXISTS idx_nfts_collection_id ON nfts(collection_id);
CREATE INDEX IF NOT EXISTS idx_nfts_owner_id ON nfts(owner_id);
CREATE INDEX IF NOT EXISTS idx_nfts_token_id ON nfts(token_id);
CREATE INDEX IF NOT EXISTS idx_nfts_is_listed ON nfts(is_listed);
CREATE INDEX IF NOT EXISTS idx_nfts_rarity ON nfts(rarity);

-- -----------------------------------------------------------------------------
-- 6. DeFi & Lending
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS lending_pools (
    id VARCHAR(255) PRIMARY KEY DEFAULT generate_pool_id(),
    name VARCHAR(255) NOT NULL,
    symbol VARCHAR(255) NOT NULL,
    description TEXT,
    status pool_status NOT NULL DEFAULT 'active',
    total_supply DECIMAL(38,18) NOT NULL DEFAULT 0,
    total_borrow DECIMAL(38,18) NOT NULL DEFAULT 0,
    liquidity DECIMAL(38,18) NOT NULL DEFAULT 0,
    supply_apr DECIMAL(38,18) NOT NULL DEFAULT 0,
    borrow_apr DECIMAL(38,18) NOT NULL DEFAULT 0,
    collateral_factor DECIMAL(38,18) NOT NULL DEFAULT 0,
    reserve_factor DECIMAL(38,18) NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb,
    CONSTRAINT unique_pool_name UNIQUE (name)
);

DROP TRIGGER IF EXISTS trg_lending_pools_updated_at ON lending_pools;
CREATE TRIGGER trg_lending_pools_updated_at
BEFORE UPDATE ON lending_pools
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

CREATE TABLE IF NOT EXISTS lending_positions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    pool_id VARCHAR(255) NOT NULL REFERENCES lending_pools(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    status position_status NOT NULL DEFAULT 'active',
    supply_amount DECIMAL(38,18) NOT NULL DEFAULT 0,
    borrow_amount DECIMAL(38,18) NOT NULL DEFAULT 0,
    collateral_amount DECIMAL(38,18) NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb
);

DROP TRIGGER IF EXISTS trg_lending_positions_updated_at ON lending_positions;
CREATE TRIGGER trg_lending_positions_updated_at
BEFORE UPDATE ON lending_positions
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

CREATE TABLE IF NOT EXISTS lending_actions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    position_id UUID NOT NULL REFERENCES lending_positions(id) ON DELETE CASCADE,
    action lending_action NOT NULL,
    amount DECIMAL(38,18) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb
);

-- Indexes for fast lookup
CREATE INDEX IF NOT EXISTS idx_lending_positions_pool_id ON lending_positions(pool_id);
CREATE INDEX IF NOT EXISTS idx_lending_positions_user_id ON lending_positions(user_id);
CREATE INDEX IF NOT EXISTS idx_lending_positions_status ON lending_positions(status);
CREATE INDEX IF NOT EXISTS idx_lending_actions_position_id ON lending_actions(position_id);
CREATE INDEX IF NOT EXISTS idx_lending_actions_action ON lending_actions(action);

-- -----------------------------------------------------------------------------
-- 7. Governance & Proposals
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS governance_proposals (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    title VARCHAR(255) NOT NULL,
    description TEXT NOT NULL,
    proposer_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    status proposal_status NOT NULL DEFAULT 'draft',
    start_date TIMESTAMPTZ,
    end_date TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb
);

DROP TRIGGER IF EXISTS trg_governance_proposals_updated_at ON governance_proposals;
CREATE TRIGGER trg_governance_proposals_updated_at
BEFORE UPDATE ON governance_proposals
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

CREATE TABLE IF NOT EXISTS governance_votes (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    proposal_id UUID NOT NULL REFERENCES governance_proposals(id) ON DELETE CASCADE,
    voter_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    vote_power vote_power NOT NULL,
    reason TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb
);

-- Indexes for fast lookup
CREATE INDEX IF NOT EXISTS idx_governance_proposals_proposer_id ON governance_proposals(proposer_id);
CREATE INDEX IF NOT EXISTS idx_governance_proposals_status ON governance_proposals(status);
CREATE INDEX IF NOT EXISTS idx_governance_votes_proposal_id ON governance_votes(proposal_id);
CREATE INDEX IF NOT EXISTS idx_governance_votes_voter_id ON governance_votes(voter_id);
CREATE INDEX IF NOT EXISTS idx_governance_votes_vote_power ON governance_votes(vote_power);

-- -----------------------------------------------------------------------------
-- 8. Cross-Chain Bridging
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS bridge_transactions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    from_chain chain_family NOT NULL,
    to_chain chain_family NOT NULL,
    from_address VARCHAR(255) NOT NULL,
    to_address VARCHAR(255) NOT NULL,
    amount DECIMAL(38,18) NOT NULL,
    status bridge_status NOT NULL DEFAULT 'initiated',
    tx_hash VARCHAR(255),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb
);

DROP TRIGGER IF EXISTS trg_bridge_transactions_updated_at ON bridge_transactions;
CREATE TRIGGER trg_bridge_transactions_updated_at
BEFORE UPDATE ON bridge_transactions
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

-- Indexes for fast lookup
CREATE INDEX IF NOT EXISTS idx_bridge_transactions_from_chain ON bridge_transactions(from_chain);
CREATE INDEX IF NOT EXISTS idx_bridge_transactions_to_chain ON bridge_transactions(to_chain);
CREATE INDEX IF NOT EXISTS idx_bridge_transactions_from_address ON bridge_transactions(from_address);
CREATE INDEX IF NOT EXISTS idx_bridge_transactions_to_address ON bridge_transactions(to_address);
CREATE INDEX IF NOT EXISTS idx_bridge_transactions_status ON bridge_transactions(status);
CREATE INDEX IF NOT EXISTS idx_bridge_transactions_tx_hash ON bridge_transactions(tx_hash);

-- -----------------------------------------------------------------------------
-- 9. Auctions & Marketplaces
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS auctions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    nft_id VARCHAR(255) NOT NULL REFERENCES nfts(id) ON DELETE CASCADE,
    seller_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    auction_type auction_type NOT NULL,
    starting_price DECIMAL(38,18) NOT NULL,
    reserve_price DECIMAL(38,18),
    current_price DECIMAL(38,18),
    duration INTERVAL NOT NULL,
    start_time TIMESTAMPTZ NOT NULL,
    end_time TIMESTAMPTZ NOT NULL,
    status order_status NOT NULL DEFAULT 'open',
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
    bidder_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    amount DECIMAL(38,18) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb
);

-- Indexes for fast lookup
CREATE INDEX IF NOT EXISTS idx_auctions_nft_id ON auctions(nft_id);
CREATE INDEX IF NOT EXISTS idx_auctions_seller_id ON auctions(seller_id);
CREATE INDEX IF NOT EXISTS idx_auctions_status ON auctions(status);
CREATE INDEX IF NOT EXISTS idx_auction_bids_auction_id ON auction_bids(auction_id);
CREATE INDEX IF NOT EXISTS idx_auction_bids_bidder_id ON auction_bids(bidder_id);

-- -----------------------------------------------------------------------------
-- 10. Analytics & Reporting
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS analytics_events (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID REFERENCES users(id) ON DELETE SET NULL,
    event_type VARCHAR(255) NOT NULL,
    event_data JSONB NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb
);

-- Indexes for fast lookup
CREATE INDEX IF NOT EXISTS idx_analytics_events_user_id ON analytics_events(user_id);
CREATE INDEX IF NOT EXISTS idx_analytics_events_event_type ON analytics_events(event_type);
CREATE INDEX IF NOT EXISTS idx_analytics_events_created_at ON analytics_events(created_at);

-- -----------------------------------------------------------------------------
-- 11. System & Audit Logs
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS system_logs (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    log_level VARCHAR(20) NOT NULL,
    message TEXT NOT NULL,
    context JSONB,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb
);

-- Indexes for fast lookup
CREATE INDEX IF NOT EXISTS idx_system_logs_log_level ON system_logs(log_level);
CREATE INDEX IF NOT EXISTS idx_system_logs_created_at ON system_logs(created_at);

-- -----------------------------------------------------------------------------
-- 12. Data Integrity & Constraints
-- -----------------------------------------------------------------------------
-- Add constraints to ensure data integrity
ALTER TABLE nfts ADD CONSTRAINT fk_nfts_collection_id FOREIGN KEY (collection_id) REFERENCES nft_collections(id) ON DELETE CASCADE;
ALTER TABLE nfts ADD CONSTRAINT fk_nfts_owner_id FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE CASCADE;
ALTER TABLE lending_positions ADD CONSTRAINT fk_lending_positions_pool_id FOREIGN KEY (pool_id) REFERENCES lending_pools(id) ON DELETE CASCADE;
ALTER TABLE lending_positions ADD CONSTRAINT fk_lending_positions_user_id FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE;
ALTER TABLE lending_actions ADD CONSTRAINT fk_lending_actions_position_id FOREIGN KEY (position_id) REFERENCES lending_positions(id) ON DELETE CASCADE;
ALTER TABLE governance_votes ADD CONSTRAINT fk_governance_votes_proposal_id FOREIGN KEY (proposal_id) REFERENCES governance_proposals(id) ON DELETE CASCADE;
ALTER TABLE governance_votes ADD CONSTRAINT fk_governance_votes_voter_id FOREIGN KEY (voter_id) REFERENCES users(id) ON DELETE CASCADE;
ALTER TABLE auctions ADD CONSTRAINT fk_auctions_nft_id FOREIGN KEY (nft_id) REFERENCES nfts(id) ON DELETE CASCADE;
ALTER TABLE auctions ADD CONSTRAINT fk_auctions_seller_id FOREIGN KEY (seller_id) REFERENCES users(id) ON DELETE CASCADE;
ALTER TABLE auction_bids ADD CONSTRAINT fk_auction_bids_auction_id FOREIGN KEY (auction_id) REFERENCES auctions(id) ON DELETE CASCADE;
ALTER TABLE auction_bids ADD CONSTRAINT fk_auction_bids_bidder_id FOREIGN KEY (bidder_id) REFERENCES users(id) ON DELETE CASCADE;

-- -----------------------------------------------------------------------------
-- 13. Views for Common Queries
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW user_wallet_balances AS
SELECT
    u.id AS user_id,
    u.email,
    w.id AS wallet_id,
    w.chain_family,
    w.address,
    COALESCE(SUM(CASE WHEN t.tx_type IN ('transfer', 'deposit', 'mint') THEN t.amount ELSE 0 END) -
           SUM(CASE WHEN t.tx_type IN ('transfer', 'withdraw', 'burn') THEN t.amount ELSE 0 END), 0) AS balance
FROM
    users u
JOIN
    wallets w ON u.id = w.user_id
LEFT JOIN
    transactions t ON w.id = t.wallet_id
GROUP BY
    u.id, u.email, w.id, w.chain_family, w.address;

CREATE OR REPLACE VIEW nft_collection_stats AS
SELECT
    nc.id AS collection_id,
    nc.name AS collection_name,
    COUNT(n.id) AS total_nfts,
    COUNT(CASE WHEN n.is_listed THEN 1 END) AS listed_nfts,
    MIN(n.rarity) AS min_rarity,
    MAX(n.rarity) AS max_rarity
FROM
    nft_collections nc
LEFT JOIN
    nfts n ON nc.id = n.collection_id
GROUP BY
    nc.id, nc.name;

CREATE OR REPLACE VIEW lending_pool_stats AS
SELECT
    lp.id AS pool_id,
    lp.name AS pool_name,
    lp.total_supply,
    lp.total_borrow,
    lp.liquidity,
    lp.supply_apr,
    lp.borrow_apr,
    COUNT(lp.id) AS total_positions,
    SUM(lp.total_supply) OVER () AS total_supply_all_pools,
    SUM(lp.total_borrow) OVER () AS total_borrow_all_pools
FROM
    lending_pools lp;

CREATE OR REPLACE VIEW user_governance_stats AS
SELECT
    u.id AS user_id,
    u.email,
    COUNT(gp.id) AS total_proposals,
    COUNT(gv.id) AS total_votes,
    SUM(CASE WHEN gv.vote_power = 'yes' THEN 1 ELSE 0 END) AS yes_votes,
    SUM(CASE WHEN gv.vote_power = 'no' THEN 1 ELSE 0 END) AS no_votes,
    SUM(CASE WHEN gv.vote_power = 'abstain' THEN 1 ELSE 0 END) AS abstain_votes
FROM
    users u
LEFT JOIN
    governance_proposals gp ON u.id = gp.proposer_id
LEFT JOIN
    governance_votes gv ON u.id = gv.voter_id
GROUP BY
    u.id, u.email;

-- -----------------------------------------------------------------------------
-- 14. Functions for Common Operations
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION update_transaction_status(
    p_tx_id VARCHAR,
    p_status tx_status,
    p_block_number BIGINT DEFAULT NULL,
    p_block_hash VARCHAR DEFAULT NULL,
    p_transaction_index BIGINT DEFAULT NULL
)
RETURNS VOID AS $$
BEGIN
    UPDATE transactions
    SET
        status = p_status,
        block_number = COALESCE(p_block_number, block_number),
        block_hash = COALESCE(p_block_hash, block_hash),
        transaction_index = COALESCE(p_transaction_index, transaction_index),
        updated_at = NOW()
    WHERE
        id = p_tx_id;
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION get_user_wallet_balance(
    p_user_id UUID,
    p_chain_family chain_family
)
RETURNS DECIMAL(38,18) AS $$
DECLARE
    v_balance DECIMAL(38,18);
BEGIN
    SELECT COALESCE(SUM(CASE WHEN t.tx_type IN ('transfer', 'deposit', 'mint') THEN t.amount ELSE 0 END) -
                   SUM(CASE WHEN t.tx_type IN ('transfer', 'withdraw', 'burn') THEN t.amount ELSE 0 END), 0)
    INTO v_balance
    FROM wallets w
    LEFT JOIN transactions t ON w.id = t.wallet_id
    WHERE w.user_id = p_user_id AND w.chain_family = p_chain_family;

    RETURN v_balance;
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION create_nft(
    p_collection_id VARCHAR,
    p_token_id VARCHAR,
    p_owner_id UUID,
    p_name VARCHAR DEFAULT NULL,
    p_description TEXT DEFAULT NULL,
    p_image_url VARCHAR DEFAULT NULL,
    p_external_url VARCHAR DEFAULT NULL,
    p_attributes JSONB DEFAULT NULL,
    p_rarity nft_rarity DEFAULT NULL
)
RETURNS VARCHAR AS $$
DECLARE
    v_nft_id VARCHAR;
BEGIN
    INSERT INTO nfts (
        collection_id,
        token_id,
        owner_id,
        name,
        description,
        image_url,
        external_url,
        attributes,
        rarity
    )
    VALUES (
        p_collection_id,
        p_token_id,
        p_owner_id,
        p_name,
        p_description,
        p_image_url,
        p_external_url,
        p_attributes,
        p_rarity
    )
    RETURNING id INTO v_nft_id;

    RETURN v_nft_id;
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION create_auction(
    p_nft_id VARCHAR,
    p_seller_id UUID,
    p_auction_type auction_type,
    p_starting_price DECIMAL(38,18),
    p_reserve_price DECIMAL(38,18) DEFAULT NULL,
    p_duration INTERVAL,
    p_start_time TIMESTAMPTZ DEFAULT NOW()
)
RETURNS UUID AS $$
DECLARE
    v_auction_id UUID;
BEGIN
    INSERT INTO auctions (
        nft_id,
        seller_id,
        auction_type,
        starting_price,
        reserve_price,
        current_price,
        duration,
        start_time,
        end_time
    )
    VALUES (
        p_nft_id,
        p_seller_id,
        p_auction_type,
        p_starting_price,
        p_reserve_price,
        p_starting_price,
        p_duration,
        p_start_time,
        p_start_time + p_duration
    )
    RETURNING id INTO v_auction_id;

    RETURN v_auction_id;
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION place_bid(
    p_auction_id UUID,
    p_bidder_id UUID,
    p_amount DECIMAL(38,18)
)
RETURNS UUID AS $$
DECLARE
    v_bid_id UUID;
BEGIN
    -- Check if the auction is still open
    IF EXISTS (
        SELECT 1 FROM auctions WHERE id = p_auction_id AND status = 'open' AND end_time > NOW()
    ) THEN
        -- Update the current price of the auction
        UPDATE auctions
        SET current_price = p_amount
        WHERE id = p_auction_id;

        -- Insert the new bid
        INSERT INTO auction_bids (
            auction_id,
            bidder_id,
            amount
        )
        VALUES (
            p_auction_id,
            p_bidder_id,
            p_amount
        )
        RETURNING id INTO v_bid_id;

        RETURN v_bid_id;
    ELSE
        RAISE EXCEPTION 'Auction is not open or has ended';
    END IF;
END;
$$ LANGUAGE plpgsql;

-- -----------------------------------------------------------------------------
-- 15. Triggers for Business Logic
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION check_auction_end()
RETURNS TRIGGER AS $$
BEGIN
    -- Check if the auction has ended and update its status
    IF NEW.end_time <= NOW() THEN
        UPDATE auctions
        SET status = 'filled'
        WHERE id = NEW.id;
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_check_auction_end ON auctions;
CREATE TRIGGER trg_check_auction_end
AFTER UPDATE ON auctions
FOR EACH ROW
EXECUTE FUNCTION check_auction_end();

CREATE OR REPLACE FUNCTION log_transaction()
RETURNS TRIGGER AS $$
BEGIN
    -- Log transaction details for analytics
    INSERT INTO analytics_events (
        user_id,
        event_type,
        event_data
    )
    VALUES (
        (SELECT user_id FROM wallets WHERE id = NEW.wallet_id),
        'transaction',
        jsonb_build_object(
            'tx_id', NEW.id,
            'tx_type', NEW.tx_type,
            'amount', NEW.amount,
            'status', NEW.status
        )
    );

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_log_transaction ON transactions;
CREATE TRIGGER trg_log_transaction
AFTER INSERT OR UPDATE ON transactions
FOR EACH ROW
EXECUTE FUNCTION log_transaction();

-- -----------------------------------------------------------------------------
-- 16. Indexes for Performance Optimization
-- -----------------------------------------------------------------------------
-- Additional indexes for performance optimization
CREATE INDEX IF NOT EXISTS idx_nfts_attributes USING GIN (attributes);
CREATE INDEX IF NOT EXISTS idx_transactions_metadata USING GIN (metadata);
CREATE INDEX IF NOT EXISTS idx_wallets_metadata USING GIN (metadata);
CREATE INDEX IF NOT EXISTS idx_analytics_events_event_data USING GIN (event_data);
CREATE INDEX IF NOT EXISTS idx_system_logs_context USING GIN (context);

-- -----------------------------------------------------------------------------
-- 17. Partition Maintenance
-- -----------------------------------------------------------------------------
-- Function to create partitions for the next year
CREATE OR REPLACE FUNCTION create_next_year_partitions()
RETURNS VOID AS $$
DECLARE
    next_year INT := EXTRACT(YEAR FROM NOW()) + 1;
BEGIN
    FOR i IN 1..12 LOOP
        PERFORM create_monthly_tx_partition(next_year, i);
    END LOOP;
END;
$$ LANGUAGE plpgsql;

-- Schedule the partition creation for the next year (e.g., via cron or pgAgent)
-- Example: Run this function on January 1st of each year
-- SELECT create_next_year_partitions();
