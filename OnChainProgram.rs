#![allow(clippy::too_many_arguments)]

/**
 * MAGNUM OPUS // Solana On-Chain Program for Magnum Opus
 * High-performance, memory-safe on-chain program logic for the Magnum Opus platform.
 * Handles state management, multi-token/lamport ledger operations, transaction processing,
 * fee accruals, staking yield mechanics, governance proposals, and event emission on Solana.
 */
use anchor_lang::prelude::*;
use anchor_lang::system_program::{transfer, Transfer};
use anchor_spl::token::{self, Token, TokenAccount, Transfer as SplTransfer};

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
pub struct StakeEvent {
    pub owner: Pubkey,
    pub amount: u64,
    pub timestamp: i64,
}

#[event]
pub struct UnstakeEvent {
    pub owner: Pubkey,
    pub amount: u64,
    pub rewards: u64,
    pub timestamp: i64,
}

#[event]
pub struct RewardsClaimedEvent {
    pub owner: Pubkey,
    pub amount: u64,
    pub timestamp: i64,
}

#[event]
pub struct ProposalCreatedEvent {
    pub proposal_id: u64,
    pub creator: Pubkey,
    pub title: String,
    pub description: String,
    pub start_time: i64,
    pub deadline: i64,
}

#[event]
pub struct VoteCastEvent {
    pub proposal_id: u64,
    pub voter: Pubkey,
    pub support: bool,
    pub weight: u64,
}

#[event]
pub struct ProposalExecutedEvent {
    pub proposal_id: u64,
    pub executor: Pubkey,
    pub timestamp: i64,
}

// -----------------------------------------------------------------------------
// Instructions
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
    #[account(
        init,
        payer = authority,
        seeds = [FEE_VAULT_SEED],
        bump,
        token::mint = ?spl_token::native_mint::id(),
        token::authority = state
    )]
    pub fee_vault: Account<'info, TokenAccount>,
    #[account(mut)]
    pub authority: Signer<'info>,
    pub treasury: SystemAccount<'info>,
    pub system_program: Program<'info, System>,
    pub token_program: Program<'info, Token>,
    pub rent: Sysvar<'info, Rent>,
}

#[derive(Accounts)]
pub struct UpdateConfig<'info> {
    #[account(
        mut,
        seeds = [STATE_SEED],
        bump = state.bump,
        has_one = authority
    )]
    pub state: Account<'info, MagnumOpusState>,
    #[account(mut)]
    pub authority: Signer<'info>,
}

#[derive(Accounts)]
pub struct ProcessTransaction<'info> {
    #[account(
        mut,
        seeds = [STATE_SEED],
        bump = state.bump
    )]
    pub state: Account<'info, MagnumOpusState>,
    #[account(
        mut,
        seeds = [FEE_VAULT_SEED],
        bump = state.fee_vault_bump
    )]
    pub fee_vault: Account<'info, TokenAccount>,
    #[account(
        mut,
        seeds = [USER_SEED, sender.key().as_ref()],
        bump,
        constraint = sender_account.owner == sender.key()
    )]
    pub sender_account: Account<'info, UserAccount>,
    #[account(
        mut,
        seeds = [USER_SEED, recipient.key().as_ref()],
        bump,
        constraint = recipient_account.owner == recipient.key()
    )]
    pub recipient_account: Account<'info, UserAccount>,
    #[account(
        mut,
        seeds = [TX_SEED, &tx_id],
        bump,
        constraint = transaction_record.tx_id == tx_id
    )]
    pub transaction_record: Account<'info, TransactionRecord>,
    #[account(mut)]
    pub sender: Signer<'info>,
    pub recipient: SystemAccount<'info>,
    pub system_program: Program<'info, System>,
    pub token_program: Program<'info, Token>,
}

#[derive(Accounts)]
pub struct Stake<'info> {
    #[account(
        mut,
        seeds = [STATE_SEED],
        bump = state.bump
    )]
    pub state: Account<'info, MagnumOpusState>,
    #[account(
        mut,
        seeds = [USER_SEED, owner.key().as_ref()],
        bump,
        constraint = user_account.owner == owner.key()
    )]
    pub user_account: Account<'info, UserAccount>,
    #[account(
        init,
        payer = owner,
        space = StakeAccount::LEN,
        seeds = [STAKE_SEED, owner.key().as_ref()],
        bump
    )]
    pub stake_account: Account<'info, StakeAccount>,
    #[account(mut)]
    pub owner: Signer<'info>,
    pub system_program: Program<'info, System>,
    pub rent: Sysvar<'info, Rent>,
}

#[derive(Accounts)]
pub struct Unstake<'info> {
    #[account(
        mut,
        seeds = [STATE_SEED],
        bump = state.bump
    )]
    pub state: Account<'info, MagnumOpusState>,
    #[account(
        mut,
        seeds = [USER_SEED, owner.key().as_ref()],
        bump,
        constraint = user_account.owner == owner.key()
    )]
    pub user_account: Account<'info, UserAccount>,
    #[account(
        mut,
        seeds = [STAKE_SEED, owner.key().as_ref()],
        bump,
        constraint = stake_account.owner == owner.key(),
        close = owner
    )]
    pub stake_account: Account<'info, StakeAccount>,
    #[account(mut)]
    pub owner: Signer<'info>,
    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct ClaimRewards<'info> {
    #[account(
        mut,
        seeds = [STATE_SEED],
        bump = state.bump
    )]
    pub state: Account<'info, MagnumOpusState>,
    #[account(
        mut,
        seeds = [USER_SEED, owner.key().as_ref()],
        bump,
        constraint = user_account.owner == owner.key()
    )]
    pub user_account: Account<'info, UserAccount>,
    #[account(
        mut,
        seeds = [STAKE_SEED, owner.key().as_ref()],
        bump,
        constraint = stake_account.owner == owner.key()
    )]
    pub stake_account: Account<'info, StakeAccount>,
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
        seeds = [PROPOSAL_SEED, &state.proposal_count.to_le_bytes()],
        bump
    )]
    pub proposal_account: Account<'info, ProposalAccount>,
    #[account(mut)]
    pub creator: Signer<'info>,
    pub system_program: Program<'info, System>,
    pub rent: Sysvar<'info, Rent>,
}

#[derive(Accounts)]
pub struct CastVote<'info> {
    #[account(
        mut,
        seeds = [STATE_SEED],
        bump = state.bump
    )]
    pub state: Account<'info, MagnumOpusState>,
    #[account(
        mut,
        seeds = [PROPOSAL_SEED, &proposal_id.to_le_bytes()],
        bump,
        constraint = proposal_account.proposal_id == proposal_id
    )]
    pub proposal_account: Account<'info, ProposalAccount>,
    #[account(
        init,
        payer = voter,
        space = VoteRecord::LEN,
        seeds = [VOTE_RECORD_SEED, voter.key().as_ref(), &proposal_id.to_le_bytes()],
        bump
    )]
    pub vote_record: Account<'info, VoteRecord>,
    #[account(
        seeds = [STAKE_SEED, voter.key().as_ref()],
        bump,
        constraint = stake_account.owner == voter.key()
    )]
    pub stake_account: Account<'info, StakeAccount>,
    #[account(mut)]
    pub voter: Signer<'info>,
    pub system_program: Program<'info, System>,
    pub rent: Sysvar<'info, Rent>,
}

#[derive(Accounts)]
pub struct ExecuteProposal<'info> {
    #[account(
        mut,
        seeds = [STATE_SEED],
        bump = state.bump,
        has_one = authority
    )]
    pub state: Account<'info, MagnumOpusState>,
    #[account(
        mut,
        seeds = [PROPOSAL_SEED, &proposal_id.to_le_bytes()],
        bump,
        constraint = proposal_account.proposal_id == proposal_id
    )]
    pub proposal_account: Account<'info, ProposalAccount>,
    #[account(mut)]
    pub authority: Signer<'info>,
}

// -----------------------------------------------------------------------------
// Instruction handlers
// -----------------------------------------------------------------------------
#[program]
pub mod magnum_opus {
    use super::*;

    pub fn initialize(ctx: Context<Initialize>, fee_basis_points: u16, reward_rate_per_sec: u64) -> Result<()> {
        require!(fee_basis_points <= MAX_FEE_BASIS_POINTS, MagnumError::FeeTooHigh);
        require!(reward_rate_per_sec > 0, MagnumError::InvalidRewardRate);

        let state = &mut ctx.accounts.state;
        let fee_vault = &mut ctx.accounts.fee_vault;
        let authority = &ctx.accounts.authority;
        let treasury = &ctx.accounts.treasury;

        state.bump = *ctx.bumps.get("state").unwrap();
        state.fee_vault_bump = *ctx.bumps.get("fee_vault").unwrap();
        state.authority = authority.key();
        state.treasury = treasury.key();
        state.fee_basis_points = fee_basis_points;
        state.reward_rate_per_sec = reward_rate_per_sec;
        state.transaction_count = 0;
        state.total_volume = 0;
        state.proposal_count = 0;
        state.total_staked = 0;
        state.is_paused = false;
        state.accumulated_fees = 0;

        emit!(ProtocolInitializedEvent {
            authority: authority.key(),
            treasury: treasury.key(),
            fee_basis_points,
            reward_rate_per_sec,
            timestamp: Clock::get()?.unix_timestamp,
        });

        Ok(())
    }

    pub fn update_config(ctx: Context<UpdateConfig>, fee_basis_points: Option<u16>, treasury: Option<Pubkey>, is_paused: Option<bool>) -> Result<()> {
        let state = &mut ctx.accounts.state;
        let authority = &ctx.accounts.authority;

        if let Some(fee_basis_points) = fee_basis_points {
            require!(fee_basis_points <= MAX_FEE_BASIS_POINTS, MagnumError::FeeTooHigh);
            state.fee_basis_points = fee_basis_points;
        }

        if let Some(treasury) = treasury {
            state.treasury = treasury;
        }

        if let Some(is_paused) = is_paused {
            state.is_paused = is_paused;
        }

        emit!(ConfigUpdatedEvent {
            authority: authority.key(),
            fee_basis_points: state.fee_basis_points,
            treasury: state.treasury,
            is_paused: state.is_paused,
            timestamp: Clock::get()?.unix_timestamp,
        });

        Ok(())
    }

    pub fn process_transaction(
        ctx: Context<ProcessTransaction>,
        tx_id: [u8; 32],
        gross_amount: u64,
        memo: String,
    ) -> Result<()> {
        require!(!memo.is_empty() && memo.len() <= MAX_MEMO_LENGTH, MagnumError::InvalidMemoLength);
        require!(gross_amount > 0, MagnumError::InvalidAmount);

        let state = &mut ctx.accounts.state;
        let sender_account = &mut ctx.accounts.sender_account;
        let recipient_account = &mut ctx.accounts.recipient_account;
        let transaction_record = &mut ctx.accounts.transaction_record;
        let sender = &ctx.accounts.sender;
        let recipient = &ctx.accounts.recipient;

        require!(!state.is_paused, MagnumError::ProtocolPaused);
        require!(sender_account.balance >= gross_amount, MagnumError::InsufficientFunds);

        let fee_amount = gross_amount.checked_mul(state.fee_basis_points as u64).unwrap()
            .checked_div(MAX_FEE_BASIS_POINTS as u64).unwrap();
        let net_amount = gross_amount.checked_sub(fee_amount).unwrap();

        sender_account.balance = sender_account.balance.checked_sub(gross_amount).unwrap();
        recipient_account.balance = recipient_account.balance.checked_add(net_amount).unwrap();
        state.accumulated_fees = state.accumulated_fees.checked_add(fee_amount).unwrap();
        state.transaction_count = state.transaction_count.checked_add(1).unwrap();
        state.total_volume = state.total_volume.checked_add(gross_amount).unwrap();

        transaction_record.tx_id = tx_id;
        transaction_record.sender = sender.key();
        transaction_record.recipient = recipient.key();
        transaction_record.gross_amount = gross_amount;
        transaction_record.fee_amount = fee_amount;
        transaction_record.net_amount = net_amount;
        transaction_record.memo = memo;
        transaction_record.timestamp = Clock::get()?.unix_timestamp;
        transaction_record.bump = *ctx.bumps.get("transaction_record").unwrap();

        emit!(TransactionProcessedEvent {
            tx_id,
            sender: sender.key(),
            recipient: recipient.key(),
            gross_amount,
            fee_amount,
            net_amount,
            memo,
            timestamp: transaction_record.timestamp,
        });

        Ok(())
    }

    pub fn stake(ctx: Context<Stake>, amount: u64) -> Result<()> {
        require!(amount > 0, MagnumError::InvalidAmount);

        let state = &mut ctx.accounts.state;
        let user_account = &mut ctx.accounts.user_account;
        let stake_account = &mut ctx.accounts.stake_account;
        let owner = &ctx.accounts.owner;

        require!(!state.is_paused, MagnumError::ProtocolPaused);
        require!(user_account.balance >= amount, MagnumError::InsufficientFunds);

        user_account.balance = user_account.balance.checked_sub(amount).unwrap();
        stake_account.owner = owner.key();
        stake_account.staked_amount = amount;
        stake_account.last_stake_timestamp = Clock::get()?.unix_timestamp;
        stake_account.pending_rewards = 0;
        stake_account.bump = *ctx.bumps.get("stake_account").unwrap();
        state.total_staked = state.total_staked.checked_add(amount).unwrap();

        emit!(StakeEvent {
            owner: owner.key(),
            amount,
            timestamp: stake_account.last_stake_timestamp,
        });

        Ok(())
    }

    pub fn unstake(ctx: Context<Unstake>) -> Result<()> {
        let state = &mut ctx.accounts.state;
        let user_account = &mut ctx.accounts.user_account;
        let stake_account = &mut ctx.accounts.stake_account;
        let owner = &ctx.accounts.owner;

        require!(!state.is_paused, MagnumError::ProtocolPaused);

        let current_time = Clock::get()?.unix_timestamp;
        let time_elapsed = current_time.checked_sub(stake_account.last_stake_timestamp).unwrap();
        let rewards = stake_account.staked_amount.checked_mul(time_elapsed as u64).unwrap()
            .checked_mul(state.reward_rate_per_sec).unwrap()
            .checked_div(REWARD_PRECISION as u64).unwrap();

        let total_amount = stake_account.staked_amount.checked_add(rewards).unwrap();

        user_account.balance = user_account.balance.checked_add(total_amount).unwrap();
        state.total_staked = state.total_staked.checked_sub(stake_account.staked_amount).unwrap();

        emit!(UnstakeEvent {
            owner: owner.key(),
            amount: stake_account.staked_amount,
            rewards,
            timestamp: current_time,
        });

        Ok(())
    }

    pub fn claim_rewards(ctx: Context<ClaimRewards>) -> Result<()> {
        let state = &mut ctx.accounts.state;
        let user_account = &mut ctx.accounts.user_account;
        let stake_account = &mut ctx.accounts.stake_account;
        let owner = &ctx.accounts.owner;

        require!(!state.is_paused, MagnumError::ProtocolPaused);

        let current_time = Clock::get()?.unix_timestamp;
        let time_elapsed = current_time.checked_sub(stake_account.last_stake_timestamp).unwrap();
        let rewards = stake_account.staked_amount.checked_mul(time_elapsed as u64).unwrap()
            .checked_mul(state.reward_rate_per_sec).unwrap()
            .checked_div(REWARD_PRECISION as u64).unwrap();

        user_account.balance = user_account.balance.checked_add(rewards).unwrap();
        stake_account.last_stake_timestamp = current_time;
        stake_account.pending_rewards = 0;

        emit!(RewardsClaimedEvent {
            owner: owner.key(),
            amount: rewards,
            timestamp: current_time,
        });

        Ok(())
    }

    pub fn create_proposal(
        ctx: Context<CreateProposal>,
        title: String,
        description: String,
        duration: i64,
    ) -> Result<()> {
        require!(!title.is_empty() && title.len() <= MAX_PROPOSAL_TITLE_LENGTH, MagnumError::ProposalTextTooLong);
        require!(!description.is_empty() && description.len() <= MAX_PROPOSAL_DESC_LENGTH, MagnumError::ProposalTextTooLong);
        require!(duration >= MIN_VOTING_DURATION && duration <= MAX_VOTING_DURATION, MagnumError::InvalidVotingDuration);

        let state = &mut ctx.accounts.state;
        let proposal_account = &mut ctx.accounts.proposal_account;
        let creator = &ctx.accounts.creator;

        require!(!state.is_paused, MagnumError::ProtocolPaused);

        let current_time = Clock::get()?.unix_timestamp;
        let deadline = current_time.checked_add(duration).unwrap();

        proposal_account.proposal_id = state.proposal_count;
        proposal_account.creator = creator.key();
        proposal_account.title = title;
        proposal_account.description = description;
        proposal_account.votes_yes = 0;
        proposal_account.votes_no = 0;
        proposal_account.start_time = current_time;
        proposal_account.deadline = deadline;
        proposal_account.executed = false;
        proposal_account.bump = *ctx.bumps.get("proposal_account").unwrap();

        state.proposal_count = state.proposal_count.checked_add(1).unwrap();

        emit!(ProposalCreatedEvent {
            proposal_id: proposal_account.proposal_id,
            creator: creator.key(),
            title,
            description,
            start_time: current_time,
            deadline,
        });

        Ok(())
    }

    pub fn cast_vote(ctx: Context<CastVote>, proposal_id: u64, support: bool) -> Result<()> {
        let state = &mut ctx.accounts.state;
        let proposal_account = &mut ctx.accounts.proposal_account;
        let vote_record = &mut ctx.accounts.vote_record;
        let stake_account = &ctx.accounts.stake_account;
        let voter = &ctx.accounts.voter;

        require!(!state.is_paused, MagnumError::ProtocolPaused);
        require!(proposal_account.proposal_id == proposal_id, MagnumError::Unauthorized);
        require!(Clock::get()?.unix_timestamp <= proposal_account.deadline, MagnumError::VotingExpired);

        vote_record.voter = voter.key();
        vote_record.proposal_id = proposal_id;
        vote_record.support = support;
        vote_record.weight = stake_account.staked_amount;
        vote_record.bump = *ctx.bumps.get("vote_record").unwrap();

        if support {
            proposal_account.votes_yes = proposal_account.votes_yes.checked_add(stake_account.staked_amount).unwrap();
        } else {
            proposal_account.votes_no = proposal_account.votes_no.checked_add(stake_account.staked_amount).unwrap();
        }

        emit!(VoteCastEvent {
            proposal_id,
            voter: voter.key(),
            support,
            weight: stake_account.staked_amount,
        });

        Ok(())
    }

    pub fn execute_proposal(ctx: Context<ExecuteProposal>, proposal_id: u64) -> Result<()> {
        let state = &mut ctx.accounts.state;
        let proposal_account = &mut ctx.accounts.proposal_account;
        let authority = &ctx.accounts.authority;

        require!(!state.is_paused, MagnumError::ProtocolPaused);
        require!(proposal_account.proposal_id == proposal_id, MagnumError::Unauthorized);
        require!(Clock::get()?.unix_timestamp > proposal_account.deadline, MagnumError::VotingStillActive);
        require!(!proposal_account.executed, MagnumError::ProposalAlreadyExecuted);
        require!(proposal_account.votes_yes > proposal_account.votes_no, MagnumError::ProposalNotApproved);
        require!(proposal_account.votes_yes >= MIN_PROPOSAL_QUORUM, MagnumError::QuorumNotMet);

        proposal_account.executed = true;

        emit!(ProposalExecutedEvent {
            proposal_id,
            executor: authority.key(),
            timestamp: Clock::get()?.unix_timestamp,
        });

        Ok(())
    }
}