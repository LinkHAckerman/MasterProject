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
}

#[event]
pub struct ProtocolStateUpdatedEvent {
    pub authority: Pubkey,
    pub fee_basis_points: u16,
    pub reward_rate_per_sec: u64,
    pub is_paused: bool,
}

#[event]
pub struct DepositEvent {
    pub user: Pubkey,
    pub amount: u64,
    pub new_balance: u64,
}

#[event]
pub struct WithdrawEvent {
    pub user: Pubkey,
    pub amount: u64,
    pub remaining_balance: u64,
}

#[event]
pub struct TransactionProcessedEvent {
    pub tx_id: [u8; 32],
    pub sender: Pubkey,
    pub recipient: Pubkey,
    pub gross_amount: u64,
    pub fee_amount: u64,
    pub net_amount: u64,
    pub timestamp: i64,
}

#[event]
pub struct StakedEvent {
    pub user: Pubkey,
    pub amount: u64,
    pub total_staked: u64,
}

#[event]
pub struct UnstakedEvent {
    pub user: Pubkey,
    pub amount: u64,
    pub remaining_staked: u64,
}

#[event]
pub struct RewardsClaimedEvent {
    pub user: Pubkey,
    pub reward_amount: u64,
}

#[event]
pub struct ProposalCreatedEvent {
    pub proposal_id: u64,
    pub creator: Pubkey,
    pub title: String,
    pub deadline: i64,
}

#[event]
pub struct VotedEvent {
    pub proposal_id: u64,
    pub voter: Pubkey,
    pub support: bool,
    pub weight: u64,
}

#[event]
pub struct ProposalExecutedEvent {
    pub proposal_id: u64,
    pub votes_yes: u64,
    pub votes_no: u64,
}

#[event]
pub struct FeesWithdrawnEvent {
    pub authority: Pubkey,
    pub destination: Pubkey,
    pub amount: u64,
}

// -----------------------------------------------------------------------------
// Program Module
// -----------------------------------------------------------------------------
#[program]
pub mod on_chain_program {
    use super::*;

    /// Initialize the Magnum Opus protocol state and fee vault.
    pub fn initialize_protocol(
        ctx: Context<InitializeProtocol>,
        fee_basis_points: u16,
        reward_rate_per_sec: u64,
    ) -> Result<()> {
        require!(
            fee_basis_points <= MAX_FEE_BASIS_POINTS,
            MagnumError::FeeTooHigh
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

        emit!(ProtocolInitializedEvent {
            authority: state.authority,
            treasury: state.treasury,
            fee_basis_points,
            reward_rate_per_sec,
        });

        Ok(())
    }

    /// Update protocol parameters (authority only).
    pub fn update_protocol_state(
        ctx: Context<UpdateProtocolState>,
        new_fee_basis_points: Option<u16>,
        new_reward_rate_per_sec: Option<u64>,
        is_paused: Option<bool>,
    ) -> Result<()> {
        let state = &mut ctx.accounts.state;

        if let Some(bps) = new_fee_basis_points {
            require!(bps <= MAX_FEE_BASIS_POINTS, MagnumError::FeeTooHigh);
            state.fee_basis_points = bps;
        }

        if let Some(rate) = new_reward_rate_per_sec {
            state.reward_rate_per_sec = rate;
        }

        if let Some(paused) = is_paused {
            state.is_paused = paused;
        }

        emit!(ProtocolStateUpdatedEvent {
            authority: state.authority,
            fee_basis_points: state.fee_basis_points,
            reward_rate_per_sec: state.reward_rate_per_sec,
            is_paused: state.is_paused,
        });

        Ok(())
    }

    /// Deposit SOL into user ledger balance.
    pub fn deposit(ctx: Context<Deposit>, amount: u64) -> Result<()> {
        let state = &ctx.accounts.state;
        require!(!state.is_paused, MagnumError::ProtocolPaused);
        require!(amount > 0, MagnumError::InvalidAmount);

        let cpi_context = CpiContext::new(
            ctx.accounts.system_program.to_account_info(),
            Transfer {
                from: ctx.accounts.user.to_account_info(),
                to: ctx.accounts.user_account.to_account_info(),
            },
        );
        transfer(cpi_context, amount)?;

        let clock = Clock::get()?;
        let user_acc = &mut ctx.accounts.user_account;
        user_acc.balance = user_acc
            .balance
            .checked_add(amount)
            .ok_or(MagnumError::MathOverflow)?;
        user_acc.total_deposited = user_acc
            .total_deposited
            .checked_add(amount)
            .ok_or(MagnumError::MathOverflow)?;
        user_acc.last_updated = clock.unix_timestamp;

        emit!(DepositEvent {
            user: ctx.accounts.user.key(),
            amount,
            new_balance: user_acc.balance,
        });

        Ok(())
    }

    /// Withdraw SOL from user ledger balance.
    pub fn withdraw(ctx: Context<Withdraw>, amount: u64) -> Result<()> {
        let state = &ctx.accounts.state;
        require!(!state.is_paused, MagnumError::ProtocolPaused);
        require!(amount > 0, MagnumError::InvalidAmount);

        let user_acc = &mut ctx.accounts.user_account;
        require!(user_acc.balance >= amount, MagnumError::InsufficientFunds);

        user_acc.balance = user_acc
            .balance
            .checked_sub(amount)
            .ok_or(MagnumError::MathOverflow)?;
        user_acc.total_withdrawn = user_acc
            .total_withdrawn
            .checked_add(amount)
            .ok_or(MagnumError::MathOverflow)?;

        let clock = Clock::get()?;
        user_acc.last_updated = clock.unix_timestamp;

        **ctx.accounts.user_account.to_account_info().try_borrow_mut_lamports()? = ctx
            .accounts
            .user_account
            .to_account_info()
            .lamports()
            .checked_sub(amount)
            .ok_or(MagnumError::MathOverflow)?;

        **ctx.accounts.user.to_account_info().try_borrow_mut_lamports()? = ctx
            .accounts
            .user
            .to_account_info()
            .lamports()
            .checked_add(amount)
            .ok_or(MagnumError::MathOverflow)?;

        emit!(WithdrawEvent {
            user: ctx.accounts.user.key(),
            amount,
            remaining_balance: user_acc.balance,
        });

        Ok(())
    }

    /// Process high-performance transaction record on-chain with automatic protocol fee collection.
    pub fn process_transaction(
        ctx: Context<ProcessTransaction>,
        tx_id: [u8; 32],
        gross_amount: u64,
        memo: String,
    ) -> Result<()> {
        let state = &mut ctx.accounts.state;
        require!(!state.is_paused, MagnumError::ProtocolPaused);
        require!(gross_amount > 0, MagnumError::InvalidAmount);
        require!(
            memo.len() <= MAX_MEMO_LENGTH,
            MagnumError::InvalidMemoLength
        );

        let fee_amount = (gross_amount as u128)
            .checked_mul(state.fee_basis_points as u128)
            .ok_or(MagnumError::MathOverflow)?
            .checked_div(MAX_FEE_BASIS_POINTS as u128)
            .ok_or(MagnumError::MathOverflow)? as u64;

        let net_amount = gross_amount
            .checked_sub(fee_amount)
            .ok_or(MagnumError::MathOverflow)?;

        if fee_amount > 0 {
            let cpi_fee = CpiContext::new(
                ctx.accounts.system_program.to_account_info(),
                Transfer {
                    from: ctx.accounts.sender.to_account_info(),
                    to: ctx.accounts.fee_vault.to_account_info(),
                },
            );
            transfer(cpi_fee, fee_amount)?;
        }

        let cpi_net = CpiContext::new(
            ctx.accounts.system_program.to_account_info(),
            Transfer {
                from: ctx.accounts.sender.to_account_info(),
                to: ctx.accounts.recipient.to_account_info(),
            },
        );
        transfer(cpi_net, net_amount)?;

        let clock = Clock::get()?;

        let tx_record = &mut ctx.accounts.tx_record;
        tx_record.tx_id = tx_id;
        tx_record.sender = ctx.accounts.sender.key();
        tx_record.recipient = ctx.accounts.recipient.key();
        tx_record.gross_amount = gross_amount;
        tx_record.fee_amount = fee_amount;
        tx_record.net_amount = net_amount;
        tx_record.memo = memo;
        tx_record.timestamp = clock.unix_timestamp;
        tx_record.bump = ctx.bumps.tx_record;

        state.transaction_count = state
            .transaction_count
            .checked_add(1)
            .ok_or(MagnumError::MathOverflow)?;
        state.total_volume = state
            .total_volume
            .checked_add(gross_amount)
            .ok_or(MagnumError::MathOverflow)?;
        state.accumulated_fees = state
            .accumulated_fees
            .checked_add(fee_amount)
            .ok_or(MagnumError::MathOverflow)?;

        emit!(TransactionProcessedEvent {
            tx_id,
            sender: ctx.accounts.sender.key(),
            recipient: ctx.accounts.recipient.key(),
            gross_amount,
            fee_amount,
            net_amount,
            timestamp: clock.unix_timestamp,
        });

        Ok(())
    }

    /// Stake SOL for governance weight and yield generation.
    pub fn stake(ctx: Context<Stake>, amount: u64) -> Result<()> {
        let state = &mut ctx.accounts.state;
        require!(!state.is_paused, MagnumError::ProtocolPaused);
        require!(amount > 0, MagnumError::InvalidAmount);

        let clock = Clock::get()?;
        let stake_acc = &mut ctx.accounts.stake_account;

        if stake_acc.staked_amount > 0 {
            let time_elapsed = (clock.unix_timestamp)
                .checked_sub(stake_acc.last_stake_timestamp)
                .unwrap_or(0) as u64;

            if time_elapsed > 0 && state.reward_rate_per_sec > 0 {
                let reward = (stake_acc.staked_amount as u128)
                    .checked_mul(time_elapsed as u128)
                    .ok_or(MagnumError::MathOverflow)?
                    .checked_mul(state.reward_rate_per_sec as u128)
                    .ok_or(MagnumError::MathOverflow)?
                    .checked_div(REWARD_PRECISION)
                    .ok_or(MagnumError::MathOverflow)? as u64;

                stake_acc.pending_rewards = stake_acc
                    .pending_rewards
                    .checked_add(reward)
                    .ok_or(MagnumError::MathOverflow)?;
            }
        } else {
            stake_acc.owner = ctx.accounts.user.key();
            stake_acc.pending_rewards = 0;
            stake_acc.bump = ctx.bumps.stake_account;
        }

        let cpi_ctx = CpiContext::new(
            ctx.accounts.system_program.to_account_info(),
            Transfer {
                from: ctx.accounts.user.to_account_info(),
                to: ctx.accounts.fee_vault.to_account_info(),
            },
        );
        transfer(cpi_ctx, amount)?;

        stake_acc.staked_amount = stake_acc
            .staked_amount
            .checked_add(amount)
            .ok_or(MagnumError::MathOverflow)?;
        stake_acc.last_stake_timestamp = clock.unix_timestamp;

        state.total_staked = state
            .total_staked
            .checked_add(amount)
            .ok_or(MagnumError::MathOverflow)?;

        emit!(StakedEvent {
            user: ctx.accounts.user.key(),
            amount,
            total_staked: stake_acc.staked_amount,
        });

        Ok(())
    }

    /// Unstake SOL and update pending yield rewards.
    pub fn unstake(ctx: Context<Unstake>, amount: u64) -> Result<()> {
        let state = &mut ctx.accounts.state;
        require!(!state.is_paused, MagnumError::ProtocolPaused);
        require!(amount > 0, MagnumError::InvalidAmount);

        let stake_acc = &mut ctx.accounts.stake_account;
        require!(
            stake_acc.staked_amount >= amount,
            MagnumError::InsufficientFunds
        );

        let clock = Clock::get()?;
        let time_elapsed = (clock.unix_timestamp)
            .checked_sub(stake_acc.last_stake_timestamp)
            .unwrap_or(0) as u64;

        if time_elapsed > 0 && state.reward_rate_per_sec > 0 {
            let reward = (stake_acc.staked_amount as u128)
                .checked_mul(time_elapsed as u128)
                .ok_or(MagnumError::MathOverflow)?
                .checked_mul(state.reward_rate_per_sec as u128)
                .ok_or(MagnumError::MathOverflow)?
                .checked_div(REWARD_PRECISION)
                .ok_or(MagnumError::MathOverflow)? as u64;

            stake_acc.pending_rewards = stake_acc
                .pending_rewards
                .checked_add(reward)
                .ok_or(MagnumError::MathOverflow)?;
        }

        stake_acc.staked_amount = stake_acc
            .staked_amount
            .checked_sub(amount)
            .ok_or(MagnumError::MathOverflow)?;
        stake_acc.last_stake_timestamp = clock.unix_timestamp;

        state.total_staked = state
            .total_staked
            .checked_sub(amount)
            .ok_or(MagnumError::MathOverflow)?;

        **ctx.accounts.fee_vault.to_account_info().try_borrow_mut_lamports()? = ctx
            .accounts
            .fee_vault
            .to_account_info()
            .lamports()
            .checked_sub(amount)
            .ok_or(MagnumError::MathOverflow)?;

        **ctx.accounts.user.to_account_info().try_borrow_mut_lamports()? = ctx
            .accounts
            .user
            .to_account_info()
            .lamports()
            .checked_add(amount)
            .ok_or(MagnumError::MathOverflow)?;

        emit!(UnstakedEvent {
            user: ctx.accounts.user.key(),
            amount,
            remaining_staked: stake_acc.staked_amount,
        });

        Ok(())
    }

    /// Claim accrued staking rewards from protocol treasury.
    pub fn claim_rewards(ctx: Context<ClaimRewards>) -> Result<()> {
        let state = &ctx.accounts.state;
        require!(!state.is_paused, MagnumError::ProtocolPaused);

        let clock = Clock::get()?;
        let stake_acc = &mut ctx.accounts.stake_account;

        let time_elapsed = (clock.unix_timestamp)
            .checked_sub(stake_acc.last_stake_timestamp)
            .unwrap_or(0) as u64;

        let mut reward = stake_acc.pending_rewards;
        if time_elapsed > 0 && stake_acc.staked_amount > 0 && state.reward_rate_per_sec > 0 {
            let new_reward = (stake_acc.staked_amount as u128)
                .checked_mul(time_elapsed as u128)
                .ok_or(MagnumError::MathOverflow)?
                .checked_mul(state.reward_rate_per_sec as u128)
                .ok_or(MagnumError::MathOverflow)?
                .checked_div(REWARD_PRECISION)
                .ok_or(MagnumError::MathOverflow)? as u64;

            reward = reward
                .checked_add(new_reward)
                .ok_or(MagnumError::MathOverflow)?;
        }

        require!(reward > 0, MagnumError::InvalidAmount);
        stake_acc.pending_rewards = 0;
        stake_acc.last_stake_timestamp = clock.unix_timestamp;

        **ctx.accounts.fee_vault.to_account_info().try_borrow_mut_lamports()? = ctx
            .accounts
            .fee_vault
            .to_account_info()
            .lamports()
            .checked_sub(reward)
            .ok_or(MagnumError::MathOverflow)?;

        **ctx.accounts.user.to_account_info().try_borrow_mut_lamports()? = ctx
            .accounts
            .user
            .to_account_info()
            .lamports()
            .checked_add(reward)
            .ok_or(MagnumError::MathOverflow)?;

        emit!(RewardsClaimedEvent {
            user: ctx.accounts.user.key(),
            reward_amount: reward,
        });

        Ok(())
    }

    /// Create a new governance proposal.
    pub fn create_proposal(
        ctx: Context<CreateProposal>,
        title: String,
        description: String,
        voting_duration: i64,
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
            voting_duration >= MIN_VOTING_DURATION && voting_duration <= MAX_VOTING_DURATION,
            MagnumError::InvalidVotingDuration
        );

        let clock = Clock::get()?;
        let proposal_id = state
            .proposal_count
            .checked_add(1)
            .ok_or(MagnumError::MathOverflow)?;
        state.proposal_count = proposal_id;

        let deadline = clock
            .unix_timestamp
            .checked_add(voting_duration)
            .ok_or(MagnumError::MathOverflow)?;

        let proposal = &mut ctx.accounts.proposal;
        proposal.proposal_id = proposal_id;
        proposal.creator = ctx.accounts.creator.key();
        proposal.title = title.clone();
        proposal.description = description;
        proposal.votes_yes = 0;
        proposal.votes_no = 0;
        proposal.start_time = clock.unix_timestamp;
        proposal.deadline = deadline;
        proposal.executed = false;
        proposal.bump = ctx.bumps.proposal;

        emit!(ProposalCreatedEvent {
            proposal_id,
            creator: ctx.accounts.creator.key(),
            title,
            deadline,
        });

        Ok(())
    }

    /// Cast a governance vote backed by user's staked position weight.
    pub fn cast_vote(ctx: Context<CastVote>, support: bool) -> Result<()> {
        let state = &ctx.accounts.state;
        require!(!state.is_paused, MagnumError::ProtocolPaused);

        let proposal = &mut ctx.accounts.proposal;
        let clock = Clock::get()?;

        require!(
            clock.unix_timestamp <= proposal.deadline,
            MagnumError::VotingExpired
        );

        let stake_acc = &ctx.accounts.stake_account;
        require!(stake_acc.staked_amount > 0, MagnumError::NoStakePosition);

        let vote_weight = stake_acc.staked_amount;

        if support {
            proposal.votes_yes = proposal
                .votes_yes
                .checked_add(vote_weight)
                .ok_or(MagnumError::MathOverflow)?;
        } else {
            proposal.votes_no = proposal
                .votes_no
                .checked_add(vote_weight)
                .ok_or(MagnumError::MathOverflow)?;
        }

        let vote_record = &mut ctx.accounts.vote_record;
        vote_record.voter = ctx.accounts.voter.key();
        vote_record.proposal_id = proposal.proposal_id;
        vote_record.support = support;
        vote_record.weight = vote_weight;
        vote_record.bump = ctx.bumps.vote_record;

        emit!(VotedEvent {
            proposal_id: proposal.proposal_id,
            voter: ctx.accounts.voter.key(),
            support,
            weight: vote_weight,
        });

        Ok(())
    }

    /// Execute an approved governance proposal post-deadline.
    pub fn execute_proposal(ctx: Context<ExecuteProposal>) -> Result<()> {
        let proposal = &mut ctx.accounts.proposal;
        let clock = Clock::get()?;

        require!(
            clock.unix_timestamp > proposal.deadline,
            MagnumError::VotingStillActive
        );
        require!(!proposal.executed, MagnumError::ProposalAlreadyExecuted);

        let total_votes = proposal
            .votes_yes
            .checked_add(proposal.votes_no)
            .ok_or(MagnumError::MathOverflow)?;

        require!(
            total_votes >= MIN_PROPOSAL_QUORUM,
            MagnumError::QuorumNotMet
        );
        require!(
            proposal.votes_yes > proposal.votes_no,
            MagnumError::ProposalNotApproved
        );

        proposal.executed = true;

        emit!(ProposalExecutedEvent {
            proposal_id: proposal.proposal_id,
            votes_yes: proposal.votes_yes,
            votes_no: proposal.votes_no,
        });

        Ok(())
    }

    /// Withdraw collected protocol fees to treasury (authority only).
    pub fn withdraw_accumulated_fees(
        ctx: Context<WithdrawAccumulatedFees>,
        amount: u64,
    ) -> Result<()> {
        let state = &mut ctx.accounts.state;
        require!(amount > 0, MagnumError::InvalidAmount);
        require!(
            state.accumulated_fees >= amount,
            MagnumError::InsufficientFunds
        );

        state.accumulated_fees = state
            .accumulated_fees
            .checked_sub(amount)
            .ok_or(MagnumError::MathOverflow)?;

        **ctx.accounts.fee_vault.to_account_info().try_borrow_mut_lamports()? = ctx
            .accounts
            .fee_vault
            .to_account_info()
            .lamports()
            .checked_sub(amount)
            .ok_or(MagnumError::MathOverflow)?;

        **ctx.accounts.treasury.to_account_info().try_borrow_mut_lamports()? = ctx
            .accounts
            .treasury
            .to_account_info()
            .lamports()
            .checked_add(amount)
            .ok_or(MagnumError::MathOverflow)?;

        emit!(FeesWithdrawnEvent {
            authority: ctx.accounts.authority.key(),
            destination: ctx.accounts.treasury.key(),
            amount,
        });

        Ok(())
    }
}

// -----------------------------------------------------------------------------
// Validation Context Structs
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

    /// CHECK: Fee vault PDA account used for protocol fee storage and staking balances
    #[account(
        mut,
        seeds = [FEE_VAULT_SEED],
        bump
    )]
    pub fee_vault: AccountInfo<'info>,

    #[account(mut)]
    pub authority: Signer<'info>,

    /// CHECK: Protocol treasury address
    pub treasury: AccountInfo<'info>,

    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct UpdateProtocolState<'info> {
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
    #[account(
        seeds = [STATE_SEED],
        bump = state.bump
    )]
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
    #[account(
        seeds = [STATE_SEED],
        bump = state.bump
    )]
    pub state: Account<'info, MagnumOpusState>,

    #[account(
        mut,
        seeds = [USER_SEED, user.key().as_ref()],
        bump = user_account.bump,
        has_one = owner @ MagnumError::Unauthorized
    )]
    pub user_account: Account<'info, UserAccount>,

    pub owner: Signer<'info>,

    #[account(mut)]
    pub user: Signer<'info>,

    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
#[instruction(tx_id: [u8; 32])]
pub struct ProcessTransaction<'info> {
    #[account(
        mut,
        seeds = [STATE_SEED],
        bump = state.bump
    )]
    pub state: Account<'info, MagnumOpusState>,

    /// CHECK: Protocol fee vault PDA
    #[account(
        mut,
        seeds = [FEE_VAULT_SEED],
        bump = state.fee_vault_bump
    )]
    pub fee_vault: AccountInfo<'info>,

    #[account(
        init,
        payer = sender,
        space = TransactionRecord::LEN,
        seeds = [TX_SEED, tx_id.as_ref()],
        bump
    )]
    pub tx_record: Account<'info, TransactionRecord>,

    #[account(mut)]
    pub sender: Signer<'info>,

    /// CHECK: Transaction recipient account
    #[account(mut)]
    pub recipient: AccountInfo<'info>,

    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct Stake<'info> {
    #[account(
        mut,
        seeds = [STATE_SEED],
        bump = state.bump
    )]
    pub state: Account<'info, MagnumOpusState>,

    /// CHECK: Fee vault PDA where staked funds are stored
    #[account(
        mut,
        seeds = [FEE_VAULT_SEED],
        bump = state.fee_vault_bump
    )]
    pub fee_vault: AccountInfo<'info>,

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
    #[account(
        mut,
        seeds = [STATE_SEED],
        bump = state.bump
    )]
    pub state: Account<'info, MagnumOpusState>,

    /// CHECK: Fee vault PDA from which funds are released
    #[account(
        mut,
        seeds = [FEE_VAULT_SEED],
        bump = state.fee_vault_bump
    )]
    pub fee_vault: AccountInfo<'info>,

    #[account(
        mut,
        seeds = [STAKE_SEED, user.key().as_ref()],
        bump = stake_account.bump,
        has_one = owner @ MagnumError::Unauthorized
    )]
    pub stake_account: Account<'info, StakeAccount>,

    pub owner: Signer<'info>,

    #[account(mut)]
    pub user: Signer<'info>,

    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct ClaimRewards<'info> {
    #[account(
        seeds = [STATE_SEED],
        bump = state.bump
    )]
    pub state: Account<'info, MagnumOpusState>,

    /// CHECK: Fee vault PDA holding yield reserve funds
    #[account(
        mut,
        seeds = [FEE_VAULT_SEED],
        bump = state.fee_vault_bump
    )]
    pub fee_vault: AccountInfo<'info>,

    #[account(
        mut,
        seeds = [STAKE_SEED, user.key().as_ref()],
        bump = stake_account.bump,
        has_one = owner @ MagnumError::Unauthorized
    )]
    pub stake_account: Account<'info, StakeAccount>,

    pub owner: Signer<'info>,

    #[account(mut)]
    pub user: Signer<'info>,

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
        seeds = [PROPOSAL_SEED, (state.proposal_count + 1).to_le_bytes().as_ref()],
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
        seeds = [STATE_SEED],
        bump = state.bump
    )]
    pub state: Account<'info, MagnumOpusState>,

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

    pub owner: Signer<'info>,

    #[account(
        init,
        payer = voter,
        space = VoteRecord::LEN,
        seeds = [VOTE_RECORD_SEED, proposal.proposal_id.to_le_bytes().as_ref(), voter.key().as_ref()],
        bump
    )]
    pub vote_record: Account<'info, VoteRecord>,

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
        seeds = [PROPOSAL_SEED, proposal.proposal_id.to_le_bytes().as_ref()],
        bump = proposal.bump
    )]
    pub proposal: Account<'info, ProposalAccount>,

    pub signer: Signer<'info>,
}

#[derive(Accounts)]
pub struct WithdrawAccumulatedFees<'info> {
    #[account(
        mut,
        seeds = [STATE_SEED],
        bump = state.bump,
        has_one = authority @ MagnumError::Unauthorized,
        has_one = treasury @ MagnumError::Unauthorized
    )]
    pub state: Account<'info, MagnumOpusState>,

    /// CHECK: Fee vault PDA from which fees are drawn
    #[account(
        mut,
        seeds = [FEE_VAULT_SEED],
        bump = state.fee_vault_bump
    )]
    pub fee_vault: AccountInfo<'info>,

    pub authority: Signer<'info>,

    /// CHECK: Protocol treasury destination account
    #[account(mut)]
    pub treasury: AccountInfo<'info>,

    pub system_program: Program<'info, System>,
}
