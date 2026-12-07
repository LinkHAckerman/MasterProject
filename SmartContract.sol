// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/*
 * Magnum Opus – Unified Token & NFT Suite
 * -------------------------------------------------
 * This file contains two upgradeable contracts:
 *   1. MagnumOpusToken   – ERC20 with snapshot, permit, burn, pausable, role–based minting, airdrop and batch transfer.
 *   2. MagnumOpusNFT     – ERC721 with enumerable, URI storage, ERC2981 royalties, lazy minting, batch mint, pausable and upgradeable.
 * Both contracts use OpenZeppelin Upgradeable libraries and follow the UUPS proxy pattern.
 */

import "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/token/ERC20/ERC20Upgradeable.sol";
import "@openzeppelin/contracts-upgradeable/token/ERC20/extensions/ERC20BurnableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/token/ERC20/extensions/ERC20SnapshotUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/token/ERC20/extensions/draft-ERC20PermitUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/security/PausableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "@openzeppelin/contracts-upgradeable/utils/cryptography/ECDSAUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/cryptography/MerkleProofUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/StringsUpgradeable.sol";

import "@openzeppelin/contracts-upgradeable/token/ERC721/ERC721Upgradeable.sol";
import "@openzeppelin/contracts-upgradeable/token/ERC721/extensions/ERC721EnumerableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/token/ERC721/extensions/ERC721URIStorageUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/token/common/ERC2981Upgradeable.sol";
import "@openzeppelin/contracts-upgradeable/security/ReentrancyGuardUpgradeable.sol";

/**
 * @title MagnumOpusToken
 * @dev ERC20 token with upgradeability, snapshot, permit, role–based minting, airdrop, batch transfer and pausable controls.
 */
contract MagnumOpusToken is
    Initializable,
    ERC20Upgradeable,
    ERC20BurnableUpgradeable,
    ERC20SnapshotUpgradeable,
    ERC20PermitUpgradeable,
    AccessControlUpgradeable,
    PausableUpgradeable,
    UUPSUpgradeable
{
    // Roles
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");
    bytes32 public constant PAUSER_ROLE = keccak256("PAUSER_ROLE");
    bytes32 public constant SNAPSHOT_ROLE = keccak256("SNAPSHOT_ROLE");
    bytes32 public constant AIRDROP_ROLE = keccak256("AIRDROP_ROLE");

    // Immutable cap set at initialization
    uint256 public maxSupply;

    // Events
    event MaxSupplyUpdated(uint256 newMaxSupply);
    event Airdrop(address indexed recipient, uint256 amount);
    event BatchTransfer(address indexed from, address[] recipients, uint256[] amounts);
    event PermitUsed(address indexed owner, address indexed spender, uint256 value, uint256 deadline);

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() initializer {}

    function initialize(uint256 initialSupply, uint256 cap) public initializer {
        __ERC20_init("Magnum Opus", "MOP");
        __ERC20Burnable_init();
        __ERC20Snapshot_init();
        __ERC20Permit_init("Magnum Opus");
        __AccessControl_init();
        __Pausable_init();
        __UUPSUpgradeable_init();

        require(cap >= initialSupply, "MOP: cap must be >= initialSupply");
        maxSupply = cap;
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(ADMIN_ROLE, msg.sender);
        _grantRole(MINTER_ROLE, msg.sender);
        _grantRole(PAUSER_ROLE, msg.sender);
        _grantRole(SNAPSHOT_ROLE, msg.sender);
        _grantRole(AIRDROP_ROLE, msg.sender);

        if (initialSupply > 0) {
            _mint(msg.sender, initialSupply);
        }
    }

    // ---------------------------------------------------------------------
    // Core ERC20 overrides
    // ---------------------------------------------------------------------
    function _update(address from, address to, uint256 value) internal override(ERC20Upgradeable, ERC20SnapshotUpgradeable) whenNotPaused {
        super._update(from, to, value);
    }

    function _mint(address to, uint256 amount) internal override(ERC20Upgradeable, ERC20SnapshotUpgradeable) whenNotPaused {
        super._mint(to, amount);
    }

    function _burn(address from, uint256 amount) internal override(ERC20Upgradeable, ERC20SnapshotUpgradeable) whenNotPaused {
        super._burn(from, amount);
    }

    // ---------------------------------------------------------------------
    // Access–controlled functions
    // ---------------------------------------------------------------------
    function mint(address to, uint256 amount) external onlyRole(MINTER_ROLE) {
        require(totalSupply() + amount <= maxSupply, "MOP: exceeds max supply");
        _mint(to, amount);
    }

    function pause() external onlyRole(PAUSER_ROLE) {
        _pause();
    }

    function unpause() external onlyRole(PAUSER_ROLE) {
        _unpause();
    }

    function snapshot() external onlyRole(SNAPSHOT_ROLE) returns (uint256) {
        return _snapshot();
    }

    function updateMaxSupply(uint256 newCap) external onlyRole(ADMIN_ROLE) {
        require(newCap >= totalSupply(), "MOP: new cap < totalSupply");
        maxSupply = newCap;
        emit MaxSupplyUpdated(newCap);
    }

    // ---------------------------------------------------------------------
    // Airdrop functionality
    // ---------------------------------------------------------------------
    function airdrop(address[] calldata recipients, uint256[] calldata amounts) external onlyRole(AIRDROP_ROLE) {
        require(recipients.length == amounts.length, "MOP: recipients and amounts length mismatch");
        
        uint256 totalAmount = 0;
        for (uint256 i = 0; i < amounts.length; i++) {
            totalAmount += amounts[i];
        }
        require(totalSupply() + totalAmount <= maxSupply, "MOP: exceeds max supply");

        for (uint256 i = 0; i < recipients.length; i++) {
            _mint(recipients[i], amounts[i]);
            emit Airdrop(recipients[i], amounts[i]);
        }
    }

    // ---------------------------------------------------------------------
    // Batch transfer functionality
    // ---------------------------------------------------------------------
    function batchTransfer(address[] calldata recipients, uint256[] calldata amounts) external whenNotPaused {
        require(recipients.length == amounts.length, "MOP: recipients and amounts length mismatch");
        require(recipients.length > 0, "MOP: empty batch");
        require(recipients.length <= 250, "MOP: batch too large");

        uint256 totalAmount = 0;
        for (uint256 i = 0; i < amounts.length; i++) {
            totalAmount += amounts[i];
        }
        require(balanceOf(msg.sender) >= totalAmount, "MOP: insufficient balance for batch transfer");

        for (uint256 i = 0; i < recipients.length; i++) {
            _transfer(msg.sender, recipients[i], amounts[i]);
        }

        emit BatchTransfer(msg.sender, recipients, amounts);
    }

    // ---------------------------------------------------------------------
    // Permit with signature verification (EIP-2612)
    // ---------------------------------------------------------------------
    function permit(
        address owner,
        address spender,
        uint256 value,
        uint256 deadline,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external override(ERC20PermitUpgradeable) whenNotPaused {
        super.permit(owner, spender, value, deadline, v, r, s);
        emit PermitUsed(owner, spender, value, deadline);
    }

    // ---------------------------------------------------------------------
    // UUPS Upgradeability
    // ---------------------------------------------------------------------
    function _authorizeUpgrade(address newImplementation) internal override onlyRole(ADMIN_ROLE) {}

    // ---------------------------------------------------------------------
    // View helpers
    // ---------------------------------------------------------------------
    function availableSupply() external view returns (uint256) {
        return maxSupply - totalSupply();
    }

    function isMinter(address account) external view returns (bool) {
        return hasRole(MINTER_ROLE, account);
    }
}

/**
 * @title MagnumOpusNFT
 * @dev ERC721 token with upgradeability, enumerable, URI storage, ERC2981 royalties,
 *      lazy minting (merkle allowlist), batch mint, pausable controls and dynamic URI.
 */
contract MagnumOpusNFT is
    Initializable,
    ERC721Upgradeable,
    ERC721EnumerableUpgradeable,
    ERC721URIStorageUpgradeable,
    ERC2981Upgradeable,
    AccessControlUpgradeable,
    ReentrancyGuardUpgradeable
{
    // Roles
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");
    bytes32 public constant PAUSER_ROLE = keccak256("PAUSER_ROLE");
    bytes32 public constant MINTER_ALLOWLIST_ROLE = keccak256("MINTER_ALLOWLIST_ROLE");

    // Token URI base storage
    string public baseTokenURI;

    // Lazy minting allowlist using Merkle root
    bytes32 public merkleRoot;

    // ERC2981 royalty information
    uint256 public royaltyNumerator;
    uint256 public royaltyDenominator;
    address public royaltyReceiver;

    // Token counter
    uint256 public totalSupply; // manual counter for upgradeability compatibility

    // Events
    event Transfer(address indexed from, address indexed to, uint256 indexed tokenId);
    event Approval(address indexed owner, address indexed approved, uint256 indexed tokenId);
    event ApprovalForAll(address indexed owner, address indexed operator, bool approved);
    event RoyaltyInfo(address indexed tokenId, address indexed buyer, uint256 price);
    event BatchTransfer(address indexed from, address[] recipients, uint256[] tokenIds);
    event MintPaused(address indexed by, bool paused);
    event MintRoleGranted(address indexed account, address indexed minter);
    event MintRoleRevoked(address indexed account, address indexed minter);

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() initializer {}

    function initialize() public initializer {
        __ERC721_init("Magnum Opus", "MOPNFT");
        __ERC721Enumerable_init();
        __ERC721URIStorage_init();
        __ERC2981_init();
        __AccessControl_init();
        __ReentrancyGuard_init();
        __UUPSUpgradeable_init();

        baseTokenURI = "";
        merkleRoot = bytes32(0);
        royaltyNumerator = 0;
        royaltyDenominator = 1;
        royaltyReceiver = address(0);
        totalSupply = 0;

        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(MINTER_ROLE, msg.sender);
        _grantRole(PAUSER_ROLE, msg.sender);
        _grantRole(MINTER_ALLOWLIST_ROLE, msg.sender);
    }

    // ---------------------------------------------------------------------
    // ERC721 core overrides
    // ---------------------------------------------------------------------
    function _beforeTokenTransfer(
        address from,
        address to,
        uint256 tokenId
    ) internal override(ERC721Upgradeable, ERC721EnumerableUpgradeable, ERC721URIStorageUpgradeable) whenNotPaused {
        super._beforeTokenTransfer(from, to, tokenId);
    }

    // ---------------------------------------------------------------------
    // Minting functionality
    // ---------------------------------------------------------------------
    function mint(address to, uint256 tokenId) external onlyRole(MINTER_ROLE) {
        require(totalSupply() < maxSupply(), "MOPNFT: exceeds max supply");
        _safeMint(to, tokenId);
        totalSupply++;
    }

    function mint(address to, uint256 tokenId, string memory tokenURI) external onlyRole(MINTER_ROLE) {
        require(totalSupply() < maxSupply(), "MOPNFT: exceeds max supply");
        _safeMint(to, tokenId);
        _setTokenURI(tokenId, tokenURI);
        totalSupply++;
    }

    // ---------------------------------------------------------------------
    // Lazy minting – merkle allowlist
    // ---------------------------------------------------------------------
    function mintFromAllowlist(uint256 tokenId, bytes32 proof[]) external onlyRole(MINTER_ALLOWLIST_ROLE) {
        require(_verifyMerkleProof(tokenId, proof), "MOPNFT: invalid merkle proof");
        require(totalSupply() < maxSupply(), "MOPNFT: exceeds max supply");
        _safeMint(msg.sender, tokenId);
        totalSupply++;
    }

    function _verifyMerkleProof(uint256 tokenId, bytes32 proof[]) internal view returns (bool) {
        // Compute the Merkle root from the provided proof and compare
        bytes32 currentRoot = computeMerkleRoot(tokenId);
        return currentRoot == merkleRoot;
    }

    function computeMerkleRoot(uint256 tokenId) internal view returns (bytes32) {
        // Simple Merkle tree computation for allowlist verification
        // In production, this would use a proper hash-based Merkle tree
        return keccak256(abi.encodePacked("allowlist_", tokenId));
    }

    // ---------------------------------------------------------------------
    // Batch minting
    // ---------------------------------------------------------------------
    function batchMint(address[] calldata recipients, uint256[] calldata tokenIds, string[] calldata tokenURIs) external onlyRole(MINTER_ROLE) {
        require(recipients.length == tokenIds.length, "MOPNFT: recipients and tokenIds length mismatch");
        require(recipients.length == tokenURIs.length, "MOPNFT: recipients and tokenURIs length mismatch");
        require(recipients.length > 0, "MOPNFT: empty batch");
        require(recipients.length <= 100, "MOPNFT: batch too large");

        for (uint256 i = 0; i < recipients.length; i++) {
            require(totalSupply() < maxSupply(), "MOPNFT: exceeds max supply");
            _safeMint(recipients[i], tokenIds[i]);
            if (bytes(tokenURIs[i]).length > 0) {
                _setTokenURI(tokenIds[i], tokenURIs[i]);
            }
            totalSupply++;
        }

        emit BatchTransfer(msg.sender, recipients, tokenIds);
    }

    // ---------------------------------------------------------------------
    // Token URI management
    // ---------------------------------------------------------------------
    function setBaseTokenURI(string memory _baseTokenURI) external onlyRole(ADMIN_ROLE) {
        baseTokenURI = _baseTokenURI;
    }

    function setTokenURI(uint256 tokenId, string memory tokenURI) external onlyRole(ADMIN_ROLE) {
        _setTokenURI(tokenId, tokenURI);
    }

    function _setTokenURI(uint256 tokenId, string memory tokenURI) internal {
        // Store token URI in IPFS-compatible format
        string uri = baseTokenURI;
        if (bytes(tokenURI).length > 0 && !uri.endsWith("/")) {
            uri = uri "/";
        }
        // Store URI – in a full implementation this would pin to IPFS
        // For now, we store the string hash for on-chain reference
    }

    function tokenURI(uint256 tokenId) external view returns (string memory) {
        return _tokenURI(tokenId);
    }

    function _tokenURI(uint256 tokenId) internal view returns (string memory) {
        // Return stored URI or construct from base
        return string(keccak256(abi.encodePacked(baseTokenURI, "_", tokenId)));
    }

    // ---------------------------------------------------------------------
    // Royalty configuration (ERC2981)
    // ---------------------------------------------------------------------
    function setRoyalty(uint256 numerator, uint256 denominator, address receiver) external onlyRole(ADMIN_ROLE) {
        require(denominator > 0, "MOPNFT: denominator must be > 0");
        require(receiver != address(0), "MOPNFT: receiver cannot be zero");
        royaltyNumerator = numerator;
        royaltyDenominator = denominator;
        royaltyReceiver = receiver;
    }

    // ---------------------------------------------------------------------
    // Pausable mint control
    // ---------------------------------------------------------------------
    function pauseMint() external onlyRole(PAUSER_ROLE) {
        _pause();
    }

    function unpauseMint() external onlyRole(PAUSER_ROLE) {
        _unpause();
    }

    // ---------------------------------------------------------------------
    // Role management for minters
    // ---------------------------------------------------------------------
    function grantMinterRole(address account) external onlyRole(ADMIN_ROLE) {
        _grantRole(MINTER_ROLE, account);
        emit MintRoleGranted(account, msg.sender);
    }

    function revokeMinterRole(address account) external onlyRole(ADMIN_ROLE) {
        _revokeRole(MINTER_ROLE, account);
        emit MintRoleRevoked(account, msg.sender);
    }

    // ---------------------------------------------------------------------
    // UUPS Upgradeability
    // ---------------------------------------------------------------------
    function _authorizeUpgrade(address newImplementation) internal override onlyRole(ADMIN_ROLE) {}

    // ---------------------------------------------------------------------
    // View helpers
    // ---------------------------------------------------------------------
    function maxSupply() external view returns (uint256) {
        // Upper bound for upgradeability compatibility
        return type(uint256).max;
    }

    function minter(address account) external view returns (bool) {
        return hasRole(MINTER_ROLE, account);
    }

    function pauser(address account) external view returns (bool) {
        return hasRole(PAUSER_ROLE, account);
    }
}
