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
    creator_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    name VARCHAR(255) NOT NULL,
    description TEXT,
    image_url VARCHAR(255),
    external_url VARCHAR(255),
    attributes JSONB,
    rarity nft_rarity,
    is_listed BOOLEAN NOT NULL DEFAULT FALSE,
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

-- -----------------------------------------------------------------------------
-- 6. DeFi Pools & Liquidity
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS defi_pools (
    id VARCHAR(255) PRIMARY KEY DEFAULT generate_pool_id(),
    name VARCHAR(255) NOT NULL,
    description TEXT,
    status pool_status NOT NULL DEFAULT 'active',
    total_value_locked DECIMAL(38,18),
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

CREATE TABLE IF NOT EXISTS pool_liquidity (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    pool_id VARCHAR(255) NOT NULL REFERENCES defi_pools(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    amount DECIMAL(38,18) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb
);

DROP TRIGGER IF EXISTS trg_pool_liquidity_updated_at ON pool_liquidity;
CREATE TRIGGER trg_pool_liquidity_updated_at
BEFORE UPDATE ON pool_liquidity
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

-- -----------------------------------------------------------------------------
-- 7. Governance & Proposals
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS governance_proposals (
    id VARCHAR(255) PRIMARY KEY DEFAULT generate_proposal_id(),
    title VARCHAR(255) NOT NULL,
    description TEXT NOT NULL,
    proposer_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    status proposal_status NOT NULL DEFAULT 'draft',
    start_time TIMESTAMPTZ,
    end_time TIMESTAMPTZ,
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
    voter_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    vote_power vote_power NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb
);

DROP TRIGGER IF EXISTS trg_proposal_votes_updated_at ON proposal_votes;
CREATE TRIGGER trg_proposal_votes_updated_at
BEFORE UPDATE ON proposal_votes
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

-- -----------------------------------------------------------------------------
-- 8. Cross-Chain Bridging
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS cross_chain_bridges (
    id VARCHAR(255) PRIMARY KEY DEFAULT generate_bridge_id(),
    source_chain chain_family NOT NULL,
    destination_chain chain_family NOT NULL,
    source_tx_hash VARCHAR(255),
    destination_tx_hash VARCHAR(255),
    status bridge_status NOT NULL DEFAULT 'initiated',
    amount DECIMAL(38,18),
    fee DECIMAL(38,18),
    initiated_by UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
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
-- 9. Auctions & Marketplaces
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS auctions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    nft_id VARCHAR(255) NOT NULL REFERENCES nfts(id) ON DELETE CASCADE,
    auction_type auction_type NOT NULL,
    starting_price DECIMAL(38,18),
    reserve_price DECIMAL(38,18),
    current_price DECIMAL(38,18),
    duration INTERVAL,
    start_time TIMESTAMPTZ NOT NULL,
    end_time TIMESTAMPTZ NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'active',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb,
    CONSTRAINT chk_auction_status CHECK (status IN ('active', 'completed', 'cancelled'))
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
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB DEFAULT '{}'::jsonb
);

DROP TRIGGER IF EXISTS trg_auction_bids_updated_at ON auction_bids;
CREATE TRIGGER trg_auction_bids_updated_at
BEFORE UPDATE ON auction_bids
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

-- -----------------------------------------------------------------------------
-- 10. Indexes for Performance Optimization
-- -----------------------------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_users_email ON users(email);
CREATE INDEX IF NOT EXISTS idx_wallets_user_id ON wallets(user_id);
CREATE INDEX IF NOT EXISTS idx_wallets_address ON wallets(address);
CREATE INDEX IF NOT EXISTS idx_transactions_wallet_id ON transactions(wallet_id);
CREATE INDEX IF NOT EXISTS idx_transactions_status ON transactions(status);
CREATE INDEX IF NOT EXISTS idx_transactions_created_at ON transactions(created_at);
CREATE INDEX IF NOT EXISTS idx_nfts_collection_id ON nfts(collection_id);
CREATE INDEX IF NOT EXISTS idx_nfts_owner_id ON nfts(owner_id);
CREATE INDEX IF NOT EXISTS idx_nfts_creator_id ON nfts(creator_id);
CREATE INDEX IF NOT EXISTS idx_nfts_is_listed ON nfts(is_listed);
CREATE INDEX IF NOT EXISTS idx_pool_liquidity_pool_id ON pool_liquidity(pool_id);
CREATE INDEX IF NOT EXISTS idx_pool_liquidity_user_id ON pool_liquidity(user_id);
CREATE INDEX IF NOT EXISTS idx_governance_proposals_status ON governance_proposals(status);
CREATE INDEX IF NOT EXISTS idx_proposal_votes_proposal_id ON proposal_votes(proposal_id);
CREATE INDEX IF NOT EXISTS idx_proposal_votes_voter_id ON proposal_votes(voter_id);
CREATE INDEX IF NOT EXISTS idx_cross_chain_bridges_status ON cross_chain_bridges(status);
CREATE INDEX IF NOT EXISTS idx_auctions_nft_id ON auctions(nft_id);
CREATE INDEX IF NOT EXISTS idx_auctions_status ON auctions(status);
CREATE INDEX IF NOT EXISTS idx_auction_bids_auction_id ON auction_bids(auction_id);
CREATE INDEX IF NOT EXISTS idx_auction_bids_bidder_id ON auction_bids(bidder_id);

-- -----------------------------------------------------------------------------
-- 11. Views for Common Queries
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW user_wallet_balances AS
SELECT
    u.id AS user_id,
    u.email,
    w.id AS wallet_id,
    w.chain_family,
    w.address,
    COALESCE(SUM(t.amount), 0) AS total_balance
FROM
    users u
JOIN
    wallets w ON u.id = w.user_id
LEFT JOIN
    transactions t ON w.id = t.wallet_id AND t.status = 'confirmed'
GROUP BY
    u.id, u.email, w.id, w.chain_family, w.address;

CREATE OR REPLACE VIEW nft_collection_stats AS
SELECT
    c.id AS collection_id,
    c.name AS collection_name,
    COUNT(n.id) AS total_nfts,
    COUNT(CASE WHEN n.is_listed THEN 1 END) AS listed_nfts,
    MIN(n.created_at) AS first_minted_at,
    MAX(n.created_at) AS last_minted_at
FROM
    nft_collections c
LEFT JOIN
    nfts n ON c.id = n.collection_id
GROUP BY
    c.id, c.name;

CREATE OR REPLACE VIEW user_nft_holdings AS
SELECT
    u.id AS user_id,
    u.email,
    n.id AS nft_id,
    n.name AS nft_name,
    c.name AS collection_name,
    n.rarity,
    n.is_listed
FROM
    users u
JOIN
    nfts n ON u.id = n.owner_id
JOIN
    nft_collections c ON n.collection_id = c.id;

CREATE OR REPLACE VIEW active_auctions AS
SELECT
    a.id AS auction_id,
    n.id AS nft_id,
    n.name AS nft_name,
    c.name AS collection_name,
    a.auction_type,
    a.starting_price,
    a.reserve_price,
    a.current_price,
    a.start_time,
    a.end_time,
    a.duration,
    a.status
FROM
    auctions a
JOIN
    nfts n ON a.nft_id = n.id
JOIN
    nft_collections c ON n.collection_id = c.id
WHERE
    a.status = 'active';

-- -----------------------------------------------------------------------------
-- 12. Stored Procedures for Common Operations
-- -----------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE create_user(
    p_email VARCHAR(255),
    p_password_hash VARCHAR(255),
    p_full_name VARCHAR(255),
    p_status VARCHAR(20) DEFAULT 'active',
    p_is_verified BOOLEAN DEFAULT FALSE,
    p_verification_token VARCHAR(255) DEFAULT NULL,
    p_verification_expires TIMESTAMPTZ DEFAULT NULL,
    p_two_factor_enabled BOOLEAN DEFAULT FALSE,
    p_two_factor_secret VARCHAR(255) DEFAULT NULL,
    p_backup_codes TEXT[] DEFAULT NULL,
    p_metadata JSONB DEFAULT '{}'::jsonb
)
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO users (
        email,
        password_hash,
        full_name,
        status,
        is_verified,
        verification_token,
        verification_expires,
        two_factor_enabled,
        two_factor_secret,
        backup_codes,
        metadata
    ) VALUES (
        p_email,
        p_password_hash,
        p_full_name,
        p_status,
        p_is_verified,
        p_verification_token,
        p_verification_expires,
        p_two_factor_enabled,
        p_two_factor_secret,
        p_backup_codes,
        p_metadata
    );
END;
$$;

CREATE OR REPLACE PROCEDURE create_wallet(
    p_user_id UUID,
    p_chain_family chain_family,
    p_address VARCHAR(255),
    p_public_key TEXT DEFAULT NULL,
    p_private_key_encrypted TEXT DEFAULT NULL,
    p_is_default BOOLEAN DEFAULT FALSE,
    p_metadata JSONB DEFAULT '{}'::jsonb
)
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO wallets (
        user_id,
        chain_family,
        address,
        public_key,
        private_key_encrypted,
        is_default,
        metadata
    ) VALUES (
        p_user_id,
        p_chain_family,
        p_address,
        p_public_key,
        p_private_key_encrypted,
        p_is_default,
        p_metadata
    );
END;
$$;

CREATE OR REPLACE PROCEDURE create_transaction(
    p_wallet_id VARCHAR(255),
    p_tx_hash VARCHAR(255) DEFAULT NULL,
    p_tx_type tx_type,
    p_status tx_status DEFAULT 'pending',
    p_from_address VARCHAR(255) DEFAULT NULL,
    p_to_address VARCHAR(255) DEFAULT NULL,
    p_amount DECIMAL(38,18) DEFAULT NULL,
    p_fee DECIMAL(38,18) DEFAULT NULL,
    p_nonce BIGINT DEFAULT NULL,
    p_gas_limit BIGINT DEFAULT NULL,
    p_gas_price DECIMAL(38,18) DEFAULT NULL,
    p_data BYTEA DEFAULT NULL,
    p_block_number BIGINT DEFAULT NULL,
    p_block_hash VARCHAR(255) DEFAULT NULL,
    p_transaction_index BIGINT DEFAULT NULL,
    p_metadata JSONB DEFAULT '{}'::jsonb
)
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO transactions (
        wallet_id,
        tx_hash,
        tx_type,
        status,
        from_address,
        to_address,
        amount,
        fee,
        nonce,
        gas_limit,
        gas_price,
        data,
        block_number,
        block_hash,
        transaction_index,
        metadata
    ) VALUES (
        p_wallet_id,
        p_tx_hash,
        p_tx_type,
        p_status,
        p_from_address,
        p_to_address,
        p_amount,
        p_fee,
        p_nonce,
        p_gas_limit,
        p_gas_price,
        p_data,
        p_block_number,
        p_block_hash,
        p_transaction_index,
        p_metadata
    );
END;
$$;

CREATE OR REPLACE PROCEDURE create_nft_collection(
    p_name VARCHAR(255),
    p_symbol VARCHAR(255),
    p_description TEXT DEFAULT NULL,
    p_image_url VARCHAR(255) DEFAULT NULL,
    p_external_link VARCHAR(255) DEFAULT NULL,
    p_seller_fee_basis_points INTEGER DEFAULT NULL,
    p_fee_recipient VARCHAR(255) DEFAULT NULL,
    p_metadata JSONB DEFAULT '{}'::jsonb
)
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO nft_collections (
        name,
        symbol,
        description,
        image_url,
        external_link,
        seller_fee_basis_points,
        fee_recipient,
        metadata
    ) VALUES (
        p_name,
        p_symbol,
        p_description,
        p_image_url,
        p_external_link,
        p_seller_fee_basis_points,
        p_fee_recipient,
        p_metadata
    );
END;
$$;

CREATE OR REPLACE PROCEDURE create_nft(
    p_collection_id VARCHAR(255),
    p_token_id VARCHAR(255),
    p_owner_id UUID,
    p_creator_id UUID,
    p_name VARCHAR(255),
    p_description TEXT DEFAULT NULL,
    p_image_url VARCHAR(255) DEFAULT NULL,
    p_external_url VARCHAR(255) DEFAULT NULL,
    p_attributes JSONB DEFAULT NULL,
    p_rarity nft_rarity DEFAULT NULL,
    p_is_listed BOOLEAN DEFAULT FALSE,
    p_metadata JSONB DEFAULT '{}'::jsonb
)
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO nfts (
        collection_id,
        token_id,
        owner_id,
        creator_id,
        name,
        description,
        image_url,
        external_url,
        attributes,
        rarity,
        is_listed,
        metadata
    ) VALUES (
        p_collection_id,
        p_token_id,
        p_owner_id,
        p_creator_id,
        p_name,
        p_description,
        p_image_url,
        p_external_url,
        p_attributes,
        p_rarity,
        p_is_listed,
        p_metadata
    );
END;
$$;

CREATE OR REPLACE PROCEDURE create_defi_pool(
    p_name VARCHAR(255),
    p_description TEXT DEFAULT NULL,
    p_status pool_status DEFAULT 'active',
    p_total_value_locked DECIMAL(38,18) DEFAULT 0,
    p_metadata JSONB DEFAULT '{}'::jsonb
)
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO defi_pools (
        name,
        description,
        status,
        total_value_locked,
        metadata
    ) VALUES (
        p_name,
        p_description,
        p_status,
        p_total_value_locked,
        p_metadata
    );
END;
$$;

CREATE OR REPLACE PROCEDURE add_pool_liquidity(
    p_pool_id VARCHAR(255),
    p_user_id UUID,
    p_amount DECIMAL(38,18),
    p_metadata JSONB DEFAULT '{}'::jsonb
)
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO pool_liquidity (
        pool_id,
        user_id,
        amount,
        metadata
    ) VALUES (
        p_pool_id,
        p_user_id,
        p_amount,
        p_metadata
    );

    UPDATE defi_pools
    SET total_value_locked = total_value_locked + p_amount
    WHERE id = p_pool_id;
END;
$$;

CREATE OR REPLACE PROCEDURE create_governance_proposal(
    p_title VARCHAR(255),
    p_description TEXT,
    p_proposer_id UUID,
    p_status proposal_status DEFAULT 'draft',
    p_start_time TIMESTAMPTZ DEFAULT NULL,
    p_end_time TIMESTAMPTZ DEFAULT NULL,
    p_metadata JSONB DEFAULT '{}'::jsonb
)
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO governance_proposals (
        title,
        description,
        proposer_id,
        status,
        start_time,
        end_time,
        metadata
    ) VALUES (
        p_title,
        p_description,
        p_proposer_id,
        p_status,
        p_start_time,
        p_end_time,
        p_metadata
    );
END;
$$;

CREATE OR REPLACE PROCEDURE cast_vote(
    p_proposal_id VARCHAR(255),
    p_voter_id UUID,
    p_vote_power vote_power,
    p_metadata JSONB DEFAULT '{}'::jsonb
)
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO proposal_votes (
        proposal_id,
        voter_id,
        vote_power,
        metadata
    ) VALUES (
        p_proposal_id,
        p_voter_id,
        p_vote_power,
        p_metadata
    );
END;
$$;

CREATE OR REPLACE PROCEDURE create_cross_chain_bridge(
    p_source_chain chain_family,
    p_destination_chain chain_family,
    p_source_tx_hash VARCHAR(255) DEFAULT NULL,
    p_destination_tx_hash VARCHAR(255) DEFAULT NULL,
    p_status bridge_status DEFAULT 'initiated',
    p_amount DECIMAL(38,18) DEFAULT NULL,
    p_fee DECIMAL(38,18) DEFAULT NULL,
    p_initiated_by UUID,
    p_metadata JSONB DEFAULT '{}'::jsonb
)
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO cross_chain_bridges (
        source_chain,
        destination_chain,
        source_tx_hash,
        destination_tx_hash,
        status,
        amount,
        fee,
        initiated_by,
        metadata
    ) VALUES (
        p_source_chain,
        p_destination_chain,
        p_source_tx_hash,
        p_destination_tx_hash,
        p_status,
        p_amount,
        p_fee,
        p_initiated_by,
        p_metadata
    );
END;
$$;

CREATE OR REPLACE PROCEDURE create_auction(
    p_nft_id VARCHAR(255),
    p_auction_type auction_type,
    p_starting_price DECIMAL(38,18),
    p_reserve_price DECIMAL(38,18) DEFAULT NULL,
    p_current_price DECIMAL(38,18) DEFAULT NULL,
    p_duration INTERVAL,
    p_start_time TIMESTAMPTZ,
    p_end_time TIMESTAMPTZ,
    p_status VARCHAR(20) DEFAULT 'active',
    p_metadata JSONB DEFAULT '{}'::jsonb
)
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO auctions (
        nft_id,
        auction_type,
        starting_price,
        reserve_price,
        current_price,
        duration,
        start_time,
        end_time,
        status,
        metadata
    ) VALUES (
        p_nft_id,
        p_auction_type,
        p_starting_price,
        p_reserve_price,
        p_current_price,
        p_duration,
        p_start_time,
        p_end_time,
        p_status,
        p_metadata
    );
END;
$$;

CREATE OR REPLACE PROCEDURE place_bid(
    p_auction_id UUID,
    p_bidder_id UUID,
    p_amount DECIMAL(38,18),
    p_metadata JSONB DEFAULT '{}'::jsonb
)
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO auction_bids (
        auction_id,
        bidder_id,
        amount,
        metadata
    ) VALUES (
        p_auction_id,
        p_bidder_id,
        p_amount,
        p_metadata
    );

    UPDATE auctions
    SET current_price = p_amount
    WHERE id = p_auction_id;
END;
$$;
