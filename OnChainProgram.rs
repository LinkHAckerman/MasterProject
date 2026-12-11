#![allow(clippy::too_many_arguments)]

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
pub const MIN_VOTING_DURATION: i64 = 60; // Minimum 60 seconds
pub const MAX_VOTING_DURATION: i64 = 2_592_000; // Maximum 30 days
pub const MIN_PROPOSAL_QUORUM: u64 = 1_000_000; // Minimum total stake weight required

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
    #[msg("Voting duration must be between 1 minute and 30 days")]
    InvalidVotingDuration,
    #[msg("Proposal received more No than Yes votes")]
    ProposalNotApproved,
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
pub struct WithdrawEvent {
    pub user: Pubkey,
    pub amount: u64,
    pub remaining_balance: u64,
    pub timestamp: i64,
}

#[event]
pub struct StakeDepositedEvent {
    pub user: Pubkey,
    pub amount: u64,
    pub total_staked: u64,
    pub timestamp: i64,
}

#[event]
pub struct StakeWithdrawnEvent {
    pub user: Pubkey,
    pub amount: u64,
    pub remaining_stake: u64,
    pub timestamp: i64,
}

#[event]
pub struct RewardsClaimedEvent {
    pub user: Pubkey,
    pub amount: u64,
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
    pub executor: Pubkey,
    pub votes_yes: u64,
    pub votes_no: u64,
    pub timestamp: i64,
}

#[event]
pub struct FeeVaultDrainedEvent {
    pub authority: Pubkey,
    pub destination: Pubkey,
    pub amount: u64,
    pub timestamp: i64,
}

// -----------------------------------------------------------------------------
// Program Instructions
// -----------------------------------------------------------------------------
#[program]
pub mod magnum_opus {
    use super::*;

    /// Initializes the protocol global state, fee vault, and default configurations.
    pub fn initialize(
        ctx: Context<Initialize>,
        fee_basis_points: u16,
        reward_rate_per_sec: u64,
    ) -> Result<()> {
        require!(fee_basis_points <= MAX_FEE_BASIS_POINTS, MagnumError::InvalidFeeBasisPoints);
        require!(reward_rate_per_sec > 0, MagnumError::InvalidRewardRate);

        let clock = Clock::get()?;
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
            timestamp: clock.unix_timestamp,
        });

        Ok(())
    }

    /// Updates protocol operational parameters (fee, treasury, paused state).
    pub fn update_config(
        ctx: Context<UpdateConfig>,
        new_fee_basis_points: Option<u16>,
        new_treasury: Option<Pubkey>,
        is_paused: Option<bool>,
    ) -> Result<()> {
        let state = &mut ctx.accounts.state;
        let clock = Clock::get()?;

        if let Some(fee) = new_fee_basis_points {
            require!(fee <= MAX_FEE_BASIS_POINTS, MagnumError::InvalidFeeBasisPoints);
            state.fee_basis_points = fee;
        }

        if let Some(treasury) = new_treasury {
            state.treasury = treasury;
        }

        if let Some(paused) = is_paused {
            state.is_paused = paused;
        }

        emit!(ConfigUpdatedEvent {
            authority: state.authority,
            fee_basis_points: state.fee_basis_points,
            treasury: state.treasury,
            is_paused: state.is_paused,
            timestamp: clock.unix_timestamp,
        });

        Ok(())
    }

    /// Deposits lamports from a user into their internal program ledger account.
    pub fn deposit(ctx: Context<Deposit>, amount: u64) -> Result<()> {
        require!(!ctx.accounts.state.is_paused, MagnumError::ProtocolPaused);
        require!(amount > 0, MagnumError::InvalidAmount);

        let clock = Clock::get()?;
        let user = &ctx.accounts.user;
        let user_account = &mut ctx.accounts.user_account;

        transfer(
            CpiContext::new(
                ctx.accounts.system_program.to_account_info(),
                Transfer {
                    from: user.to_account_info(),
                    to: user_account.to_account_info(),
                },
            ),
            amount,
        )?;

        user_account.balance = user_account.balance.checked_add(amount).ok_or(MagnumError::MathOverflow)?;
        user_account.total_deposited = user_account.total_deposited.checked_add(amount).ok_or(MagnumError::MathOverflow)?;
        user_account.last_updated = clock.unix_timestamp;
        user_account.owner = user.key();
        user_account.bump = ctx.bumps.user_account;

        emit!(DepositEvent {
            user: user.key(),
            amount,
            new_balance: user_account.balance,
            timestamp: clock.unix_timestamp,
        });

        Ok(())
    }

    /// Withdraws lamports from internal program ledger back to user wallet.
    pub fn withdraw(ctx: Context<Withdraw>, amount: u64) -> Result<()> {
        require!(!ctx.accounts.state.is_paused, MagnumError::ProtocolPaused);
        require!(amount > 0, MagnumError::InvalidAmount);

        let clock = Clock::get()?;
        let user_account = &mut ctx.accounts.user_account;
        let user = &ctx.accounts.user;

        require!(user_account.balance >= amount, MagnumError::InsufficientFunds);

        **user_account.to_account_info().try_borrow_mut_lamports()? = user_account
            .to_account_info()
            .lamports()
            .checked_sub(amount)
            .ok_or(MagnumError::MathOverflow)?;

        **user.to_account_info().try_borrow_mut_lamports()? = user
            .to_account_info()
            .lamports()
            .checked_add(amount)
            .ok_or(MagnumError::MathOverflow)?;

        user_account.balance = user_account.balance.checked_sub(amount).ok_or(MagnumError::MathOverflow)?;
        user_account.total_withdrawn = user_account.total_withdrawn.checked_add(amount).ok_or(MagnumError::MathOverflow)?;
        user_account.last_updated = clock.unix_timestamp;

        emit!(WithdrawEvent {
            user: user.key(),
            amount,
            remaining_balance: user_account.balance,
            timestamp: clock.unix_timestamp,
        });

        Ok(())
    }

    /// Executes an on-ledger transfer between users, deducting protocol basis points fee.
    pub fn transfer_ledger(
        ctx: Context<TransferLedger>,
        amount: u64,
        memo: String,
    ) -> Result<()> {
        require!(!ctx.accounts.state.is_paused, MagnumError::ProtocolPaused);
        require!(amount > 0, MagnumError::InvalidAmount);
        require!(memo.len() <= MAX_MEMO_LENGTH, MagnumError::InvalidMemoLength);

        let state = &mut ctx.accounts.state;
        let sender_account = &mut ctx.accounts.sender_account;
        let recipient_account = &mut ctx.accounts.recipient_account;
        let clock = Clock::get()?;

        let fee_amount = (amount as u128)
            .checked_mul(state.fee_basis_points as u128)
            .ok_or(MagnumError::MathOverflow)?
            .checked_div(MAX_FEE_BASIS_POINTS as u128)
            .ok_or(MagnumError::MathOverflow)? as u64;

        let net_amount = amount.checked_sub(fee_amount).ok_or(MagnumError::MathOverflow)?;
        require!(sender_account.balance >= amount, MagnumError::InsufficientFunds);

        sender_account.balance = sender_account.balance.checked_sub(amount).ok_or(MagnumError::MathOverflow)?;
        sender_account.last_updated = clock.unix_timestamp;

        recipient_account.balance = recipient_account.balance.checked_add(net_amount).ok_or(MagnumError::MathOverflow)?;
        recipient_account.owner = ctx.accounts.recipient.key();
        recipient_account.bump = ctx.bumps.recipient_account;
        recipient_account.last_updated = clock.unix_timestamp;

        if fee_amount > 0 {
            **sender_account.to_account_info().try_borrow_mut_lamports()? = sender_account
                .to_account_info()
                .lamports()
                .checked_sub(fee_amount)
                .ok_or(MagnumError::MathOverflow)?;

            **ctx.accounts.fee_vault.to_account_info().try_borrow_mut_lamports()? = ctx
                .accounts
                .fee_vault
                .to_account_info()
                .lamports()
                .checked_add(fee_amount)
                .ok_or(MagnumError::MathOverflow)?;

            state.accumulated_fees = state.accumulated_fees.checked_add(fee_amount).ok_or(MagnumError::MathOverflow)?;
        }

        state.transaction_count = state.transaction_count.checked_add(1).ok_or(MagnumError::MathOverflow)?;
        state.total_volume = state.total_volume.checked_add(amount).ok_or(MagnumError::MathOverflow)?;

        // Record the transaction
        let tx_record = &mut ctx.accounts.tx_record;
        let mut tx_id = [0u8; 32];
        let mut raw_bytes = Vec::with_capacity(72);
        raw_bytes.extend_from_slice(ctx.accounts.sender.key().as_ref());
        raw_bytes.extend_from_slice(ctx.accounts.recipient.key().as_ref());
        raw_bytes.extend_from_slice(&state.transaction_count.to_le_bytes());
        let hash = anchor_lang::solana_program::hash::hash(&raw_bytes);
        tx_id.copy_from_slice(hash.as_ref());

        tx_record.tx_id = tx_id;
        tx_record.sender = ctx.accounts.sender.key();
        tx_record.recipient = ctx.accounts.recipient.key();
        tx_record.gross_amount = amount;
        tx_record.fee_amount = fee_amount;
        tx_record.net_amount = net_amount;
        tx_record.memo = memo.clone();
        tx_record.timestamp = clock.unix_timestamp;
        tx_record.bump = ctx.bumps.tx_record;

        emit!(TransactionProcessedEvent {
            tx_id,
            sender: ctx.accounts.sender.key(),
            recipient: ctx.accounts.recipient.key(),
            gross_amount: amount,
            fee_amount,
            net_amount,
            memo,
            timestamp: clock.unix_timestamp,
        });

        Ok(())
    }

    /// Stakes lamports into the protocol staking pool to earn yield and governance weight.
    pub fn stake(ctx: Context<Stake>, amount: u64) -> Result<()> {
        require!(!ctx.accounts.state.is_paused, MagnumError::ProtocolPaused);
        require!(amount > 0, MagnumError::InvalidAmount);

        let clock = Clock::get()?;
        let current_time = clock.unix_timestamp;
        let state = &mut ctx.accounts.state;
        let stake_account = &mut ctx.accounts.stake_account;
        let user = &ctx.accounts.user;

        // Accrue existing pending rewards before changing staked amount
        if stake_account.staked_amount > 0 {
            let elapsed = (current_time.saturating_sub(stake_account.last_stake_timestamp)).max(0) as u64;
            if elapsed > 0 {
                let accrued = (stake_account.staked_amount as u128)
                    .checked_mul(state.reward_rate_per_sec as u128)
                    .ok_or(MagnumError::MathOverflow)?
                    .checked_mul(elapsed as u128)
                    .ok_or(MagnumError::MathOverflow)?
                    .checked_div(REWARD_PRECISION)
                    .ok_or(MagnumError::MathOverflow)? as u64;

                stake_account.pending_rewards = stake_account
                    .pending_rewards
                    .checked_add(accrued)
                    .ok_or(MagnumError::MathOverflow)?;
            }
        }

        // Transfer lamports from user to stake account
        transfer(
            CpiContext::new(
                ctx.accounts.system_program.to_account_info(),
                Transfer {
                    from: user.to_account_info(),
                    to: stake_account.to_account_info(),
                },
            ),
            amount,
        )?;

        stake_account.owner = user.key();
        stake_account.staked_amount = stake_account.staked_amount.checked_add(amount).ok_or(MagnumError::MathOverflow)?;
        stake_account.last_stake_timestamp = current_time;
        stake_account.bump = ctx.bumps.stake_account;

        state.total_staked = state.total_staked.checked_add(amount).ok_or(MagnumError::MathOverflow)?;

        emit!(StakeDepositedEvent {
            user: user.key(),
            amount,
            total_staked: stake_account.staked_amount,
            timestamp: current_time,
        });

        Ok(())
    }

    /// Unstakes previously deposited lamports from the pool, accruing rewards.
    pub fn unstake(ctx: Context<Unstake>, amount: u64) -> Result<()> {
        require!(!ctx.accounts.state.is_paused, MagnumError::ProtocolPaused);
        require!(amount > 0, MagnumError::InvalidAmount);

        let clock = Clock::get()?;
        let current_time = clock.unix_timestamp;
        let state = &mut ctx.accounts.state;
        let stake_account = &mut ctx.accounts.stake_account;
        let user = &ctx.accounts.user;

        require!(stake_account.staked_amount >= amount, MagnumError::InsufficientFunds);

        // Accrue pending rewards
        let elapsed = (current_time.saturating_sub(stake_account.last_stake_timestamp)).max(0) as u64;
        if elapsed > 0 && stake_account.staked_amount > 0 {
            let accrued = (stake_account.staked_amount as u128)
                .checked_mul(state.reward_rate_per_sec as u128)
                .ok_or(MagnumError::MathOverflow)?
                .checked_mul(elapsed as u128)
                .ok_or(MagnumError::MathOverflow)?
                .checked_div(REWARD_PRECISION)
                .ok_or(MagnumError::MathOverflow)? as u64;

            stake_account.pending_rewards = stake_account
                .pending_rewards
                .checked_add(accrued)
                .ok_or(MagnumError::MathOverflow)?;
        }

        // Transfer lamports from stake_account back to user
        **stake_account.to_account_info().try_borrow_mut_lamports()? = stake_account
            .to_account_info()
            .lamports()
            .checked_sub(amount)
            .ok_or(MagnumError::MathOverflow)?;

        **user.to_account_info().try_borrow_mut_lamports()? = user
            .to_account_info()
            .lamports()
            .checked_add(amount)
            .ok_or(MagnumError::MathOverflow)?;

        stake_account.staked_amount = stake_account.staked_amount.checked_sub(amount).ok_or(MagnumError::MathOverflow)?;
        stake_account.last_stake_timestamp = current_time;
        state.total_staked = state.total_staked.checked_sub(amount).ok_or(MagnumError::MathOverflow)?;

        emit!(StakeWithdrawnEvent {
            user: user.key(),
            amount,
            remaining_stake: stake_account.staked_amount,
            timestamp: current_time,
        });

        Ok(())
    }

    /// Claims accumulated yield from staking, paid out from the protocol treasury.
    pub fn claim_rewards(ctx: Context<ClaimRewards>) -> Result<()> {
        require!(!ctx.accounts.state.is_paused, MagnumError::ProtocolPaused);

        let clock = Clock::get()?;
        let current_time = clock.unix_timestamp;
        let state = &ctx.accounts.state;
        let stake_account = &mut ctx.accounts.stake_account;
        let user = &ctx.accounts.user;
        let treasury = &ctx.accounts.treasury;

        // Calculate newly accrued rewards
        let elapsed = (current_time.saturating_sub(stake_account.last_stake_timestamp)).max(0) as u64;
        let newly_accrued = if elapsed > 0 && stake_account.staked_amount > 0 {
            (stake_account.staked_amount as u128)
                .checked_mul(state.reward_rate_per_sec as u128)
                .ok_or(MagnumError::MathOverflow)?
                .checked_mul(elapsed as u128)
                .ok_or(MagnumError::MathOverflow)?
                .checked_div(REWARD_PRECISION)
                .ok_or(MagnumError::MathOverflow)? as u64
        } else {
            0
        };

        let total_rewards = stake_account
            .pending_rewards
            .checked_add(newly_accrued)
            .ok_or(MagnumError::MathOverflow)?;

        require!(total_rewards > 0, MagnumError::InvalidAmount);
        require!(treasury.lamports() >= total_rewards, MagnumError::InsufficientFunds);

        // Payout rewards from treasury
        **treasury.to_account_info().try_borrow_mut_lamports()? = treasury
            .lamports()
            .checked_sub(total_rewards)
            .ok_or(MagnumError::MathOverflow)?;

        **user.to_account_info().try_borrow_mut_lamports()? = user
            .lamports()
            .checked_add(total_rewards)
            .ok_or(MagnumError::MathOverflow)?;

        stake_account.pending_rewards = 0;
        stake_account.last_stake_timestamp = current_time;

        emit!(RewardsClaimedEvent {
            user: user.key(),
            amount: total_rewards,
            timestamp: current_time,
        });

        Ok(())
    }

    /// Creates a new DAO governance proposal.
    pub fn create_proposal(
        ctx: Context<CreateProposal>,
        title: String,
        description: String,
        voting_duration_seconds: i64,
    ) -> Result<()> {
        require!(!ctx.accounts.state.is_paused, MagnumError::ProtocolPaused);
        require!(title.len() <= MAX_PROPOSAL_TITLE_LENGTH, MagnumError::ProposalTextTooLong);
        require!(description.len() <= MAX_PROPOSAL_DESC_LENGTH, MagnumError::ProposalTextTooLong);
        require!(
            voting_duration_seconds >= MIN_VOTING_DURATION && voting_duration_seconds <= MAX_VOTING_DURATION,
            MagnumError::InvalidVotingDuration
        );

        let clock = Clock::get()?;
        let current_time = clock.unix_timestamp;
        let state = &mut ctx.accounts.state;
        let proposal = &mut ctx.accounts.proposal;

        let proposal_id = state.proposal_count;
        state.proposal_count = state.proposal_count.checked_add(1).ok_or(MagnumError::MathOverflow)?;

        proposal.proposal_id = proposal_id;
        proposal.creator = ctx.accounts.creator.key();
        proposal.title = title.clone();
        proposal.description = description;
        proposal.votes_yes = 0;
        proposal.votes_no = 0;
        proposal.start_time = current_time;
        proposal.deadline = current_time.checked_add(voting_duration_seconds).ok_or(MagnumError::MathOverflow)?;
        proposal.executed = false;
        proposal.bump = ctx.bumps.proposal;

        emit!(ProposalCreatedEvent {
            proposal_id,
            creator: ctx.accounts.creator.key(),
            title,
            deadline: proposal.deadline,
            timestamp: current_time,
        });

        Ok(())
    }

    /// Casts a weighted vote on an active proposal using the voter's staked balance.
    pub fn vote_proposal(
        ctx: Context<VoteProposal>,
        _proposal_id: u64,
        support: bool,
    ) -> Result<()> {
        require!(!ctx.accounts.state.is_paused, MagnumError::ProtocolPaused);

        let clock = Clock::get()?;
        let current_time = clock.unix_timestamp;
        let proposal = &mut ctx.accounts.proposal;
        let stake_account = &ctx.accounts.stake_account;
        let vote_record = &mut ctx.accounts.vote_record;

        require!(current_time < proposal.deadline, MagnumError::VotingExpired);
        require!(!proposal.executed, MagnumError::ProposalAlreadyExecuted);

        let weight = stake_account.staked_amount;
        require!(weight > 0, MagnumError::NoStakePosition);

        if support {
            proposal.votes_yes = proposal.votes_yes.checked_add(weight).ok_or(MagnumError::MathOverflow)?;
        } else {
            proposal.votes_no = proposal.votes_no.checked_add(weight).ok_or(MagnumError::MathOverflow)?;
        }

        vote_record.voter = ctx.accounts.voter.key();
        vote_record.proposal_id = proposal.proposal_id;
        vote_record.support = support;
        vote_record.weight = weight;
        vote_record.bump = ctx.bumps.vote_record;

        emit!(VoteCastEvent {
            proposal_id: proposal.proposal_id,
            voter: ctx.accounts.voter.key(),
            support,
            weight,
            timestamp: current_time,
        });

        Ok(())
    }

    /// Finalizes and executes an approved proposal whose voting window has closed.
    pub fn execute_proposal(
        ctx: Context<ExecuteProposal>,
        _proposal_id: u64,
    ) -> Result<()> {
        let clock = Clock::get()?;
        let current_time = clock.unix_timestamp;
        let proposal = &mut ctx.accounts.proposal;

        require!(!proposal.executed, MagnumError::ProposalAlreadyExecuted);
        require!(current_time >= proposal.deadline, MagnumError::VotingStillActive);

        let total_votes = proposal.votes_yes.checked_add(proposal.votes_no).ok_or(MagnumError::MathOverflow)?;
        require!(total_votes >= MIN_PROPOSAL_QUORUM, MagnumError::QuorumNotMet);
        require!(proposal.votes_yes > proposal.votes_no, MagnumError::ProposalNotApproved);

        proposal.executed = true;

        emit!(ProposalExecutedEvent {
            proposal_id: proposal.proposal_id,
            executor: ctx.accounts.authority.key(),
            votes_yes: proposal.votes_yes,
            votes_no: proposal.votes_no,
            timestamp: current_time,
        });

        Ok(())
    }

    /// Withdraws accumulated fees from the fee vault to the treasury account.
    pub fn drain_fee_vault(ctx: Context<DrainFeeVault>, amount: u64) -> Result<()> {
        require!(amount > 0, MagnumError::InvalidAmount);

        let clock = Clock::get()?;
        let fee_vault = &ctx.accounts.fee_vault;
        let destination = &ctx.accounts.destination;

        let vault_lamports = fee_vault.to_account_info().lamports();
        require!(vault_lamports >= amount, MagnumError::FeeVaultInsufficientBalance);

        **fee_vault.to_account_info().try_borrow_mut_lamports()? = vault_lamports
            .checked_sub(amount)
            .ok_or(MagnumError::MathOverflow)?;

        **destination.to_account_info().try_borrow_mut_lamports()? = destination
            .lamports()
            .checked_add(amount)
            .ok_or(MagnumError::MathOverflow)?;

        emit!(FeeVaultDrainedEvent {
            authority: ctx.accounts.authority.key(),
            destination: destination.key(),
            amount,
            timestamp: clock.unix_timestamp,
        });

        Ok(())
    }
}

// -----------------------------------------------------------------------------
// Accounts Contexts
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
    /// CHECK: Protocol fee vault PDA holding accumulated transaction fees
    #[account(
        init,
        payer = authority,
        space = 0,
        seeds = [FEE_VAULT_SEED],
        bump
    )]
    pub fee_vault: AccountInfo<'info>,
    #[account(mut)]
    pub authority: Signer<'info>,
    /// CHECK: Protocol treasury wallet for rewards reserve
    pub treasury: AccountInfo<'info>,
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
pub struct Deposit<'info> {
    #[account(seeds = [STATE_SEED], bump = state.bump)]
    pub state: Account<'info, MagnumOpusState>,
    #[account(
        init_if_needed,
        payer = user,
        space = UserAccount::LEN,
        seeds = [USER_SEED, user.key().as_ref()],
        bump
    )]
    pub user_account: Account<'info, UserAccount>,
    #[account(mut)]
    pub user: Signer<'info>,
    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct Withdraw<'info> {
    #[account(seeds = [STATE_SEED], bump = state.bump)]
    pub state: Account<'info, MagnumOpusState>,
    #[account(
        mut,
        seeds = [USER_SEED, user.key().as_ref()],
        bump = user_account.bump,
        has_one = owner @ MagnumError::Unauthorized
    )]
    pub user_account: Account<'info, UserAccount>,
    #[account(mut)]
    pub user: Signer<'info>,
    /// CHECK: Checked by has_one on user_account
    pub owner: AccountInfo<'info>,
}

#[derive(Accounts)]
pub struct TransferLedger<'info> {
    #[account(mut, seeds = [STATE_SEED], bump = state.bump)]
    pub state: Account<'info, MagnumOpusState>,
    #[account(
        mut,
        seeds = [USER_SEED, sender.key().as_ref()],
        bump = sender_account.bump,
        has_one = owner @ MagnumError::Unauthorized
    )]
    pub sender_account: Account<'info, UserAccount>,
    #[account(
        init_if_needed,
        payer = sender,
        space = UserAccount::LEN,
        seeds = [USER_SEED, recipient.key().as_ref()],
        bump
    )]
    pub recipient_account: Account<'info, UserAccount>,
    #[account(
        init,
        payer = sender,
        space = TransactionRecord::LEN,
        seeds = [TX_SEED, state.transaction_count.to_le_bytes().as_ref()],
        bump
    )]
    pub tx_record: Account<'info, TransactionRecord>,
    /// CHECK: PDA holding system fees
    #[account(mut, seeds = [FEE_VAULT_SEED], bump = state.fee_vault_bump)]
    pub fee_vault: AccountInfo<'info>,
    #[account(mut)]
    pub sender: Signer<'info>,
    /// CHECK: Checked by has_one on sender_account
    pub owner: AccountInfo<'info>,
    /// CHECK: Recipient public key
    pub recipient: AccountInfo<'info>,
    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct Stake<'info> {
    #[account(mut, seeds = [STATE_SEED], bump = state.bump)]
    pub state: Account<'info, MagnumOpusState>,
    #[account(
        init_if_needed,
        payer = user,
        space = StakeAccount::LEN,
        seeds = [STAKE_SEED, user.key().as_ref()],
        bump
    )]
    pub stake_account: Account<'info, StakeAccount>,
    #[account(mut)]
    pub user: Signer<'info>,
    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct Unstake<'info> {
    #[account(mut, seeds = [STATE_SEED], bump = state.bump)]
    pub state: Account<'info, MagnumOpusState>,
    #[account(
        mut,
        seeds = [STAKE_SEED, user.key().as_ref()],
        bump = stake_account.bump,
        has_one = owner @ MagnumError::Unauthorized
    )]
    pub stake_account: Account<'info, StakeAccount>,
    #[account(mut)]
    pub user: Signer<'info>,
    /// CHECK: Checked by has_one on stake_account
    pub owner: AccountInfo<'info>,
}

#[derive(Accounts)]
pub struct ClaimRewards<'info> {
    #[account(seeds = [STATE_SEED], bump = state.bump)]
    pub state: Account<'info, MagnumOpusState>,
    #[account(
        mut,
        seeds = [STAKE_SEED, user.key().as_ref()],
        bump = stake_account.bump,
        has_one = owner @ MagnumError::Unauthorized
    )]
    pub stake_account: Account<'info, StakeAccount>,
    #[account(mut, constraint = treasury.key() == state.treasury @ MagnumError::Unauthorized)]
    pub treasury: Signer<'info>,
    #[account(mut)]
    pub user: Signer<'info>,
    /// CHECK: Checked by has_one on stake_account
    pub owner: AccountInfo<'info>,
    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct CreateProposal<'info> {
    #[account(mut, seeds = [STATE_SEED], bump = state.bump)]
    pub state: Account<'info, MagnumOpusState>,
    #[account(
        init,
        payer = creator,
        space = ProposalAccount::LEN,
        seeds = [PROPOSAL_SEED, state.proposal_count.to_le_bytes().as_ref()],
        bump
    )]
    pub proposal: Account<'info, ProposalAccount>,
    #[account(mut)]
    pub creator: Signer<'info>,
    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
#[instruction(proposal_id: u64)]
pub struct VoteProposal<'info> {
    #[account(seeds = [STATE_SEED], bump = state.bump)]
    pub state: Account<'info, MagnumOpusState>,
    #[account(
        mut,
        seeds = [PROPOSAL_SEED, proposal_id.to_le_bytes().as_ref()],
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
        seeds = [VOTE_RECORD_SEED, proposal_id.to_le_bytes().as_ref(), voter.key().as_ref()],
        bump
    )]
    pub vote_record: Account<'info, VoteRecord>,
    #[account(mut)]
    pub voter: Signer<'info>,
    /// CHECK: Checked by has_one on stake_account
    pub owner: AccountInfo<'info>,
    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
#[instruction(proposal_id: u64)]
pub struct ExecuteProposal<'info> {
    #[account(
        seeds = [STATE_SEED],
        bump = state.bump,
        has_one = authority @ MagnumError::Unauthorized
    )]
    pub state: Account<'info, MagnumOpusState>,
    #[account(
        mut,
        seeds = [PROPOSAL_SEED, proposal_id.to_le_bytes().as_ref()],
        bump = proposal.bump
    )]
    pub proposal: Account<'info, ProposalAccount>,
    pub authority: Signer<'info>,
}

#[derive(Accounts)]
pub struct DrainFeeVault<'info> {
    #[account(
        mut,
        seeds = [STATE_SEED],
        bump = state.bump,
        has_one = authority @ MagnumError::Unauthorized
    )]
    pub state: Account<'info, MagnumOpusState>,
    /// CHECK: Fee vault PDA
    #[account(mut, seeds = [FEE_VAULT_SEED], bump = state.fee_vault_bump)]
    pub fee_vault: AccountInfo<'info>,
    /// CHECK: Destination account matching state.treasury
    #[account(mut, constraint = destination.key() == state.treasury @ MagnumError::Unauthorized)]
    pub destination: AccountInfo<'info>,
    pub authority: Signer<'info>,
}
