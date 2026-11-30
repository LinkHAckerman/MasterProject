#![allow(clippy::too_many_arguments)]
#!/usr/bin/env rust

/**
 * MAGNUM OPUS // Solana On-Chain Program for Magnum Opus
 * High-performance, memory-safe on-chain program logic for the Magnum Opus platform.
 * Handles state management, transaction processing, and event emission on Solana.
 */
use anchor_lang::prelude::*;
use anchor_lang::system_program::{transfer, Transfer};
use anchor_lang::solana_program::program::invoke;

// Unique identifier for this program
declare_id!("MagnumOpus1111111111111111111111111111111111");

// -----------------------------------------------------------------------------
// Error definitions
// -----------------------------------------------------------------------------
#[error_code]
pub enum MagnumError {
    /// Fee exceeds maximum allowed (1% of transaction amount)
    #[msg("Fee too high")]
    FeeTooHigh,
    /// Protocol is currently paused
    #[msg("Protocol is paused")]
    ProtocolPaused,
    /// Invalid transaction amount (must be positive)
    #[msg("Invalid amount")]
    InvalidAmount,
    /// Arithmetic overflow occurred
    #[msg("Math overflow")]
    MathOverflow,
    /// Operation was unauthorized (invalid account)
    #[msg("Unauthorized operation")]
    Unauthorized,
    /// Insufficient funds for transaction
    #[msg("Insufficient funds")]
    InsufficientFunds,
    /// Invalid memo length (must be <= 100 characters)
    #[msg("Invalid memo length")]
    InvalidMemoLength,
    /// Invalid reward rate (must be positive)
    #[msg("Invalid reward rate")]
    InvalidRewardRate,
    /// Invalid fee basis points (must be <= 10000)
    #[msg("Invalid fee basis points")]
    InvalidFeeBasisPoints,
    /// Invalid transaction signature
    #[msg("Invalid signature")]
    InvalidSignature,
    /// Transaction already processed
    #[msg("Transaction already processed")]
    TransactionAlreadyProcessed,
    /// Fee vault has insufficient balance
    #[msg("Fee vault insufficient balance")]
    FeeVaultInsufficientBalance,
}

// -----------------------------------------------------------------------------
// Constants
// -----------------------------------------------------------------------------
const MAX_MEMO_LENGTH: usize = 100;
const MAX_FEE_BASIS_POINTS: u16 = 10_000; // 100%
const FEE_VAULT_SEED: &[u8] = b"fee_vault";

// -----------------------------------------------------------------------------
// Account structures
// -----------------------------------------------------------------------------
#[account]
pub struct MagnumOpusState {
    /// Bump seed for PDA
    pub bump: u8,
    /// Authority account (program owner)
    pub authority: Pubkey,
    /// Treasury account (funds for program operations)
    pub treasury: Pubkey,
    /// Fee basis points (percentage of transaction amount, 1 bp = 0.01%)
    pub fee_basis_points: u16,
    /// Reward rate per second (for staking/yield)
    pub reward_rate_per_sec: u64,
    /// Transaction statistics
    pub transaction_count: u64,
    pub total_volume: u64,
    pub proposal_count: u64,
    /// Protocol state flags
    pub is_paused: bool,
    /// Accumulated fees collected (in lamports)
    pub accumulated_fees: u64,
}

#[account]
pub struct UserAccount {
    /// Owner of this account (wallet address)
    pub owner: Pubkey,
    /// Current balance (in lamports)
    pub balance: u64,
    /// Last updated timestamp (unix seconds)
    pub last_updated: i64,
    /// Bump seed for PDA
    pub bump: u8,
}

#[account]
pub struct TransactionRecord {
    /// Transaction ID (hash of the transaction)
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

// -----------------------------------------------------------------------------
// Events
// -----------------------------------------------------------------------------
#[event]
pub struct ProtocolInitializedEvent {
    pub authority: Pubkey,
    pub treasury: Pubkey,
    pub fee_basis_points: u16,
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
    pub sender: Pubkey,
    pub recipient: Pubkey,
    pub gross_amount: u64,
    pub fee_amount: u64,
    pub net_amount: u64,
    pub memo: String,
    pub timestamp: i64,
}

#[event]
pub struct FeesWithdrawnEvent {
    pub authority: Pubkey,
    pub amount: u64,
    pub timestamp: i64,
}

#[event]
pub struct DepositEvent {
    pub user: Pubkey,
    pub amount: u64,
    pub timestamp: i64,
}

#[event]
pub struct WithdrawalEvent {
    pub user: Pubkey,
    pub amount: u64,
    pub timestamp: i64,
}

#[event]
pub struct RewardRateUpdatedEvent {
    pub authority: Pubkey,
    pub old_reward_rate: u64,
    pub new_reward_rate: u64,
    pub timestamp: i64,
}

// -----------------------------------------------------------------------------
// Utility functions
// -----------------------------------------------------------------------------
pub fn calculate_fee(amount: u64, fee_basis_points: u16) -> Result<u64> {
    // fee = amount * fee_basis_points / 10_000
    let fee = amount
        .checked_mul(fee_basis_points as u64)
        .ok_or(MagnumError::MathOverflow)?
        .checked_div(10_000)
        .ok_or(MagnumError::MathOverflow)?;
    Ok(fee)
}

fn validate_memo(memo: &str) -> Result<()> {
    if memo.len() > MAX_MEMO_LENGTH {
        return Err(MagnumError::InvalidMemoLength.into());
    }
    Ok(())
}

// -----------------------------------------------------------------------------
// Program entry points
// -----------------------------------------------------------------------------
#[program]
pub mod magnum_opus {
    use super::*;

    pub fn initialize(
        ctx: Context<Initialize>,
        fee_basis_points: u16,
        reward_rate_per_sec: u64,
    ) -> Result<()> {
        // Validate fee basis points
        if fee_basis_points > MAX_FEE_BASIS_POINTS {
            return Err(MagnumError::InvalidFeeBasisPoints.into());
        }
        // Validate reward rate
        if reward_rate_per_sec == 0 {
            return Err(MagnumError::InvalidRewardRate.into());
        }
        let state = &mut ctx.accounts.state;
        state.bump = *ctx.bumps.get("state").ok_or(ProgramError::InvalidArgument)?;
        state.authority = ctx.accounts.authority.key();
        state.treasury = ctx.accounts.treasury.key();
        state.fee_basis_points = fee_basis_points;
        state.reward_rate_per_sec = reward_rate_per_sec;
        state.transaction_count = 0;
        state.total_volume = 0;
        state.proposal_count = 0;
        state.is_paused = false;
        state.accumulated_fees = 0;

        // Initialize fee vault PDA (no lamports transferred here, just PDA creation)
        let fee_vault = &mut ctx.accounts.fee_vault;
        // No data stored in fee_vault; it's just a PDA to hold lamports.

        emit!(ProtocolInitializedEvent {
            authority: state.authority,
            treasury: state.treasury,
            fee_basis_points,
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
            if fee > MAX_FEE_BASIS_POINTS {
                return Err(MagnumError::InvalidFeeBasisPoints.into());
            }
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

    pub fn process_transaction(
        ctx: Context<ProcessTransaction>,
        amount: u64,
        memo: String,
    ) -> Result<()> {
        // Basic validations
        if amount == 0 {
            return Err(MagnumError::InvalidAmount.into());
        }
        if ctx.accounts.state.is_paused {
            return Err(MagnumError::ProtocolPaused.into());
        }
        validate_memo(&memo)?;

        // Calculate fee
        let fee = calculate_fee(amount, ctx.accounts.state.fee_basis_points)?;
        let net_amount = amount.checked_sub(fee).ok_or(MagnumError::MathOverflow)?;

        // Ensure sender has enough balance
        if ctx.accounts.sender_account.balance < amount {
            return Err(MagnumError::InsufficientFunds.into());
        }

        // Update balances
        ctx.accounts.sender_account.balance = ctx.accounts.sender_account.balance.checked_sub(amount).ok_or(MagnumError::MathOverflow)?;
        ctx.accounts.recipient_account.balance = ctx.accounts.recipient_account.balance.checked_add(net_amount).ok_or(MagnumError::MathOverflow)?;
        ctx.accounts.state.accumulated_fees = ctx.accounts.state.accumulated_fees.checked_add(fee).ok_or(MagnumError::MathOverflow)?;

        // Update statistics
        ctx.accounts.state.transaction_count = ctx.accounts.state.transaction_count.checked_add(1).ok_or(MagnumError::MathOverflow)?;
        ctx.accounts.state.total_volume = ctx.accounts.state.total_volume.checked_add(amount).ok_or(MagnumError::MathOverflow)?;

        // Populate transaction record (PDA already allocated by the context)
        let tx_record = &mut ctx.accounts.transaction_record;
        tx_record.bump = *ctx.bumps.get("transaction_record").ok_or(ProgramError::InvalidArgument)?;
        tx_record.tx_id = *ctx.accounts.tx_id.as_ref();
        tx_record.sender = ctx.accounts.sender.key();
        tx_record.recipient = ctx.accounts.recipient.key();
        tx_record.gross_amount = amount;
        tx_record.fee_amount = fee;
        tx_record.net_amount = net_amount;
        tx_record.memo = memo.clone();
        tx_record.timestamp = Clock::get()?.unix_timestamp;

        // Emit event
        emit!(TransactionProcessedEvent {
            sender: ctx.accounts.sender.key(),
            recipient: ctx.accounts.recipient.key(),
            gross_amount: amount,
            fee_amount: fee,
            net_amount,
            memo,
            timestamp: Clock::get()?.unix_timestamp,
        });
        Ok(())
    }

    pub fn withdraw_fees(ctx: Context<WithdrawFees>) -> Result<()> {
        let state = &mut ctx.accounts.state;
        let fee_vault_lamports = ctx.accounts.fee_vault.to_account_info().lamports();
        let amount = state.accumulated_fees;
        if amount == 0 {
            return Ok(()); // Nothing to withdraw
        }
        // Transfer lamports from fee_vault PDA to treasury using CPI
        let seeds = &[FEE_VAULT_SEED, &[ctx.bumps["fee_vault"]]];
        let signer = &[&seeds[..]];
        let ix = Transfer {
            from: ctx.accounts.fee_vault.to_account_info().clone(),
            to: ctx.accounts.treasury.to_account_info().clone(),
        };
        invoke_signed(&ix.into(), &[
            ctx.accounts.fee_vault.to_account_info(),
            ctx.accounts.treasury.to_account_info(),
            ctx.accounts.system_program.to_account_info(),
        ], signer)?;
        // Reset accumulated fees
        state.accumulated_fees = 0;
        emit!(FeesWithdrawnEvent {
            authority: ctx.accounts.authority.key(),
            amount,
            timestamp: Clock::get()?.unix_timestamp,
        });
        Ok(())
    }

    pub fn deposit(ctx: Context<Deposit>, amount: u64) -> Result<()> {
        if amount == 0 {
            return Err(MagnumError::InvalidAmount.into());
        }
        // Transfer lamports from the depositor (signer) to the user PDA
        let seeds = &[b"user_account", ctx.accounts.user.owner.as_ref(), &[ctx.accounts.user.bump]];
        let signer = &[&seeds[..]];
        let ix = Transfer {
            from: ctx.accounts.depositor.to_account_info().clone(),
            to: ctx.accounts.user.to_account_info().clone(),
        };
        invoke_signed(&ix.into(), &[
            ctx.accounts.depositor.to_account_info(),
            ctx.accounts.user.to_account_info(),
            ctx.accounts.system_program.to_account_info(),
        ], signer)?;
        ctx.accounts.user.balance = ctx.accounts.user.balance.checked_add(amount).ok_or(MagnumError::MathOverflow)?;
        ctx.accounts.user.last_updated = Clock::get()?.unix_timestamp;
        emit!(DepositEvent {
            user: ctx.accounts.user.owner,
            amount,
            timestamp: Clock::get()?.unix_timestamp,
        });
        Ok(())
    }

    pub fn withdraw(ctx: Context<Withdrawal>, amount: u64) -> Result<()> {
        if amount == 0 {
            return Err(MagnumError::InvalidAmount.into());
        }
        if ctx.accounts.user.balance < amount {
            return Err(MagnumError::InsufficientFunds.into());
        }
        // Transfer lamports from user PDA to the withdrawer (signer)
        let seeds = &[b"user_account", ctx.accounts.user.owner.as_ref(), &[ctx.accounts.user.bump]];
        let signer = &[&seeds[..]];
        let ix = Transfer {
            from: ctx.accounts.user.to_account_info().clone(),
            to: ctx.accounts.withdrawer.to_account_info().clone(),
        };
        invoke_signed(&ix.into(), &[
            ctx.accounts.user.to_account_info(),
            ctx.accounts.withdrawer.to_account_info(),
            ctx.accounts.system_program.to_account_info(),
        ], signer)?;
        ctx.accounts.user.balance = ctx.accounts.user.balance.checked_sub(amount).ok_or(MagnumError::MathOverflow)?;
        ctx.accounts.user.last_updated = Clock::get()?.unix_timestamp;
        emit!(WithdrawalEvent {
            user: ctx.accounts.user.owner,
            amount,
            timestamp: Clock::get()?.unix_timestamp,
        });
        Ok(())
    }

    pub fn update_reward_rate(ctx: Context<UpdateRewardRate>, new_rate: u64) -> Result<()> {
        if new_rate == 0 {
            return Err(MagnumError::InvalidRewardRate.into());
        }
        let state = &mut ctx.accounts.state;
        let old = state.reward_rate_per_sec;
        state.reward_rate_per_sec = new_rate;
        emit!(RewardRateUpdatedEvent {
            authority: ctx.accounts.authority.key(),
            old_reward_rate: old,
            new_reward_rate: new_rate,
            timestamp: Clock::get()?.unix_timestamp,
        });
        Ok(())
    }
}

// -----------------------------------------------------------------------------
// Instruction handlers - Account validation structs
// -----------------------------------------------------------------------------
#[derive(Accounts)]
pub struct Initialize<'info> {
    #[account(
        init,
        payer = authority,
        space = 8 + std::mem::size_of::<MagnumOpusState>(),
        seeds = [b"magnum_opus_state"],
        bump
    )]
    pub state: Account<'info, MagnumOpusState>,
    #[account(
        init,
        payer = authority,
        space = 0,
        seeds = [FEE_VAULT_SEED],
        bump
    )]
    /// CHECK: Fee vault PDA - holds accumulated fees
    pub fee_vault: UncheckedAccount<'info>,
    #[account(mut)]
    pub authority: Signer<'info>,
    /// Treasury account (can be any system account)
    pub treasury: UncheckedAccount<'info>,
    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct UpdateConfig<'info> {
    #[account(
        mut,
        seeds = [b"magnum_opus_state"],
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
        seeds = [b"magnum_opus_state"],
        bump = state.bump
    )]
    pub state: Account<'info, MagnumOpusState>,
    #[account(
        mut,
        seeds = [b"user_account", sender.key().as_ref()],
        bump = sender_account.bump,
        has_one = owner @ MagnumError::Unauthorized
    )]
    pub sender_account: Account<'info, UserAccount>,
    #[account(
        mut,
        seeds = [b"user_account", recipient.key().as_ref()],
        bump = recipient_account.bump
    )]
    pub recipient_account: Account<'info, UserAccount>,
    #[account(
        init,
        payer = sender,
        space = 8 + std::mem::size_of::<TransactionRecord>() + MAX_MEMO_LENGTH,
        seeds = [b"transaction_record", &tx_id[..]],
        bump
    )]
    pub transaction_record: Account<'info, TransactionRecord>,
    #[account(mut)]
    pub sender: Signer<'info>,
    /// CHECK: Recipient system account for lamport transfer
    #[account(mut)]
    pub recipient: UncheckedAccount<'info>,
    #[account(
        mut,
        seeds = [FEE_VAULT_SEED],
        bump
    )]
    /// CHECK: Fee vault PDA
    pub fee_vault: UncheckedAccount<'info>,
    pub system_program: Program<'info, System>,
    /// The transaction ID (hash) is passed in as a separate account data
    #[account(seeds = [b"tx_id", sender.key().as_ref()], bump)]
    /// This is a dummy account used only for deriving the PDA; its data is ignored.
    pub tx_id: AccountInfo<'info>,
}

#[derive(Accounts)]
pub struct WithdrawFees<'info> {
    #[account(
        mut,
        seeds = [b"magnum_opus_state"],
        bump = state.bump,
        has_one = authority
    )]
    pub state: Account<'info, MagnumOpusState>,
    #[account(mut)]
    pub authority: Signer<'info>,
    #[account(
        mut,
        seeds = [FEE_VAULT_SEED],
        bump
    )]
    /// CHECK: Fee vault PDA
    pub fee_vault: UncheckedAccount<'info>,
    /// CHECK: Treasury account to receive withdrawn fees
    #[account(mut, address = state.treasury @ MagnumError::Unauthorized)]
    pub treasury: UncheckedAccount<'info>,
    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct Deposit<'info> {
    #[account(mut)]
    pub state: Account<'info, MagnumOpusState>,
    #[account(
        init_if_needed,
        payer = depositor,
        space = 8 + std::mem::size_of::<UserAccount>(),
        seeds = [b"user_account", user.key().as_ref()],
        bump
    )]
    pub user: Account<'info, UserAccount>,
    #[account(mut)]
    pub depositor: Signer<'info>,
    pub system_program: Program<'info, System>,
}

#[derive(Accounts)]
pub struct Withdrawal<'info> {
    #[account(mut)]
    pub state: Account<'info, MagnumOpusState>,
    #[account(
        mut,
        seeds = [b"user_account", user.owner.as_ref()],
        bump = user.bump,
        has_one = owner @ MagnumError::Unauthorized
    )]
    pub user: Account<'info, UserAccount>,
    #[account(mut)]
    pub withdrawer: Signer<'info>,
    pub system_program: Program<'info, System>,
    /// The owner of the user account (must match signer)
    pub owner: Signer<'info>,
}

#[derive(Accounts)]
pub struct UpdateRewardRate<'info> {
    #[account(
        mut,
        seeds = [b"magnum_opus_state"],
        bump = state.bump,
        has_one = authority
    )]
    pub state: Account<'info, MagnumOpusState>,
    #[account(mut)]
    pub authority: Signer<'info>,
}
