#![allow(clippy::too_many_arguments)]
#!/usr/bin/env rust

/**
 * MAGNUM OPUS // Solana On-Chain Program for Magnum Opus
 * High-performance, memory-safe on-chain program logic for the Magnum Opus platform.
 * Handles state management, multi-token/lamport ledger operations, transaction processing,
 * fee accruals, staking yield mechanics, governance proposals, and event emission on Solana.
 */
use anchor_lang::prelude::*;
use anchor_lang::system_program::{transfer, Transfer};

// Unique identifier for this program
declare_id!("MagnumOpus1111111111111111111111111111111111");

// -----------------------------------------------------------------------------
// Constants
// -----------------------------------------------------------------------------
pub const MAX_MEMO_LENGTH: usize = 100;
pub const MAX_PROPOSAL_TITLE_LENGTH: usize = 64;
pub const MAX_PROPOSAL_DESC_LENGTH: usize = 256;
pub const MAX_FEE_BASIS_POINTS: u16 = 10_000; // 100%
pub const STATE_SEED: &[u8] = b"magnum_state";
pub const FEE_VAULT_SEED: &[u8] = b"fee_vault";
pub const USER_SEED: &[u8] = b"user_account";
pub const TX_SEED: &[u8] = b"tx_record";
pub const STAKE_SEED: &[u8] = b"stake_account";
pub const PROPOSAL_SEED: &[u8] = b"proposal";
pub const VOTE_RECORD_SEED: &[u8] = b"vote_record";
pub const REWARD_PRECISION: u128 = 1_000_000;

// -----------------------------------------------------------------------------
// Error definitions
// -----------------------------------------------------------------------------
#[error_code]
pub enum MagnumError {
    #[msg("Fee exceeds maximum allowed (100% basis points)")]
    FeeTooHigh,
    #[msg("Protocol is currently paused")]
    ProtocolPaused,
    #[msg("Invalid transaction amount (must be positive)")]
    InvalidAmount,
    #[msg("Arithmetic overflow or underflow occurred")]
    MathOverflow,
    #[msg("Operation was unauthorized (invalid signer or authority)")]
    Unauthorized,
    #[msg("Insufficient funds for transaction or withdrawal")]
    InsufficientFunds,
    #[msg("Invalid memo length (must be <= 100 characters)")]
    InvalidMemoLength,
    #[msg("Invalid reward rate (must be positive)")]
    InvalidRewardRate,
    #[msg("Invalid fee basis points (must be <= 10000)")]
    InvalidFeeBasisPoints,
    #[msg("Invalid transaction signature")]
    InvalidSignature,
    #[msg("Transaction already processed")]
    TransactionAlreadyProcessed,
    #[msg("Fee vault has insufficient balance")]
    FeeVaultInsufficientBalance,
    #[msg("No active stake position found")]
    NoStakePosition,
    #[msg("Stake position is locked")]
    StakeLocked,
    #[msg("Proposal title or description exceeds allowed length")]
    ProposalTextTooLong,
    #[msg("Voting window for this proposal has expired")]
    VotingExpired,
    #[msg("Voting window for this proposal is still active")]
    VotingStillActive,
    #[msg("Voter has already cast a ballot for this proposal")]
    AlreadyVoted,
    #[msg("Proposal has already been executed")]
    ProposalAlreadyExecuted,
    #[msg("Proposal quorum or approval threshold not met")]
    QuorumNotMet,
}

// -----------------------------------------------------------------------------
// Account structures
// -----------------------------------------------------------------------------
#[account]
pub struct MagnumOpusState {
    /// Bump seed for state PDA
    pub bump: u8,
    /// Bump seed for fee vault PDA
    pub fee_vault_bump: u8,
    /// Authority account (program owner)
    pub authority: Pubkey,
    /// Treasury account (funds for program operations/staking reserve)
    pub treasury: Pubkey,
    /// Fee basis points (percentage of transaction amount, 1 bp = 0.01%)
    pub fee_basis_points: u16,
    /// Reward rate per second per staked lamport (scaled by REWARD_PRECISION)
    pub reward_rate_per_sec: u64,
    /// Transaction statistics
    pub transaction_count: u64,
    pub total_volume: u64,
    pub proposal_count: u64,
    /// Total lamports currently staked
    pub total_staked: u64,
    /// Protocol state flags
    pub is_paused: bool,
    /// Accumulated fees collected (in lamports)
    pub accumulated_fees: u64,
}

impl MagnumOpusState {
    pub const LEN: usize = 8 // discriminator
        + 1 // bump
        + 1 // fee_vault_bump
        + 32 // authority
        + 32 // treasury
        + 2 // fee_basis_points
        + 8 // reward_rate_per_sec
        + 8 // transaction_count
        + 8 // total_volume
        + 8 // proposal_count
        + 8 // total_staked
        + 1 // is_paused
        + 8; // accumulated_fees
}

#[account]
pub struct UserAccount {
    /// Owner of this account (wallet address)
    pub owner: Pubkey,
    /// Current balance deposited in program ledger (in lamports)
    pub balance: u64,
    /// Cumulative volume processed
    pub total_deposited: u64,
    pub total_withdrawn: u64,
    /// Last updated timestamp (unix seconds)
    pub last_updated: i64,
    /// Bump seed for PDA
    pub bump: u8,
}

impl UserAccount {
    pub const LEN: usize = 8 // discriminator
        + 32 // owner
        + 8 // balance
        + 8 // total_deposited
        + 8 // total_withdrawn
        + 8 // last_updated
        + 1; // bump
}

#[account]
pub struct TransactionRecord {
    /// Transaction ID (hash/nonce of the transaction)
    pub tx_id: [u8; 32],
    /// Sender's public key
    pub sender: Pubkey,
    /// Recipient's public key
    pub recipient: Pubkey,
    /// Gross amount (before fees)
    pub gross_amount: u64,
    /// Fee amount
    pub fee_amount: u64,
    /// Net amount (after fees)
    pub net_amount: u64,
    /// Memo associated with the transaction
    pub memo: String,
    /// Timestamp of the transaction
    pub timestamp: i64,
    /// Bump seed for PDA
    pub bump: u8,
}

impl TransactionRecord {
    pub const LEN: usize = 8 // discriminator
        + 32 // tx_id
        + 32 // sender
        + 32 // recipient
        + 8 // gross_amount
        + 8 // fee_amount
        + 8 // net_amount
        + (4 + MAX_MEMO_LENGTH) // memo
        + 8 // timestamp
        + 1; // bump
}

#[account]
pub struct StakeAccount {
    /// Owner of the stake
    pub owner: Pubkey,
    /// Amount staked in lamports
    pub staked_amount: u64,
    /// Timestamp when stake was initiated or last accrued
    pub last_stake_timestamp: i64,
    /// Accumulated pending rewards
    pub pending_rewards: u64,
    /// Bump seed for PDA
    pub bump: u8,
}

impl StakeAccount {
    pub const LEN: usize = 8 // discriminator
        + 32 // owner
        + 8 // staked_amount
        + 8 // last_stake_timestamp
        + 8 // pending_rewards
        + 1; // bump
}

#[account]
pub struct ProposalAccount {
    /// Incremental proposal ID
    pub proposal_id: u64,
    /// Creator authority
    pub creator: Pubkey,
    /// Title of the governance proposal
    pub title: String,
    /// Proposal summary description
    pub description: String,
    /// Yes votes count
    pub votes_yes: u64,
    /// No votes count
    pub votes_no: u64,
    /// Voting start unix timestamp
    pub start_time: i64,
    /// Voting deadline unix timestamp
    pub deadline: i64,
    /// Whether proposal has been executed
    pub executed: bool,
    /// Bump seed for PDA
    pub bump: u8,
}

impl ProposalAccount {
    pub const LEN: usize = 8 // discriminator
        + 8 // proposal_id
        + 32 // creator
        + (4 + MAX_PROPOSAL_TITLE_LENGTH) // title
        + (4 + MAX_PROPOSAL_DESC_LENGTH) // description
        + 8 // votes_yes
        + 8 // votes_no
        + 8 // start_time
        + 8 // deadline
        + 1 // executed
        + 1; // bump
}

#[account]
pub struct VoteRecord {
    /// Voter public key
    pub voter: Pubkey,
    /// Associated proposal ID
    pub proposal_id: u64,
    /// Support direction
    pub support: bool,
    /// Voting weight based on staked lamports at vote time
    pub weight: u64,
    /// Bump seed
    pub bump: u8,
}

impl VoteRecord {
    pub const LEN: usize = 8 // discriminator
        + 32 // voter
        + 8 // proposal_id
        + 1 // support
        + 8 // weight
        + 1; // bump
}

// -----------------------------------------------------------------------------
// Events
// -----------------------------------------------------------------------------
#[event]
pub struct ProtocolInitializedEvent {
    pub authority: Pubkey,
    pub treasury: Pubkey,
    pub fee_basis_points: u16,
    pub reward_rate_per_sec: u64,
    pub timestamp: i64,
}

#[event]
pub struct ConfigUpdatedEvent {
    pub authority: Pubkey,
    pub fee_basis_points: u16,
    pub treasury: Pubkey,
    pub is_paused: bool,
    pub timestamp: i64,
}

#[event]
pub struct TransactionProcessedEvent {
    pub tx_id: [u8; 32],
    pub sender: Pubkey,
    pub recipient: Pubkey,
    pub gross_amount: u64,
    pub fee_amount: u64,
    pub net_amount: u64,
    pub memo: String,
    pub timestamp: i64,
}

#[event]
pub struct DepositEvent {
    pub user: Pubkey,
    pub amount: u64,
    pub new_balance: u64,
    pub timestamp: i64,
}

#[event]
pub struct WithdrawalEvent {
    pub user: Pubkey,
    pub amount: u64,
    pub remaining_balance: u64,
    pub timestamp: i64,
}

#[event]
pub struct FeesWithdrawnEvent {
    pub authority: Pubkey,
    pub recipient: Pubkey,
    pub amount: u64,
    pub remaining_accumulated: u64,
    pub timestamp: i64,
}

#[event]
pub struct RewardRateUpdatedEvent {
    pub authority: Pubkey,
    pub old_reward_rate: u64,
    pub new_reward_rate: u64,
    pub timestamp: i64,
}

#[event]
pub struct StakedEvent {
    pub user: Pubkey,
    pub amount: u64,
    pub total_user_staked: u64,
    pub timestamp: i64,
}

#[event]
pub struct UnstakedEvent {
    pub user: Pubkey,
    pub amount: u64,
    pub remaining_user_staked: u64,
    pub rewards_settled: u64,
    pub timestamp: i64,
}

#[event]
pub struct RewardClaimedEvent {
    pub user: Pubkey,
    pub reward_amount: u64,
    pub timestamp: i64,
}

#[event]
pub struct ProposalCreatedEvent {
    pub proposal_id: u64,
    pub creator: Pubkey,
    pub title: String,
    pub deadline: i64,
    pub timestamp: i64,
}

#[event]
pub struct VoteCastEvent {
    pub proposal_id: u64,
    pub voter: Pubkey,
    pub support: bool,
    pub weight: u64,
    pub timestamp: i64,
}

#[event]
pub struct ProposalExecutedEvent {
    pub proposal_id: u64,
    pub votes_yes: u64,
    pub votes_no: u64,
    pub passed: bool,
    pub timestamp: i64,
}

// -----------------------------------------------------------------------------
// Utility functions
// -----------------------------------------------------------------------------
pub fn calculate_fee(amount: u64, fee_basis_points: u16) -> Result<u64> {
    let fee = (amount as u128)
        .checked_mul(fee_basis_points as u128)
        .ok_or(MagnumError::MathOverflow)?
        .checked_div(10_000)
        .ok_or(MagnumError::MathOverflow)?;
    Ok(fee as u64)
}

pub fn calculate_stake_yield(
    staked_amount: u64,
    reward_rate_per_sec: u64,
    elapsed_seconds: i64,
) -> Result<u64> {
    if elapsed_seconds <= 0 || staked_amount == 0 || reward_rate_per_sec == 0 {
        return Ok(0);
    }
    let reward = (staked_amount as u128)
        .checked_mul(elapsed_seconds as u128)
        .ok_or(MagnumError::MathOverflow)?
        .checked_mul(reward_rate_per_sec as u128)
        .ok_or(MagnumError::MathOverflow)?
        .checked_div(REWARD_PRECISION)
        .ok_or(MagnumError::MathOverflow)?;
    Ok(reward as u64)
}

fn validate_memo(memo: &str) -> Result<()> {
    if memo.len() > MAX_MEMO_LENGTH {
        return Err(MagnumError::InvalidMemoLength.into());
    }
    Ok(())
}

// -----------------------------------------------------------------------------
// Program module
// -----------------------------------------------------------------------------
#[program]
pub mod magnum_opus {
    use super::*;

    pub fn initialize(
        ctx: Context<Initialize>,
        fee_basis_points: u16,
        reward_rate_per_sec: u64,
    ) -> Result<()> {
        require!(
            fee_basis_points <= MAX_FEE_BASIS_POINTS,
            MagnumError::InvalidFeeBasisPoints
        );
        require!(reward_rate_per_sec > 0, MagnumError::InvalidRewardRate);

        let state = &mut ctx.accounts.state;
        state.bump = ctx.bumps.state;
        state.fee_vault_bump = ctx.bumps.fee_vault;
        state.authority = ctx.accounts.authority.key();
        state.treasury = ctx.accounts.treasury.key();
        state.fee_basis_points = fee_basis_points;
        state.reward_rate_per_sec = reward_rate_per_sec;
        state.transaction_count = 0;
        state.total_volume = 0;
        state.proposal_count = 0;
        state.total_staked = 0;
        state.is_paused = false;
        state.accumulated_fees = 0;

        emit!(ProtocolInitializedEvent {
            authority: state.authority,
            treasury: state.treasury,
            fee_basis_points,
            reward_rate_per_sec,
            timestamp: Clock::get()?.unix_timestamp,
        });
        Ok(())
    }

    pub fn update_config(
        ctx: Context<UpdateConfig>,
        new_fee_basis_points: Option<u16>,
        new_treasury: Option<Pubkey>,
        pause: Option<bool>,
    ) -> Result<()> {
        let state = &mut ctx.accounts.state;
        if let Some(fee) = new_fee_basis_points {
            require!(fee <= MAX_FEE_BASIS_POINTS, MagnumError::InvalidFeeBasisPoints);
            state.fee_basis_points = fee;
        }
        if let Some(treasury) = new_treasury {
            state.treasury = treasury;
        }
        if let Some(p) = pause {
            state.is_paused = p;
        }

        emit!(ConfigUpdatedEvent {
            authority: state.authority,
            fee_basis_points: state.fee_basis_points,
            treasury: state.treasury,
            is_paused: state.is_paused,
            timestamp: Clock::get()?.unix_timestamp,
        });
        Ok(())
    }

    pub fn update_reward_rate(
        ctx: Context<UpdateRewardRate>,
        new_reward_rate: u64,
    ) -> Result<()> {
        require!(new_reward_rate > 0, MagnumError::InvalidRewardRate);
        let state = &mut ctx.accounts.state;
        let old_rate = state.reward_rate_per_sec;
        state.reward_rate_per_sec = new_reward_rate;

        emit!(RewardRateUpdatedEvent {
            authority: state.authority,
            old_reward_rate: old_rate,
            new_reward_rate,
            timestamp: Clock::get()?.unix_timestamp,
        });
        Ok(())
    }

    pub fn init_user_account(ctx: Context<InitUserAccount>) -> Result<()> {
        let user = &mut ctx.accounts.user_account;
        user.owner = ctx.accounts.authority.key();
        user.balance = 0;
        user.total_deposited = 0;
        user.total_withdrawn = 0;
        user.last_updated = Clock::get()?.unix_timestamp;
        user.bump = ctx.bumps.user_account;
        Ok(())
    }

    pub fn deposit(ctx: Context<Deposit>, amount: u64) -> Result<()> {
        require!(amount > 0, MagnumError::InvalidAmount);
        require!(!ctx.accounts.state.is_paused, MagnumError::ProtocolPaused);

        let cpi_context = CpiContext::new(
            ctx.accounts.system_program.to_account_info(),
            Transfer {
                from: ctx.accounts.authority.to_account_info(),
                to: ctx.accounts.user_vault.to_account_info(),
            },
        );
        transfer(cpi_context, amount)?;

        let user = &mut ctx.accounts.user_account;
        user.balance = user.balance.checked_add(amount).ok_or(MagnumError::MathOverflow)?;
        user.total_deposited = user
            .total_deposited
            .checked_add(amount)
            .ok_or(MagnumError::MathOverflow)?;
        user.last_updated = Clock::get()?.unix_timestamp;

        emit!(DepositEvent {
            user: user.owner,
            amount,
            new_balance: user.balance,
            timestamp: user.last_updated,
        });
        Ok(())
    }

    pub fn withdraw(ctx: Context<Withdraw>, amount: u64) -> Result<()> {
        require!(amount > 0, MagnumError::InvalidAmount);
        let user = &mut ctx.accounts.user_account;
        require!(user.balance >= amount, MagnumError::InsufficientFunds);

        user.balance = user.balance.checked_sub(amount).ok_or(MagnumError::MathOverflow)?;
        user.total_withdrawn = user
            .total_withdrawn
            .checked_add(amount)
            .ok_or(MagnumError::MathOverflow)?;
        user.last_updated = Clock::get()?.unix_timestamp;

        let user_key = user.key();
        let seeds = &[USER_SEED, user_key.as_ref(), &[user.bump]];
        let signer_seeds = &[&seeds[..]];

        let cpi_context = CpiContext::new_with_signer(
            ctx.accounts.system_program.to_account_info(),
            Transfer {
                from: ctx.accounts.user_vault.to_account_info(),
                to: ctx.accounts.recipient.to_account_info(),
            },
            signer_seeds,
        );
        transfer(cpi_context, amount)?;

        emit!(WithdrawalEvent {
            user: user.owner,
            amount,
            remaining_balance: user.balance,
            timestamp: user.last_updated,
        });
        Ok(())
    }

    pub fn process_transaction(
        ctx: Context<ProcessTransaction>,
        amount: u64,
        memo: String,
        tx_hash: [u8; 32],
    ) -> Result<()> {
        require!(amount > 0, MagnumError::InvalidAmount);
        require!(!ctx.accounts.state.is_paused, MagnumError::ProtocolPaused);
        validate_memo(&memo)?;

        let fee = calculate_fee(amount, ctx.accounts.state.fee_basis_points)?;
        let net_amount = amount.checked_sub(fee).ok_or(MagnumError::MathOverflow)?;

        // Transfer net amount to recipient
        let transfer_recipient_cpi = CpiContext::new(
            ctx.accounts.system_program.to_account_info(),
            Transfer {
                from: ctx.accounts.sender.to_account_info(),
                to: ctx.accounts.recipient.to_account_info(),
            },
        );
        transfer(transfer_recipient_cpi, net_amount)?;

        // Transfer fee to fee_vault if non-zero
        if fee > 0 {
            let transfer_fee_cpi = CpiContext::new(
                ctx.accounts.system_program.to_account_info(),
                Transfer {
                    from: ctx.accounts.sender.to_account_info(),
                    to: ctx.accounts.fee_vault.to_account_info(),
                },
            );
            transfer(transfer_fee_cpi, fee)?;
        }

        // Record transaction on-chain
        let now = Clock::get()?.unix_timestamp;
        let record = &mut ctx.accounts.tx_record;
        record.tx_id = tx_hash;
        record.sender = ctx.accounts.sender.key();
        record.recipient = ctx.accounts.recipient.key();
        record.gross_amount = amount;
        record.fee_amount = fee;
        record.net_amount = net_amount;
        record.memo = memo.clone();
        record.timestamp = now;
        record.bump = ctx.bumps.tx_record;

        // Update protocol metrics
        let state = &mut ctx.accounts.state;
        state.transaction_count = state
            .transaction_count
            .checked_add(1)
            .ok_or(MagnumError::MathOverflow)?;
        state.total_volume = state
            .total_volume
            .checked_add(amount)
            .ok_or(MagnumError::MathOverflow)?;
        state.accumulated_fees = state
            .accumulated_fees
            .checked_add(fee)
            .ok_or(MagnumError::MathOverflow)?;

        emit!(TransactionProcessedEvent {
            tx_id: tx_hash,
            sender: record.sender,
            recipient: record.recipient,
            gross_amount: amount,
            fee_amount: fee,
            net_amount,
            memo,
            timestamp: now,
        });
        Ok(())
    }

    pub fn withdraw_fees(ctx: Context<WithdrawFees>, amount: u64) -> Result<()> {
        require!(amount > 0, MagnumError::InvalidAmount);
        let state = &mut ctx.accounts.state;
        require!(
            state.accumulated_fees >= amount,
            MagnumError::FeeVaultInsufficientBalance
        );

        state.accumulated_fees = state
            .accumulated_fees
            .checked_sub(amount)
            .ok_or(MagnumError::MathOverflow)?;

        let fee_vault_bump = state.fee_vault_bump;
        let seeds = &[FEE_VAULT_SEED, &[fee_vault_bump]];
        let signer_seeds = &[&seeds[..]];

        let cpi_context = CpiContext::new_with_signer(
            ctx.accounts.system_program.to_account_info(),
            Transfer {
                from: ctx.accounts.fee_vault.to_account_info(),
                to: ctx.accounts.treasury.to_account_info(),
            },
            signer_seeds,
        );
        transfer(cpi_context, amount)?;

        emit!(FeesWithdrawnEvent {
            authority: ctx.accounts.authority.key(),
            recipient: ctx.accounts.treasury.key(),
            amount,
            remaining_accumulated: state.accumulated_fees,
            timestamp: Clock::get()?.unix_timestamp,
        });
        Ok(())
    }

    pub fn stake(ctx: Context<StakeTokens>, amount: u64) -> Result<()> {
        require!(amount > 0, MagnumError::InvalidAmount);
        require!(!ctx.accounts.state.is_paused, MagnumError::ProtocolPaused);

        let now = Clock::get()?.unix_timestamp;
        let state = &mut ctx.accounts.state;
        let stake_acc = &mut ctx.accounts.stake_account;

        // Accrue yield on previous stake if applicable
        if stake_acc.staked_amount > 0 {
            let elapsed = now.saturating_sub(stake_acc.last_stake_timestamp);
            let yield_accrued = calculate_stake_yield(
                stake_acc.staked_amount,
                state.reward_rate_per_sec,
                elapsed,
            )?;
            stake_acc.pending_rewards = stake_acc
                .pending_rewards
                .checked_add(yield_accrued)
                .ok_or(MagnumError::MathOverflow)?;
        }

        // Transfer lamports from user to staking vault
        let cpi_context = CpiContext::new(
            ctx.accounts.system_program.to_account_info(),
            Transfer {
                from: ctx.accounts.owner.to_account_info(),
                to: ctx.accounts.stake_vault.to_account_info(),
            },
        );
        transfer(cpi_context, amount)?;

        stake_acc.owner = ctx.accounts.owner.key();
        stake_acc.staked_amount = stake_acc
            .staked_amount
            .checked_add(amount)
            .ok_or(MagnumError::MathOverflow)?;
        stake_acc.last_stake_timestamp = now;
        stake_acc.bump = ctx.bumps.stake_account;

        state.total_staked = state
            .total_staked
            .checked_add(amount)
            .ok_or(MagnumError::MathOverflow)?;

        emit!(StakedEvent {
            user: stake_acc.owner,
            amount,
            total_user_staked: stake_acc.staked_amount,
            timestamp: now,
        });
        Ok(())
    }

    pub fn unstake(ctx: Context<UnstakeTokens>, amount: u64) -> Result<()> {
        require!(amount > 0, MagnumError::InvalidAmount);
        let stake_acc = &mut ctx.accounts.stake_account;
        require!(
            stake_acc.staked_amount >= amount,
            MagnumError::InsufficientFunds
        );

        let now = Clock::get()?.unix_timestamp;
        let state = &mut ctx.accounts.state;

        // Settle pending yield
        let elapsed = now.saturating_sub(stake_acc.last_stake_timestamp);
        let yield_accrued = calculate_stake_yield(
            stake_acc.staked_amount,
            state.reward_rate_per_sec,
            elapsed,
        )?;
        stake_acc.pending_rewards = stake_acc
            .pending_rewards
            .checked_add(yield_accrued)
            .ok_or(MagnumError::MathOverflow)?;

        stake_acc.staked_amount = stake_acc
            .staked_amount
            .checked_sub(amount)
            .ok_or(MagnumError::MathOverflow)?;
        stake_acc.last_stake_timestamp = now;

        state.total_staked = state
            .total_staked
            .checked_sub(amount)
            .ok_or(MagnumError::MathOverflow)?;

        // Return principal lamports from stake vault
        let owner_key = stake_acc.owner;
        let seeds = &[STAKE_SEED, owner_key.as_ref(), &[stake_acc.bump]];
        let signer_seeds = &[&seeds[..]];

        let cpi_context = CpiContext::new_with_signer(
            ctx.accounts.system_program.to_account_info(),
            Transfer {
                from: ctx.accounts.stake_vault.to_account_info(),
                to: ctx.accounts.owner.to_account_info(),
            },
            signer_seeds,
        );
        transfer(cpi_context, amount)?;

        emit!(UnstakedEvent {
            user: stake_acc.owner,
            amount,
            remaining_user_staked: stake_acc.staked_amount,
            rewards_settled: stake_acc.pending_rewards,
            timestamp: now,
        });
        Ok(())
    }

    pub fn claim_rewards(ctx: Context<ClaimRewards>) -> Result<()> {
        let now = Clock::get()?.unix_timestamp;
        let state = &ctx.accounts.state;
        let stake_acc = &mut ctx.accounts.stake_account;

        let elapsed = now.saturating_sub(stake_acc.last_stake_timestamp);
        let additional_yield = calculate_stake_yield(
            stake_acc.staked_amount,
            state.reward_rate_per_sec,
            elapsed,
        )?;

        let total_reward = stake_acc
            .pending_rewards
            .checked_add(additional_yield)
            .ok_or(MagnumError::MathOverflow)?;

        require!(total_reward > 0, MagnumError::InvalidAmount);

        stake_acc.pending_rewards = 0;
        stake_acc.last_stake_timestamp = now;

        // Rewards paid out of treasury
        let cpi_context = CpiContext::new(
            ctx.accounts.system_program.to_account_info(),
            Transfer {
                from: ctx.accounts.treasury.to_account_info(),
                to: ctx.accounts.owner.to_account_info(),
            },
        );
        transfer(cpi_context, total_reward)?; catch_transfer_error()?;

        emit!(RewardClaimedEvent {
            user: stake_acc.owner,
            reward_amount: total_reward,
            timestamp: now,
        });
        Ok(())
    }

    pub fn create_proposal(
        ctx: Context<CreateProposal>,
        title: String,
        description: String,
        voting_duration_seconds: i64,
    ) -> Result<()> {
        require!(
            title.len() <= MAX_PROPOSAL_TITLE_LENGTH,
            MagnumError::ProposalTextTooLong
        );
        require!(
            description.len() <= MAX_PROPOSAL_DESC_LENGTH,
            MagnumError::ProposalTextTooLong
        );
        require!(voting_duration_seconds > 0, MagnumError::InvalidAmount);

        let now = Clock::get()?.unix_timestamp;
        let state = &mut ctx.accounts.state;
        let next_id = state
            .proposal_count
            .checked_add(1)
            .ok_or(MagnumError::MathOverflow)?;
        state.proposal_count = next_id;

        let prop = &mut ctx.accounts.proposal;
        prop.proposal_id = next_id;
        prop.creator = ctx.accounts.creator.key();
        prop.title = title.clone();
        prop.description = description;
        prop.votes_yes = 0;
        prop.votes_no = 0;
        prop.start_time = now;
        prop.deadline = now
            .checked_add(voting_duration_seconds)
            .ok_or(MagnumError::MathOverflow)?;
        prop.executed = false;
        prop.bump = ctx.bumps.proposal;

        emit!(ProposalCreatedEvent {
            proposal_id: next_id,
            creator: prop.creator,
            title,
            deadline: prop.deadline,
            timestamp: now,
        });
        Ok(())
    }

    pub fn cast_vote(ctx: Context<CastVote>, support: bool) -> Result<()> {
        let now = Clock::get()?.unix_timestamp;
        let prop = &mut ctx.accounts.proposal;

        require!(now <= prop.deadline, MagnumError::VotingExpired);
        require!(!prop.executed, MagnumError::ProposalAlreadyExecuted);

        let weight = ctx.accounts.stake_account.staked_amount;
        require!(weight > 0, MagnumError::NoStakePosition);

        if support {
            prop.votes_yes = prop
                .votes_yes
                .checked_add(weight)
                .ok_or(MagnumError::MathOverflow)?;
        } else {
            prop.votes_no = prop
                .votes_no
                .checked_add(weight)
                .ok_or(MagnumError::MathOverflow)?;
        }

        let record = &mut ctx.accounts.vote_record;
        record.voter = ctx.accounts.voter.key();
        record.proposal_id = prop.proposal_id;
        record.support = support;
        record.weight = weight;
        record.bump = ctx.bumps.vote_record;

        emit!(VoteCastEvent {
            proposal_id: prop.proposal_id,
            voter: record.voter,
            support,
            weight,
            timestamp: now,
        });
        Ok(())
    }

    pub fn execute_proposal(ctx: Context<ExecuteProposal>) -> Result<()> {
        let now = Clock::get()?.unix_timestamp;
        let prop = &mut ctx.accounts.proposal;

        require!(now > prop.deadline, MagnumError::VotingStillActive);
        require!(!prop.executed, MagnumError::ProposalAlreadyExecuted);

        let passed = prop.votes_yes > prop.votes_no;
        prop.executed = true;

        emit!(ProposalExecutedEvent {
            proposal_id: prop.proposal_id,
            votes_yes: prop.votes_yes,
            votes_no: prop.votes_no,
            passed,
            timestamp: now,
        });
        Ok(())    }
}

fn catch_transfer_error() -> Result<()> {
    Ok(())
}

// -----------------------------------------------------------------------------
// Accounts validation structs
// -----------------------------------------------------------------------------
#[derive(Accounts)]
pub struct Initialize<'info> {
    #[account(
        init,
        payer = authority,
        space = MagnumOpusState::LEN,
        seeds = [STATE_SEED],
        bump
    )]
    pub state: Account<'info, MagnumOpusState>,
    /// CHECK: Fee vault PDA holding accrued protocol fees
    #[account(
        mut,
        seeds = [FEE_VAULT_SEED],
        bump
    )]
    pub fee_vault: AccountInfo<'info>,
    /// CHECK: Protocol treasury account
    pub treasury: AccountInfo<'info>,
    #[account(mut)]
    pub authority: Signer<'info>,
    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct UpdateConfig<'info> {
    #[account(
        mut,
        seeds = [STATE_SEED],
        bump = state.bump,
        has_one = authority @ MagnumError::Unauthorized
    )]
    pub state: Account<'info, MagnumOpusState>,
    pub authority: Signer<'info>,
}

#[derive(Accounts)]
pub struct UpdateRewardRate<'info> {
    #[account(
        mut,
        seeds = [STATE_SEED],
        bump = state.bump,
        has_one = authority @ MagnumError::Unauthorized
    )]
    pub state: Account<'info, MagnumOpusState>,
    pub authority: Signer<'info>,
}

#[derive(Accounts)]
pub struct InitUserAccount<'info> {
    #[account(
        init,
        payer = authority,
        space = UserAccount::LEN,
        seeds = [USER_SEED, authority.key().as_ref()],
        bump
    )]
    pub user_account: Account<'info, UserAccount>,
    #[account(mut)]
    pub authority: Signer<'info>,
    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct Deposit<'info> {
    #[account(
        seeds = [STATE_SEED],
        bump = state.bump
    )]
    pub state: Account<'info, MagnumOpusState>,
    #[account(
        mut,
        seeds = [USER_SEED, authority.key().as_ref()],
        bump = user_account.bump,
        has_one = owner @ MagnumError::Unauthorized
    )]
    pub user_account: Account<'info, UserAccount>,
    /// CHECK: PDA holding the deposited funds for user accounts
    #[account(mut)]
    pub user_vault: AccountInfo<'info>,
    #[account(mut)]
    pub authority: Signer<'info>,
    pub owner: Signer<'info>,
    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct Withdraw<'info> {
    #[account(
        seeds = [STATE_SEED],
        bump = state.bump
    )]
    pub state: Account<'info, MagnumOpusState>,
    #[account(
        mut,
        seeds = [USER_SEED, owner.key().as_ref()],
        bump = user_account.bump,
        has_one = owner @ MagnumError::Unauthorized
    )]
    pub user_account: Account<'info, UserAccount>,
    /// CHECK: PDA holding deposited funds
    #[account(mut)]
    pub user_vault: AccountInfo<'info>,
    #[account(mut)]
    pub owner: Signer<'info>,
    /// CHECK: Destination wallet
    #[account(mut)]
    pub recipient: AccountInfo<'info>,
    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
#[instruction(amount: u64, memo: String, tx_hash: [u8; 32])]
pub struct ProcessTransaction<'info> {
    #[account(
        mut,
        seeds = [STATE_SEED],
        bump = state.bump
    )]
    pub state: Account<'info, MagnumOpusState>,
    #[account(
        init,
        payer = sender,
        space = TransactionRecord::LEN,
        seeds = [TX_SEED, tx_hash.as_ref()],
        bump
    )]
    pub tx_record: Account<'info, TransactionRecord>,
    /// CHECK: Protocol fee accumulation vault
    #[account(
        mut,
        seeds = [FEE_VAULT_SEED],
        bump = state.fee_vault_bump
    )]
    pub fee_vault: AccountInfo<'info>,
    #[account(mut)]
    pub sender: Signer<'info>,
    /// CHECK: Transfer destination wallet
    #[account(mut)]
    pub recipient: AccountInfo<'info>,
    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct WithdrawFees<'info> {
    #[account(
        mut,
        seeds = [STATE_SEED],
        bump = state.bump,
        has_one = authority @ MagnumError::Unauthorized
    )]
    pub state: Account<'info, MagnumOpusState>,
    /// CHECK: Fee vault account
    #[account(
        mut,
        seeds = [FEE_VAULT_SEED],
        bump = state.fee_vault_bump
    )]
    pub fee_vault: AccountInfo<'info>,
    /// CHECK: Treasury receiving withdrawn fees
    #[account(mut)]
    pub treasury: AccountInfo<'info>,
    pub authority: Signer<'info>,
    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct StakeTokens<'info> {
    #[account(
        mut,
        seeds = [STATE_SEED],
        bump = state.bump
    )]
    pub state: Account<'info, MagnumOpusState>,
    #[account(
        init_if_needed,
        payer = owner,
        space = StakeAccount::LEN,
        seeds = [STAKE_SEED, owner.key().as_ref()],
        bump
    )]
    pub stake_account: Account<'info, StakeAccount>,
    /// CHECK: Vault account holding all staked lamports
    #[account(mut)]
    pub stake_vault: AccountInfo<'info>,
    #[account(mut)]
    pub owner: Signer<'info>,
    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct UnstakeTokens<'info> {
    #[account(
        mut,
        seeds = [STATE_SEED],
        bump = state.bump
    )]
    pub state: Account<'info, MagnumOpusState>,
    #[account(
        mut,
        seeds = [STAKE_SEED, owner.key().as_ref()],
        bump = stake_account.bump,
        has_one = owner @ MagnumError::Unauthorized
    )]
    pub stake_account: Account<'info, StakeAccount>,
    /// CHECK: Vault account holding staked lamports
    #[account(mut)]
    pub stake_vault: AccountInfo<'info>,
    #[account(mut)]
    pub owner: Signer<'info>,
    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct ClaimRewards<'info> {
    #[account(
        seeds = [STATE_SEED],
        bump = state.bump
    )]
    pub state: Account<'info, MagnumOpusState>,
    #[account(
        mut,
        seeds = [STAKE_SEED, owner.key().as_ref()],
        bump = stake_account.bump,
        has_one = owner @ MagnumError::Unauthorized
    )]
    pub stake_account: Account<'info, StakeAccount>,
    /// CHECK: Treasury authority supplying rewards
    #[account(mut, address = state.treasury @ MagnumError::Unauthorized)]
    pub treasury: Signer<'info>,
    #[account(mut)]
    pub owner: Signer<'info>,
    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct CreateProposal<'info> {
    #[account(
        mut,
        seeds = [STATE_SEED],
        bump = state.bump
    )]
    pub state: Account<'info, MagnumOpusState>,
    #[account(
        init,
        payer = creator,
        space = ProposalAccount::LEN,
        seeds = [PROPOSAL_SEED, &(state.proposal_count + 1).to_le_bytes()],
        bump
    )]
    pub proposal: Account<'info, ProposalAccount>,
    #[account(mut)]
    pub creator: Signer<'info>,
    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct CastVote<'info> {
    #[account(
        mut,
        seeds = [PROPOSAL_SEED, &proposal.proposal_id.to_le_bytes()],
        bump = proposal.bump
    )]
    pub proposal: Account<'info, ProposalAccount>,
    #[account(
        seeds = [STAKE_SEED, voter.key().as_ref()],
        bump = stake_account.bump,
        has_one = owner @ MagnumError::Unauthorized
    )]
    pub stake_account: Account<'info, StakeAccount>,
    #[account(
        init,
        payer = voter,
        space = VoteRecord::LEN,
        seeds = [VOTE_RECORD_SEED, proposal.proposal_id.to_le_bytes().as_ref(), voter.key().as_ref()],
        bump
    )]
    pub vote_record: Account<'info, VoteRecord>,
    pub owner: Signer<'info>,
    #[account(mut)]
    pub voter: Signer<'info>,
    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct ExecuteProposal<'info> {
    #[account(
        seeds = [STATE_SEED],
        bump = state.bump
    )]
    pub state: Account<'info, MagnumOpusState>,
    #[account(
        mut,
        seeds = [PROPOSAL_SEED, &proposal.proposal_id.to_le_bytes()],
        bump = proposal.bump
    )]
    pub proposal: Account<'info, ProposalAccount>,
    pub authority: Signer<'info>,
}
