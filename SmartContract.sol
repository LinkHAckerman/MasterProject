// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/*
 * Magnum Opus – Unified Token & NFT Suite
 * -------------------------------------------------
 * This file contains two upgradeable contracts:
 *   1. MagnumOpusToken   – ERC20 with snapshot, permit, burn, pausable, role‑based minting, airdrop and batch transfer.
 *   2. MagnumOpusNFT     – ERC721 with enumerable, URI storage, ERC2981 royalties, lazy minting (Merkle allowlist),
 *                         batch mint, pausable and upgradeable via UUPS proxy.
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
 * @dev ERC20 token with upgradeability, snapshot, permit, role‑based minting, airdrop, batch transfer and pausable controls.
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
    // Access‑controlled functions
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
 *      lazy minting (Merkle allowlist), batch mint, pausable controls and dynamic URI.
 */
contract MagnumOpusNFT is
    Initializable,
    ERC721Upgradeable,
    ERC721EnumerableUpgradeable,
    ERC721URIStorageUpgradeable,
    ERC2981Upgradeable,
    AccessControlUpgradeable,
    PausableUpgradeable,
    UUPSUpgradeable,
    ReentrancyGuardUpgradeable
{
    // Roles
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");
    bytes32 public constant PAUSER_ROLE = keccak256("PAUSER_ROLE");
    bytes32 public constant URI_SETTER_ROLE = keccak256("URI_SETTER_ROLE");
    bytes32 public constant MERKLE_ROOT_SETTER_ROLE = keccak256("MERKLE_ROOT_SETTER_ROLE");
    bytes32 public constant ROYALTY_SETTER_ROLE = keccak256("ROYALTY_SETTER_ROLE");

    // Merkle root for lazy‑mint allowlist
    bytes32 public merkleRoot;

    // Track tokenIds that have been claimed via lazy mint to prevent double claim
    mapping(uint256 => bool) private _claimed;

    // Base URI (optional, can be empty if tokenURI is set individually)
    string private _baseTokenURI;

    // Events
    event MerkleRootUpdated(bytes32 newRoot);
    event LazyMintClaimed(address indexed claimant, uint256 indexed tokenId);
    event BatchMintCompleted(uint256[] tokenIds, address[] recipients);
    event BaseURISet(string newBaseURI);
    event RoyaltyInfoSet(address receiver, uint96 feeNumerator);

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() initializer {}

    function initialize(
        string memory name_,
        string memory symbol_,
        string memory baseURI_,
        address royaltyReceiver,
        uint96 royaltyFeeNumerator
    ) public initializer {
        __ERC721_init(name_, symbol_);
        __ERC721Enumerable_init();
        __ERC721URIStorage_init();
        __ERC2981_init();
        __AccessControl_init();
        __Pausable_init();
        __UUPSUpgradeable_init();
        __ReentrancyGuard_init();

        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(ADMIN_ROLE, msg.sender);
        _grantRole(MINTER_ROLE, msg.sender);
        _grantRole(PAUSER_ROLE, msg.sender);
        _grantRole(URI_SETTER_ROLE, msg.sender);
        _grantRole(MERKLE_ROOT_SETTER_ROLE, msg.sender);
        _grantRole(ROYALTY_SETTER_ROLE, msg.sender);

        _baseTokenURI = baseURI_;
        emit BaseURISet(baseURI_);

        _setDefaultRoyalty(royaltyReceiver, royaltyFeeNumerator);
        emit RoyaltyInfoSet(royaltyReceiver, royaltyFeeNumerator);
    }

    // ---------------------------------------------------------------------
    // Minting functions
    // ---------------------------------------------------------------------
    function setBaseURI(string memory newBaseURI) external onlyRole(URI_SETTER_ROLE) {
        _baseTokenURI = newBaseURI;
        emit BaseURISet(newBaseURI);
    }

    function setMerkleRoot(bytes32 newRoot) external onlyRole(MERKLE_ROOT_SETTER_ROLE) {
        merkleRoot = newRoot;
        emit MerkleRootUpdated(newRoot);
    }

    function setDefaultRoyalty(address receiver, uint96 feeNumerator) external onlyRole(ROYALTY_SETTER_ROLE) {
        _setDefaultRoyalty(receiver, feeNumerator);
        emit RoyaltyInfoSet(receiver, feeNumerator);
    }

    function safeMint(address to) external onlyRole(MINTER_ROLE) returns (uint256) {
        uint256 tokenId = _mint(to);
        return tokenId;
    }

    function _mint(address to) internal returns (uint256) {
        uint256 tokenId = ERC721EnumerableUpgradeable.totalSupply() + 1;
        _safeMint(to, tokenId);
        return tokenId;
    }

    function mintWithURI(address to, string memory uri) external onlyRole(MINTER_ROLE) returns (uint256) {
        uint256 tokenId = _mint(to);
        _setTokenURI(tokenId, uri);
        return tokenId;
    }

    function batchMint(address[] calldata recipients) external onlyRole(MINTER_ROLE) returns (uint256[] memory) {
        require(recipients.length > 0, "MON: empty batch");
        require(recipients.length <= 100, "MON: batch too large");

        uint256[] memory tokenIds = new uint256[](recipients.length);
        for (uint256 i = 0; i < recipients.length; i++) {
            tokenIds[i] = _mint(recipients[i]);
        }
        emit BatchMintCompleted(tokenIds, recipients);
        return tokenIds;
    }

    // ---------------------------------------------------------------------
    // Lazy minting (Merkle allowlist)
    // ---------------------------------------------------------------------
    function claimLazyMint(
        uint256 tokenId,
        bytes32[] calldata merkleProof
    ) external nonReentrant whenNotPaused {
        require(merkleRoot != bytes32(0), "MON: merkle root not set");
        require(!_claimed[tokenId], "MON: already claimed");

        bytes32 leaf = keccak256(abi.encodePacked(msg.sender, tokenId));
        require(MerkleProofUpgradeable.verify(merkleProof, merkleRoot, leaf), "MON: invalid merkle proof");

        _claimed[tokenId] = true;
        _safeMint(msg.sender, tokenId);
        emit LazyMintClaimed(msg.sender, tokenId);
    }

    // ---------------------------------------------------------------------
    // ERC721 overrides
    // ---------------------------------------------------------------------
    function _update(address to, uint256 tokenId, address auth) internal override(ERC721Upgradeable, ERC721EnumerableUpgradeable) whenNotPaused {
        super._update(to, tokenId, auth);
    }

    function _increaseBalance(address account, uint128 value) internal override(ERC721Upgradeable, ERC721EnumerableUpgradeable) {
        super._increaseBalance(account, value);
    }

    function tokenURI(uint256 tokenId) public view override(ERC721Upgradeable, ERC721URIStorageUpgradeable) returns (string memory) {
        string memory uri = super.tokenURI(tokenId);
        if (bytes(uri).length == 0 && bytes(_baseTokenURI).length > 0) {
            return string(abi.encodePacked(_baseTokenURI, StringsUpgradeable.toString(tokenId), ".json"));
        }
        return uri;
    }

    function supportsInterface(bytes4 interfaceId) public view override(ERC721Upgradeable, ERC721EnumerableUpgradeable, ERC721URIStorageUpgradeable, ERC2981Upgradeable, AccessControlUpgradeable) returns (bool) {
        return super.supportsInterface(interfaceId);
    }

    // ---------------------------------------------------------------------
    // UUPS Upgradeability
    // ---------------------------------------------------------------------
    function _authorizeUpgrade(address newImplementation) internal override onlyRole(ADMIN_ROLE) {}

    // ---------------------------------------------------------------------
    // View helpers
    // ---------------------------------------------------------------------
    function isClaimed(uint256 tokenId) external view returns (bool) {
        return _claimed[tokenId];
    }

    function getBaseURI() external view returns (string memory) {
        return _baseTokenURI;
    }

    function getMerkleRoot() external view returns (bytes32) {
        return merkleRoot;
    }
}