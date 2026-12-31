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
pub struct TransactionProcessedEvent {
    pub tx_id: [u8; 32],
    pub sender: Pubkey,
    pub recipient: Pubkey,
    pub gross_amount: u64,
    pub fee_amount: u64,
    pub net_amount: u64,
}

#[event]
pub struct StakeInitiatedEvent {
    pub owner: Pubkey,
    pub staked_amount: u64,
    pub last_stake_timestamp: i64,
}

#[event]
pub struct ProposalCreatedEvent {
    pub proposal_id: u64,
    pub creator: Pubkey,
    pub title: String,
    pub description: String,
}

#[event]
pub struct VoteCastEvent {
    pub voter: Pubkey,
    pub proposal_id: u64,
    pub support: bool,
    pub weight: u64,
}

// -----------------------------------------------------------------------------
// Instruction handlers
// -----------------------------------------------------------------------------
#[program]
pub mod magnum_opus {
    use super::*;

    pub fn initialize(ctx: Context<Initialize>, fee_basis_points: u16, reward_rate_per_sec: u64) -> Result<()> {
        let state = &mut ctx.accounts.state;
        state.bump = *ctx.bumps.get("state").unwrap();
        state.fee_vault_bump = *ctx.bumps.get("fee_vault").unwrap();
        state.authority = ctx.accounts.authority.key;
        state.treasury = ctx.accounts.treasury.key;
        state.fee_basis_points = fee_basis_points;
        state.reward_rate_per_sec = reward_rate_per_sec;
        state.transaction_count = 0;
        state.total_volume = 0;
        state.proposal_count = 0;
        state.total_staked = 0;
        state.is_paused = false;
        state.accumulated_fees = 0;

        emit!(ProtocolInitializedEvent {
            authority: ctx.accounts.authority.key,
            treasury: ctx.accounts.treasury.key,
            fee_basis_points,
            reward_rate_per_sec,
        });

        Ok(())
    }

    pub fn process_transaction(ctx: Context<Transaction>, gross_amount: u64, memo: String) -> Result<()> {
        let state = &mut ctx.accounts.state;
        let tx_record = &mut ctx.accounts.tx_record;
        let sender = &mut ctx.accounts.sender;
        let recipient = &mut ctx.accounts.recipient;

        // Calculate fee amount
        let fee_amount = (gross_amount as u128 * state.fee_basis_points as u128) / 10_000;
        let net_amount = gross_amount - fee_amount as u64;

        // Update state
        state.transaction_count += 1;
        state.total_volume += gross_amount;
        state.accumulated_fees += fee_amount as u64;

        // Update sender and recipient accounts
        sender.balance -= gross_amount;
        recipient.balance += net_amount;

        // Create transaction record
        tx_record.tx_id = ctx.accounts.tx_record.key.to_bytes();
        tx_record.sender = sender.key;
        tx_record.recipient = recipient.key;
        tx_record.gross_amount = gross_amount;
        tx_record.fee_amount = fee_amount as u64;
        tx_record.net_amount = net_amount;
        tx_record.memo = memo;
        tx_record.timestamp = Clock::get().unwrap().unix_timestamp;

        emit!(TransactionProcessedEvent {
            tx_id: tx_record.tx_id,
            sender: tx_record.sender,
            recipient: tx_record.recipient,
            gross_amount: tx_record.gross_amount,
            fee_amount: tx_record.fee_amount,
            net_amount: tx_record.net_amount,
        });

        Ok(())
    }

    pub fn initiate_stake(ctx: Context<Stake>, staked_amount: u64) -> Result<()> {
        let state = &mut ctx.accounts.state;
        let stake_account = &mut ctx.accounts.stake_account;
        let owner = &mut ctx.accounts.owner;

        // Update state
        state.total_staked += staked_amount;

        // Update stake account
        stake_account.owner = owner.key;
        stake_account.staked_amount = staked_amount;
        stake_account.last_stake_timestamp = Clock::get().unwrap().unix_timestamp;
        stake_account.pending_rewards = 0;

        emit!(StakeInitiatedEvent {
            owner: owner.key,
            staked_amount,
            last_stake_timestamp: stake_account.last_stake_timestamp,
        });

        Ok(())
    }

    pub fn create_proposal(ctx: Context<Proposal>, title: String, description: String) -> Result<()> {
        let state = &mut ctx.accounts.state;
        let proposal_account = &mut ctx.accounts.proposal_account;
        let creator = &mut ctx.accounts.creator;

        // Update state
        state.proposal_count += 1;

        // Create proposal account
        proposal_account.proposal_id = state.proposal_count;
        proposal_account.creator = creator.key;
        proposal_account.title = title;
        proposal_account.description = description;
        proposal_account.votes_yes = 0;
        proposal_account.votes_no = 0;
        proposal_account.start_time = Clock::get().unwrap().unix_timestamp;
        proposal_account.deadline = proposal_account.start_time + 60 * 60 * 24; // 1 day
        proposal_account.executed = false;

        emit!(ProposalCreatedEvent {
            proposal_id: proposal_account.proposal_id,
            creator: creator.key,
            title: proposal_account.title,
            description: proposal_account.description,
        });

        Ok(())
    }

    pub fn cast_vote(ctx: Context<Vote>, support: bool) -> Result<()> {
        let state = &mut ctx.accounts.state;
        let proposal_account = &mut ctx.accounts.proposal_account;
        let voter = &mut ctx.accounts.voter;
        let vote_record = &mut ctx.accounts.vote_record;

        // Update proposal account
        if support {
            proposal_account.votes_yes += 1;
        } else {
            proposal_account.votes_no += 1;
        }

        // Create vote record
        vote_record.voter = voter.key;
        vote_record.proposal_id = proposal_account.proposal_id;
        vote_record.support = support;
        vote_record.weight = 1; // TODO: calculate voting weight based on staked lamports
        vote_record.bump = *ctx.bumps.get("vote_record").unwrap();

        emit!(VoteCastEvent {
            voter: voter.key,
            proposal_id: proposal_account.proposal_id,
            support,
            weight: vote_record.weight,
        });

        Ok(())
    }
}
