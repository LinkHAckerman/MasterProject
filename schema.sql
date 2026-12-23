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
-- 5. Static Monthly Partitions (pre‑create current and next month)
-- -----------------------------------------------------------------------------
DO $$
DECLARE
    yr INT := EXTRACT(YEAR FROM CURRENT_DATE)::INT;
    mo INT := EXTRACT(MONTH FROM CURRENT_DATE)::INT;
BEGIN
    PERFORM create_monthly_tx_partition(yr, mo);
    PERFORM create_monthly_tx_partition(yr, mo + 1);
END $$;

-- -----------------------------------------------------------------------------
-- 6. Indexes for Performance
-- -----------------------------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_wallets_user_id ON wallets(user_id);
CREATE INDEX IF NOT EXISTS idx_wallets_chain_address ON wallets(chain_family, address);
CREATE INDEX IF NOT EXISTS idx_transactions_wallet_id ON transactions(wallet_id);
CREATE INDEX IF NOT EXISTS idx_transactions_status_type ON transactions(status, tx_type);
CREATE INDEX IF NOT EXISTS idx_transactions_created_at ON transactions(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_transactions_hash ON transactions(tx_hash);

-- -----------------------------------------------------------------------------
-- 7. NFT & Collection Tables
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

CREATE TABLE IF NOT EXISTS nfts (
    id VARCHAR(255) PRIMARY KEY DEFAULT generate_nft_id(),
    collection_id VARCHAR(255) NOT NULL REFERENCES nft_collections(id) ON DELETE CASCADE,
    token_id VARCHAR(255) NOT NULL,
    owner_wallet_id VARCHAR(255) REFERENCES wallets(id) ON DELETE SET NULL,
    rarity nft_rarity NOT NULL DEFAULT 'common',
    metadata JSONB DEFAULT '{}'::jsonb,
    minted_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT uniq_collection_token UNIQUE (collection_id, token_id)
);

-- -----------------------------------------------------------------------------
-- 8. Token Balance Ledger (for ERC20‑like assets)
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS token_balances (
    wallet_id VARCHAR(255) NOT NULL REFERENCES wallets(id) ON DELETE CASCADE,
    token_address VARCHAR(255) NOT NULL,
    chain_family chain_family NOT NULL,
    balance DECIMAL(38,18) NOT NULL DEFAULT 0,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (wallet_id, token_address, chain_family)
);

-- Function to compute a wallet's balance for a given token by aggregating transactions.
CREATE OR REPLACE FUNCTION compute_wallet_balance(p_wallet_id VARCHAR, p_token_address VARCHAR, p_chain chain_family)
RETURNS DECIMAL AS $$
DECLARE
    net_amount DECIMAL(38,18);
BEGIN
    SELECT COALESCE(SUM(
        CASE WHEN to_address = p_wallet_id THEN amount
             WHEN from_address = p_wallet_id THEN -amount
             ELSE 0 END
    ), 0) INTO net_amount
    FROM transactions
    WHERE wallet_id = p_wallet_id
      AND metadata->>'token_address' = p_token_address
      AND metadata->>'chain_family' = p_chain::text
      AND status = 'confirmed';
    RETURN net_amount;
END;
$$ LANGUAGE plpgsql;

-- Trigger to keep token_balances in sync after a transaction is inserted or updated.
CREATE OR REPLACE FUNCTION trg_update_token_balance() RETURNS TRIGGER AS $$
DECLARE
    token_addr VARCHAR;
    chain_fam  chain_family;
    delta      DECIMAL(38,18);
BEGIN
    IF TG_OP = 'INSERT' OR TG_OP = 'UPDATE' THEN
        token_addr := NEW.metadata->>'token_address';
        chain_fam  := (NEW.metadata->>'chain_family')::chain_family;
        IF token_addr IS NOT NULL AND chain_fam IS NOT NULL THEN
            -- Debit from sender
            IF NEW.from_address IS NOT NULL THEN
                UPDATE token_balances
                SET balance = balance - NEW.amount,
                    updated_at = NOW()
                WHERE wallet_id = NEW.from_address
                  AND token_address = token_addr
                  AND chain_family = chain_fam;
            END IF;
            -- Credit to receiver
            IF NEW.to_address IS NOT NULL THEN
                INSERT INTO token_balances (wallet_id, token_address, chain_family, balance, updated_at)
                VALUES (NEW.to_address, token_addr, chain_fam, NEW.amount, NOW())
                ON CONFLICT (wallet_id, token_address, chain_family) DO UPDATE
                SET balance = token_balances.balance + EXCLUDED.balance,
                    updated_at = NOW();
            END IF;
        END IF;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_token_balance ON transactions;
CREATE TRIGGER trg_token_balance
AFTER INSERT OR UPDATE ON transactions
FOR EACH ROW EXECUTE FUNCTION trg_update_token_balance();

-- -----------------------------------------------------------------------------
-- 9. Governance Proposals & Voting
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS governance_proposals (
    id VARCHAR(255) PRIMARY KEY DEFAULT generate_proposal_id(),
    creator_wallet_id VARCHAR(255) NOT NULL REFERENCES wallets(id) ON DELETE CASCADE,
    title VARCHAR(255) NOT NULL,
    description TEXT,
    status proposal_status NOT NULL DEFAULT 'draft',
    start_block BIGINT,
    end_block BIGINT,
    metadata JSONB DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS proposal_votes (
    proposal_id VARCHAR(255) NOT NULL REFERENCES governance_proposals(id) ON DELETE CASCADE,
    voter_wallet_id VARCHAR(255) NOT NULL REFERENCES wallets(id) ON DELETE CASCADE,
    vote_power vote_power NOT NULL,
    voting_power DECIMAL(38,18) NOT NULL,
    voted_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (proposal_id, voter_wallet_id)
);

-- View: User wallet summary (balances + NFT count)
CREATE OR REPLACE VIEW user_wallet_summary AS
SELECT
    u.id AS user_id,
    w.id AS wallet_id,
    w.chain_family,
    w.address,
    jsonb_object_agg(tb.token_address, tb.balance) AS token_balances,
    COUNT(n.id) FILTER (WHERE n.owner_wallet_id = w.id) AS nft_count,
    w.created_at,
    w.updated_at
FROM users u
JOIN wallets w ON w.user_id = u.id
LEFT JOIN token_balances tb ON tb.wallet_id = w.id
LEFT JOIN nfts n ON n.owner_wallet_id = w.id
GROUP BY u.id, w.id, w.chain_family, w.address, w.created_at, w.updated_at;

-- -----------------------------------------------------------------------------
-- 10. Security & Auditing Enhancements
-- -----------------------------------------------------------------------------
-- Store immutable audit logs for critical changes.
CREATE TABLE IF NOT EXISTS audit_logs (
    id BIGSERIAL PRIMARY KEY,
    table_name VARCHAR NOT NULL,
    operation VARCHAR NOT NULL,
    record_id VARCHAR NOT NULL,
    changed_by UUID REFERENCES users(id),
    changed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    old_data JSONB,
    new_data JSONB,
    ip_address VARCHAR(45)
);

-- Generic trigger function to log INSERT/UPDATE/DELETE.
CREATE OR REPLACE FUNCTION log_audit() RETURNS TRIGGER AS $$
DECLARE
    v_user_id UUID := current_setting('app.current_user_id', true)::UUID;
    v_ip VARCHAR := current_setting('app.current_ip', true);
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO audit_logs(table_name, operation, record_id, changed_by, old_data, new_data, ip_address)
        VALUES (TG_TABLE_NAME, TG_OP, NEW.id::text, v_user_id, NULL, to_jsonb(NEW), v_ip);
        RETURN NEW;
    ELSIF TG_OP = 'UPDATE' THEN
        INSERT INTO audit_logs(table_name, operation, record_id, changed_by, old_data, new_data, ip_address)
        VALUES (TG_TABLE_NAME, TG_OP, NEW.id::text, v_user_id, to_jsonb(OLD), to_jsonb(NEW), v_ip);
        RETURN NEW;
    ELSIF TG_OP = 'DELETE' THEN
        INSERT INTO audit_logs(table_name, operation, record_id, changed_by, old_data, new_data, ip_address)
        VALUES (TG_TABLE_NAME, TG_OP, OLD.id::text, v_user_id, to_jsonb(OLD), NULL, v_ip);
        RETURN OLD;
    END IF;
END;
$$ LANGUAGE plpgsql;

-- Attach audit logging to critical tables.
DO $$
DECLARE
    tbl TEXT;
BEGIN
    FOR tbl IN SELECT unnest(ARRAY['users','wallets','transactions','nft_collections','nfts','governance_proposals','proposal_votes']) LOOP
        EXECUTE format('DROP TRIGGER IF EXISTS trg_audit_%I ON %I', tbl, tbl);
        EXECUTE format('CREATE TRIGGER trg_audit_%I AFTER INSERT OR UPDATE OR DELETE ON %I FOR EACH ROW EXECUTE FUNCTION log_audit()', tbl, tbl);
    END LOOP;
END $$;

-- -----------------------------------------------------------------------------
-- End of Schema
-- -----------------------------------------------------------------------------
