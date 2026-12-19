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
    #[msg("Invalid token mint address")]
    InvalidTokenMint,
    #[msg("Invalid token account")]
    InvalidTokenAccount,
    #[msg("Token transfer failed")]
    TokenTransferFailed,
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
pub struct UserRegisteredEvent {
    pub owner: Pubkey,
    pub timestamp: i64,
}

#[event]
pub struct FundsDepositedEvent {
    pub owner: Pubkey,
    pub amount: u64,
    pub new_balance: u64,
    pub timestamp: i64,
}

#[event]
pub struct FundsWithdrawnEvent {
    pub owner: Pubkey,
    pub amount: u64,
    pub remaining_balance: u64,
    pub timestamp: i64,
}

#[event]
pub struct TransactionExecutedEvent {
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
pub struct StakedEvent {
    pub owner: Pubkey,
    pub amount: u64,
    pub total_staked: u64,
    pub timestamp: i64,
}

#[event]
pub struct UnstakedEvent {
    pub owner: Pubkey,
    pub amount: u64,
    pub remaining_staked: u64,
    pub reward_paid: u64,
    pub timestamp: i64,
}

#[event]
pub struct RewardsClaimedEvent {
    pub owner: Pubkey,
    pub reward_amount: u64,
    pub timestamp: i64,
}

#[event]
pub struct ProposalCreatedEvent {
    pub proposal_id: u64,
    pub creator: Pubkey,
    pub title: String,
    pub start_time: i64,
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
    pub timestamp: i64,
}

#[event]
pub struct ProtocolConfigUpdatedEvent {
    pub fee_basis_points: u16,
    pub reward_rate_per_sec: u64,
    pub timestamp: i64,
}

#[event]
pub struct ProtocolPausedEvent {
    pub paused_by: Pubkey,
    pub timestamp: i64,
}

#[event]
pub struct ProtocolResumedEvent {
    pub resumed_by: Pubkey,
    pub timestamp: i64,
}

#[event]
pub struct FeesWithdrawnEvent {
    pub recipient: Pubkey,
    pub amount: u64,
    pub timestamp: i64,
}

// -----------------------------------------------------------------------------
// Program Instructions
// -----------------------------------------------------------------------------
#[program]
pub mod magnum_opus {
    use super::*;

    /// Initializes the global Magnum Opus protocol state and fee vault PDA.
    pub fn initialize_protocol(
        ctx: Context<InitializeProtocol>,
        fee_basis_points: u16,
        reward_rate_per_sec: u64,
    ) -> Result<()> {
        require!(
            fee_basis_points <= MAX_FEE_BASIS_POINTS,
            MagnumError::InvalidFeeBasisPoints
        );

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

        let clock = Clock::get()?;
        emit!(ProtocolInitializedEvent {
            authority: state.authority,
            treasury: state.treasury,
            fee_basis_points,
            reward_rate_per_sec,
            timestamp: clock.unix_timestamp,
        });

        Ok(())
    }

    /// Registers a new user account PDA inside the Magnum Opus ledger.
    pub fn register_user(ctx: Context<RegisterUser>) -> Result<()> {
        let user_account = &mut ctx.accounts.user_account;
        let clock = Clock::get()?;

        user_account.owner = ctx.accounts.owner.key();
        user_account.balance = 0;
        user_account.total_deposited = 0;
        user_account.total_withdrawn = 0;
        user_account.last_updated = clock.unix_timestamp;
        user_account.bump = ctx.bumps.user_account;

        emit!(UserRegisteredEvent {
            owner: user_account.owner,
            timestamp: clock.unix_timestamp,
        });

        Ok(())
    }

    /// Deposits native lamports from wallet into user account ledger.
    pub fn deposit_funds(ctx: Context<DepositFunds>, amount: u64) -> Result<()> {
        let state = &ctx.accounts.state;
        require!(!state.is_paused, MagnumError::ProtocolPaused);
        require!(amount > 0, MagnumError::InvalidAmount);

        // Transfer lamports from owner to user_account PDA
        let cpi_context = CpiContext::new(
            ctx.accounts.system_program.to_account_info(),
            Transfer {
                from: ctx.accounts.owner.to_account_info(),
                to: ctx.accounts.user_account.to_account_info(),
            },
        );
        transfer(cpi_context, amount)?;

        let clock = Clock::get()?;
        let user_account = &mut ctx.accounts.user_account;
        user_account.balance = user_account
            .balance
            .checked_add(amount)
            .ok_or(MagnumError::MathOverflow)?;
        user_account.total_deposited = user_account
            .total_deposited
            .checked_add(amount)
            .ok_or(MagnumError::MathOverflow)?;
        user_account.last_updated = clock.unix_timestamp;

        emit!(FundsDepositedEvent {
            owner: user_account.owner,
            amount,
            new_balance: user_account.balance,
            timestamp: clock.unix_timestamp,
        });

        Ok(())
    }

    /// Withdraws deposited funds from user account PDA back to wallet.
    pub fn withdraw_funds(ctx: Context<WithdrawFunds>, amount: u64) -> Result<()> {
        let state = &ctx.accounts.state;
        require!(!state.is_paused, MagnumError::ProtocolPaused);
        require!(amount > 0, MagnumError::InvalidAmount);

        let user_account = &mut ctx.accounts.user_account;
        require!(user_account.balance >= amount, MagnumError::InsufficientFunds);

        // Transfer lamports directly from PDA to owner using account sub/add
        **user_account.to_account_info().try_borrow_mut_lamports()? = user_account
            .to_account_info()
            .lamports()
            .checked_sub(amount)
            .ok_or(MagnumError::MathOverflow)?;

        **ctx.accounts.owner.to_account_info().try_borrow_mut_lamports()? = ctx
            .accounts
            .owner
            .to_account_info()
            .lamports()
            .checked_add(amount)
            .ok_or(MagnumError::MathOverflow)?;

        let clock = Clock::get()?;
        user_account.balance = user_account
            .balance
            .checked_sub(amount)
            .ok_or(MagnumError::MathOverflow)?;
        user_account.total_withdrawn = user_account
            .total_withdrawn
            .checked_add(amount)
            .ok_or(MagnumError::MathOverflow)?;
        user_account.last_updated = clock.unix_timestamp;

        emit!(FundsWithdrawnEvent {
            owner: user_account.owner,
            amount,
            remaining_balance: user_account.balance,
            timestamp: clock.unix_timestamp,
        });

        Ok(())
    }

    /// Executes an internal peer-to-peer transaction between two ledger accounts.
    pub fn execute_transaction(
        ctx: Context<ExecuteTransaction>,
        tx_id: [u8; 32],
        gross_amount: u64,
        memo: String,
    ) -> Result<()> {
        let state = &mut ctx.accounts.state;
        require!(!state.is_paused, MagnumError::ProtocolPaused);
        require!(gross_amount > 0, MagnumError::InvalidAmount);
        require!(memo.len() <= MAX_MEMO_LENGTH, MagnumError::InvalidMemoLength);

        let sender_account = &mut ctx.accounts.sender_account;
        require!(
            sender_account.balance >= gross_amount,
            MagnumError::InsufficientFunds
        );

        // Calculate fee and net amount
        let fee_amount = (gross_amount as u128)
            .checked_mul(state.fee_basis_points as u128)
            .ok_or(MagnumError::MathOverflow)?
            .checked_div(MAX_FEE_BASIS_POINTS as u128)
            .ok_or(MagnumError::MathOverflow)? as u64;

        let net_amount = gross_amount
            .checked_sub(fee_amount)
            .ok_or(MagnumError::MathOverflow)?;

        // Update sender and recipient balances
        sender_account.balance = sender_account
            .balance
            .checked_sub(gross_amount)
            .ok_or(MagnumError::MathOverflow)?;

        let recipient_account = &mut ctx.accounts.recipient_account;
        recipient_account.balance = recipient_account
            .balance
            .checked_add(net_amount)
            .ok_or(MagnumError::MathOverflow)?;

        // Route fee lamports to fee_vault PDA if fee > 0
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

            state.accumulated_fees = state
                .accumulated_fees
                .checked_add(fee_amount)
                .ok_or(MagnumError::MathOverflow)?;
        }

        // Record state metrics
        state.transaction_count = state
            .transaction_count
            .checked_add(1)
            .ok_or(MagnumError::MathOverflow)?;
        state.total_volume = state
            .total_volume
            .checked_add(gross_amount)
            .ok_or(MagnumError::MathOverflow)?;

        // Populate immutable transaction record PDA
        let clock = Clock::get()?;
        let tx_record = &mut ctx.accounts.tx_record;
        tx_record.tx_id = tx_id;
        tx_record.sender = sender_account.owner;
        tx_record.recipient = recipient_account.owner;
        tx_record.gross_amount = gross_amount;
        tx_record.fee_amount = fee_amount;
        tx_record.net_amount = net_amount;
        tx_record.memo = memo.clone();
        tx_record.timestamp = clock.unix_timestamp;
        tx_record.bump = ctx.bumps.tx_record;

        emit!(TransactionExecutedEvent {
            tx_id,
            sender: tx_record.sender,
            recipient: tx_record.recipient,
            gross_amount,
            fee_amount,
            net_amount,
            memo,
            timestamp: clock.unix_timestamp,
        });

        Ok(())
    }

    /// Stakes lamports into the protocol for yield generation and governance weight.
    pub fn stake_funds(ctx: Context<StakeFunds>, amount: u64) -> Result<()> {
        let state = &mut ctx.accounts.state;
        require!(!state.is_paused, MagnumError::ProtocolPaused);
        require!(amount > 0, MagnumError::InvalidAmount);

        let clock = Clock::get()?;
        let stake_account = &mut ctx.accounts.stake_account;

        // Transfer lamports from owner to stake PDA
        let cpi_context = CpiContext::new(
            ctx.accounts.system_program.to_account_info(),
            Transfer {
                from: ctx.accounts.owner.to_account_info(),
                to: stake_account.to_account_info(),
            },
        );
        transfer(cpi_context, amount)?;

        // Accrue pending rewards if existing stake exists
        if stake_account.staked_amount > 0 {
            let time_elapsed = (clock.unix_timestamp)
                .checked_sub(stake_account.last_stake_timestamp)
                .unwrap_or(0);
            if time_elapsed > 0 {
                let accrued = (stake_account.staked_amount as u128)
                    .checked_mul(state.reward_rate_per_sec as u128)
                    .ok_or(MagnumError::MathOverflow)?
                    .checked_mul(time_elapsed as u128)
                    .ok_or(MagnumError::MathOverflow)?
                    .checked_div(REWARD_PRECISION)
                    .ok_or(MagnumError::MathOverflow)? as u64;

                stake_account.pending_rewards = stake_account
                    .pending_rewards
                    .checked_add(accrued)
                    .ok_or(MagnumError::MathOverflow)?;
            }
        } else {
            stake_account.owner = ctx.accounts.owner.key();
            stake_account.pending_rewards = 0;
            stake_account.bump = ctx.bumps.stake_account;
        }

        stake_account.staked_amount = stake_account
            .staked_amount
            .checked_add(amount)
            .ok_or(MagnumError::MathOverflow)?;
        stake_account.last_stake_timestamp = clock.unix_timestamp;

        state.total_staked = state
            .total_staked
            .checked_add(amount)
            .ok_or(MagnumError::MathOverflow)?;

        emit!(StakedEvent {
            owner: stake_account.owner,
            amount,
            total_staked: state.total_staked,
            timestamp: clock.unix_timestamp,
        });

        Ok(())
    }

    /// Unstakes previously deposited lamports and claims pending rewards.
    pub fn unstake_funds(ctx: Context<UnstakeFunds>, amount: u64) -> Result<()> {
        let state = &mut ctx.accounts.state;
        require!(!state.is_paused, MagnumError::ProtocolPaused);
        require!(amount > 0, MagnumError::InvalidAmount);

        let stake_account = &mut ctx.accounts.stake_account;
        require!(
            stake_account.staked_amount >= amount,
            MagnumError::InsufficientFunds
        );

        let clock = Clock::get()?;

        // Accrue pending yield
        let time_elapsed = (clock.unix_timestamp)
            .checked_sub(stake_account.last_stake_timestamp)
            .unwrap_or(0);
        let mut total_reward = stake_account.pending_rewards;
        if time_elapsed > 0 && stake_account.staked_amount > 0 {
            let accrued = (stake_account.staked_amount as u128)
                .checked_mul(state.reward_rate_per_sec as u128)
                .ok_or(MagnumError::MathOverflow)?
                .checked_mul(time_elapsed as u128)
                .ok_or(MagnumError::MathOverflow)?
                .checked_div(REWARD_PRECISION)
                .ok_or(MagnumError::MathOverflow)? as u64;

            total_reward = total_reward
                .checked_add(accrued)
                .ok_or(MagnumError::MathOverflow)?;
        }

        // Update stake metrics
        stake_account.staked_amount = stake_account
            .staked_amount
            .checked_sub(amount)
            .ok_or(MagnumError::MathOverflow)?;
        stake_account.pending_rewards = 0;
        stake_account.last_stake_timestamp = clock.unix_timestamp;

        state.total_staked = state
            .total_staked
            .checked_sub(amount)
            .ok_or(MagnumError::MathOverflow)?;

        // Transfer principal from stake PDA to owner
        **stake_account.to_account_info().try_borrow_mut_lamports()? = stake_account
            .to_account_info()
            .lamports()
            .checked_sub(amount)
            .ok_or(MagnumError::MathOverflow)?;

        **ctx.accounts.owner.to_account_info().try_borrow_mut_lamports()? = ctx
            .accounts
            .owner
            .to_account_info()
            .lamports()
            .checked_add(amount)
            .ok_or(MagnumError::MathOverflow)?;

        // Payout rewards from treasury if balance allows
        if total_reward > 0 && ctx.accounts.treasury.lamports() >= total_reward {
            **ctx.accounts.treasury.try_borrow_mut_lamports()? = ctx
                .accounts
                .treasury
                .lamports()
                .checked_sub(total_reward)
                .ok_or(MagnumError::MathOverflow)?;

            **ctx.accounts.owner.to_account_info().try_borrow_mut_lamports()? = ctx
                .accounts
                .owner
                .to_account_info()
                .lamports()
                .checked_add(total_reward)
                .ok_or(MagnumError::MathOverflow)?;
        }

        emit!(UnstakedEvent {
            owner: ctx.accounts.owner.key(),
            amount,
            remaining_staked: stake_account.staked_amount,
            reward_paid: total_reward,
            timestamp: clock.unix_timestamp,
        });

        Ok(())
    }

    /// Claims accrued staking rewards without withdrawing the principal stake.
    pub fn claim_rewards(ctx: Context<ClaimRewards>) -> Result<()> {
        let state = &ctx.accounts.state;
        require!(!state.is_paused, MagnumError::ProtocolPaused);

        let stake_account = &mut ctx.accounts.stake_account;
        let clock = Clock::get()?;

        let time_elapsed = (clock.unix_timestamp)
            .checked_sub(stake_account.last_stake_timestamp)
            .unwrap_or(0);
        let mut reward = stake_account.pending_rewards;
        if time_elapsed > 0 && stake_account.staked_amount > 0 {
            let accrued = (stake_account.staked_amount as u128)
                .checked_mul(state.reward_rate_per_sec as u128)
                .ok_or(MagnumError::MathOverflow)?
                .checked_mul(time_elapsed as u128)
                .ok_or(MagnumError::MathOverflow)?
                .checked_div(REWARD_PRECISION)
                .ok_or(MagnumError::MathOverflow)? as u64;

            reward = reward
                .checked_add(accrued)
                .ok_or(MagnumError::MathOverflow)?;
        }

        require!(reward > 0, MagnumError::InvalidAmount);
        require!(
            ctx.accounts.treasury.lamports() >= reward,
            MagnumError::InsufficientFunds
        );

        stake_account.pending_rewards = 0;
        stake_account.last_stake_timestamp = clock.unix_timestamp;

        **ctx.accounts.treasury.try_borrow_mut_lamports()? = ctx
            .accounts
            .treasury
            .lamports()
            .checked_sub(reward)
            .ok_or(MagnumError::MathOverflow)?;

        **ctx.accounts.owner.to_account_info().try_borrow_mut_lamports()? = ctx
            .accounts
            .owner
            .to_account_info()
            .lamports()
            .checked_add(reward)
            .ok_or(MagnumError::MathOverflow)?;

        emit!(RewardsClaimedEvent {
            owner: ctx.accounts.owner.key(),
            reward_amount: reward,
            timestamp: clock.unix_timestamp,
        });

        Ok(())
    }

    /// Creates a new governance proposal for community voting.
    pub fn create_proposal(
        ctx: Context<CreateProposal>,
        title: String,
        description: String,
        duration_seconds: i64,
    ) -> Result<()> {
        let state = &mut ctx.accounts.state;
        require!(!state.is_paused, MagnumError::ProtocolPaused);
        require!(
            title.len() <= MAX_PROPOSAL_TITLE_LENGTH,
            MagnumError::ProposalTextTooLong
        );
        require!(
            description.len() <= MAX_PROPOSAL_DESC_LENGTH,
            MagnumError::ProposalTextTooLong
        );
        require!(
            (MIN_VOTING_DURATION..=MAX_VOTING_DURATION).contains(&duration_seconds),
            MagnumError::InvalidVotingDuration
        );

        let clock = Clock::get()?;
        let proposal = &mut ctx.accounts.proposal;
        let proposal_id = state.proposal_count;

        proposal.proposal_id = proposal_id;
        proposal.creator = ctx.accounts.creator.key();
        proposal.title = title.clone();
        proposal.description = description;
        proposal.votes_yes = 0;
        proposal.votes_no = 0;
        proposal.start_time = clock.unix_timestamp;
        proposal.deadline = clock
            .unix_timestamp
            .checked_add(duration_seconds)
            .ok_or(MagnumError::MathOverflow)?;
        proposal.executed = false;
        proposal.bump = ctx.bumps.proposal;

        state.proposal_count = state
            .proposal_count
            .checked_add(1)
            .ok_or(MagnumError::MathOverflow)?;

        emit!(ProposalCreatedEvent {
            proposal_id,
            creator: proposal.creator,
            title,
            start_time: proposal.start_time,
            deadline: proposal.deadline,
            timestamp: clock.unix_timestamp,
        });

        Ok(())
    }

    /// Casts a vote weighted by the caller's staked lamports.
    pub fn cast_vote(ctx: Context<CastVote>, support: bool) -> Result<()> {
        let proposal = &mut ctx.accounts.proposal;
        let stake_account = &ctx.accounts.stake_account;
        let clock = Clock::get()?;

        require!(
            clock.unix_timestamp <= proposal.deadline,
            MagnumError::VotingExpired
        );
        require!(
            stake_account.staked_amount > 0,
            MagnumError::NoStakePosition
        );

        let weight = stake_account.staked_amount;
        if support {
            proposal.votes_yes = proposal
                .votes_yes
                .checked_add(weight)
                .ok_or(MagnumError::MathOverflow)?;
        } else {
            proposal.votes_no = proposal
                .votes_no
                .checked_add(weight)
                .ok_or(MagnumError::MathOverflow)?;
        }

        let vote_record = &mut ctx.accounts.vote_record;
        vote_record.voter = ctx.accounts.voter.key();
        vote_record.proposal_id = proposal.proposal_id;
        vote_record.support = support;
        vote_record.weight = weight;
        vote_record.bump = ctx.bumps.vote_record;

        emit!(VoteCastEvent {
            proposal_id: proposal.proposal_id,
            voter: vote_record.voter,
            support,
            weight,
            timestamp: clock.unix_timestamp,
        });

        Ok(())
    }

    /// Finalizes and executes an approved proposal after the voting window closes.
    pub fn execute_proposal(ctx: Context<ExecuteProposal>) -> Result<()> {
        let proposal = &mut ctx.accounts.proposal;
        let clock = Clock::get()?;

        require!(!proposal.executed, MagnumError::ProposalAlreadyExecuted);
        require!(
            clock.unix_timestamp > proposal.deadline,
            MagnumError::VotingStillActive
        );

        let total_votes = proposal
            .votes_yes
            .checked_add(proposal.votes_no)
            .ok_or(MagnumError::MathOverflow)?;

        require!(total_votes >= MIN_PROPOSAL_QUORUM, MagnumError::QuorumNotMet);
        require!(proposal.votes_yes > proposal.votes_no, MagnumError::ProposalNotApproved);

        proposal.executed = true;

        emit!(ProposalExecutedEvent {
            proposal_id: proposal.proposal_id,
            votes_yes: proposal.votes_yes,
            votes_no: proposal.votes_no,
            timestamp: clock.unix_timestamp,
        });

        Ok(())
    }

    /// Updates protocol configuration parameters (authority only).
    pub fn update_protocol_config(
        ctx: Context<UpdateProtocolConfig>,
        fee_basis_points: u16,
        reward_rate_per_sec: u64,
    ) -> Result<()> {
        require!(
            fee_basis_points <= MAX_FEE_BASIS_POINTS,
            MagnumError::InvalidFeeBasisPoints
        );

        let state = &mut ctx.accounts.state;
        state.fee_basis_points = fee_basis_points;
        state.reward_rate_per_sec = reward_rate_per_sec;

        let clock = Clock::get()?;
        emit!(ProtocolConfigUpdatedEvent {
            fee_basis_points,
            reward_rate_per_sec,
            timestamp: clock.unix_timestamp,
        });

        Ok(())
    }

    /// Pauses protocol operations in an emergency (authority only).
    pub fn pause_protocol(ctx: Context<PauseProtocol>) -> Result<()> {
        let state = &mut ctx.accounts.state;
        state.is_paused = true;

        let clock = Clock::get()?;
        emit!(ProtocolPausedEvent {
            paused_by: ctx.accounts.authority.key(),
            timestamp: clock.unix_timestamp,
        });

        Ok(())
    }

    /// Resumes protocol operations (authority only).
    pub fn resume_protocol(ctx: Context<ResumeProtocol>) -> Result<()> {
        let state = &mut ctx.accounts.state;
        state.is_paused = false;

        let clock = Clock::get()?;
        emit!(ProtocolResumedEvent {
            resumed_by: ctx.accounts.authority.key(),
            timestamp: clock.unix_timestamp,
        });

        Ok(())
    }

    /// Withdraws accumulated fees to the protocol treasury (authority only).
    pub fn withdraw_accumulated_fees(
        ctx: Context<WithdrawAccumulatedFees>,
        amount: u64,
    ) -> Result<()> {
        let state = &mut ctx.accounts.state;
        require!(amount > 0, MagnumError::InvalidAmount);
        require!(
            state.accumulated_fees >= amount,
            MagnumError::FeeVaultInsufficientBalance
        );

        let fee_vault_info = ctx.accounts.fee_vault.to_account_info();
        require!(
            fee_vault_info.lamports() >= amount,
            MagnumError::FeeVaultInsufficientBalance
        );

        **fee_vault_info.try_borrow_mut_lamports()? = fee_vault_info
            .lamports()
            .checked_sub(amount)
            .ok_or(MagnumError::MathOverflow)?;

        **ctx.accounts.recipient.to_account_info().try_borrow_mut_lamports()? = ctx
            .accounts
            .recipient
            .to_account_info()
            .lamports()
            .checked_add(amount)
            .ok_or(MagnumError::MathOverflow)?;

        state.accumulated_fees = state
            .accumulated_fees
            .checked_sub(amount)
            .ok_or(MagnumError::MathOverflow)?;

        let clock = Clock::get()?;
        emit!(FeesWithdrawnEvent {
            recipient: ctx.accounts.recipient.key(),
            amount,
            timestamp: clock.unix_timestamp,
        });

        Ok(())
    }
}

// -----------------------------------------------------------------------------
// Instruction Contexts
// -----------------------------------------------------------------------------
#[derive(Accounts)]
pub struct InitializeProtocol<'info> {
    #[account(
        init,
        payer = authority,
        space = MagnumOpusState::LEN,
        seeds = [STATE_SEED],
        bump
    )]
    pub state: Account<'info, MagnumOpusState>,

    /// CHECK: PDA representing fee vault reserve
    #[account(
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
pub struct RegisterUser<'info> {
    #[account(
        init,
        payer = owner,
        space = UserAccount::LEN,
        seeds = [USER_SEED, owner.key().as_ref()],
        bump
    )]
    pub user_account: Account<'info, UserAccount>,

    #[account(mut)]
    pub owner: Signer<'info>,

    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct DepositFunds<'info> {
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

    #[account(mut)]
    pub owner: Signer<'info>,

    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct WithdrawFunds<'info> {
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

    #[account(mut)]
    pub owner: Signer<'info>,

    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
#[instruction(tx_id: [u8; 32])]
pub struct ExecuteTransaction<'info> {
    #[account(
        mut,
        seeds = [STATE_SEED],
        bump = state.bump
    )]
    pub state: Account<'info, MagnumOpusState>,

    #[account(
        mut,
        seeds = [USER_SEED, sender.key().as_ref()],
        bump = sender_account.bump,
        has_one = owner @ MagnumError::Unauthorized
    )]
    pub sender_account: Account<'info, UserAccount>,

    #[account(
        mut,
        seeds = [USER_SEED, recipient_account.owner.as_ref()],
        bump = recipient_account.bump
    )]
    pub recipient_account: Account<'info, UserAccount>,

    #[account(
        init,
        payer = sender,
        space = TransactionRecord::LEN,
        seeds = [TX_SEED, tx_id.as_ref()],
        bump
    )]
    pub tx_record: Account<'info, TransactionRecord>,

    /// CHECK: PDA for fee collection
    #[account(
        mut,
        seeds = [FEE_VAULT_SEED],
        bump = state.fee_vault_bump
    )]
    pub fee_vault: AccountInfo<'info>,

    #[account(mut)]
    pub sender: Signer<'info>,
    pub owner: Signer<'info>,

    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct StakeFunds<'info> {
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

    #[account(mut)]
    pub owner: Signer<'info>,

    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct UnstakeFunds<'info> {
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

    /// CHECK: Protocol treasury for reward distribution
    #[account(mut)]
    pub treasury: AccountInfo<'info>,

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

    /// CHECK: Protocol treasury for reward distribution
    #[account(mut)]
    pub treasury: AccountInfo<'info>,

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
        seeds = [PROPOSAL_SEED, state.proposal_count.to_le_bytes().as_ref()],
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
        seeds = [PROPOSAL_SEED, proposal.proposal_id.to_le_bytes().as_ref()],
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
        seeds = [VOTE_RECORD_SEED, proposal.key().as_ref(), voter.key().as_ref()],
        bump
    )]
    pub vote_record: Account<'info, VoteRecord>,

    #[account(mut)]
    pub voter: Signer<'info>,
    pub owner: Signer<'info>,

    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct ExecuteProposal<'info> {
    #[account(
        mut,
        seeds = [PROPOSAL_SEED, proposal.proposal_id.to_le_bytes().as_ref()],
        bump = proposal.bump
    )]
    pub proposal: Account<'info, ProposalAccount>,

    pub authority: Signer<'info>,
}

#[derive(Accounts)]
pub struct UpdateProtocolConfig<'info> {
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
pub struct PauseProtocol<'info> {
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
pub struct ResumeProtocol<'info> {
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
pub struct WithdrawAccumulatedFees<'info> {
    #[account(
        mut,
        seeds = [STATE_SEED],
        bump = state.bump,
        has_one = authority @ MagnumError::Unauthorized
    )]
    pub state: Account<'info, MagnumOpusState>,

    /// CHECK: Fee vault PDA
    #[account(
        mut,
        seeds = [FEE_VAULT_SEED],
        bump = state.fee_vault_bump
    )]
    pub fee_vault: AccountInfo<'info>,

    /// CHECK: Recipient of the fees
    #[account(mut)]
    pub recipient: AccountInfo<'info>,

    pub authority: Signer<'info>,

    pub system_program: Program<'info, System>,
}
