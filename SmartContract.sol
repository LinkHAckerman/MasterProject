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
    PausableUpgradeable,
    ReentrancyGuardUpgradeable,
    UUPSUpgradeable
{
    // Roles
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");
    bytes32 public constant PAUSER_ROLE = keccak256("PAUSER_ROLE");
    bytes32 public constant ROYALTY_ROLE = keccak256("ROYALTY_ROLE");
    bytes32 public constant URI_SETTER_ROLE = keccak256("URI_SETTER_ROLE");

    // Lazy minting: merkle root for allowlist
    bytes32 public merkleRoot;
    mapping(bytes32 => bool) public usedMerkleProofs;
    mapping(uint256 => address) public tokenRoyaltyReceiver;
    mapping(uint256 => uint96) public tokenRoyaltyFraction;

    // Base URI for token metadata
    string public baseURI;
    string public baseExtension = ".json";
    bool public baseURIExtended = false;

    // Minting configuration
    uint256 public maxSupply = 10000;
    uint256 public maxMintPerTx = 20;
    uint256 public mintPrice = 0.05 ether;
    bool public publicMintEnabled = false;
    bool public allowlistMintEnabled = false;

    // Events
    event LazyMint(uint256 indexed tokenId, address indexed minter, address indexed to, string uri);
    event BatchMint(address indexed minter, address[] recipients, uint256[] tokenIds, string[] uris);
    event MerkleRootUpdated(bytes32 indexed newRoot);
    event BaseURIUpdated(string newBaseURI);
    event BaseExtensionUpdated(string newBaseExtension);
    event MintPriceUpdated(uint256 newPrice);
    event MaxMintPerTxUpdated(uint256 newMax);
    event PublicMintToggled(bool enabled);
    event AllowlistMintToggled(bool enabled);
    event MaxSupplyUpdated(uint256 newMaxSupply);
    event RoyaltySet(uint256 indexed tokenId, address indexed receiver, uint96 feeNumerator);
    event RoyaltyUpdated(address indexed receiver, uint96 feeNumerator);
    event TokensBurned(address indexed from, uint256[] tokenIds);
    event URIUpdated(uint256 indexed tokenId, string newURI);
    event ContractURIUpdated(string newContractURI);

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() initializer {}

    function initialize(
        string memory name,
        string memory symbol,
        uint256 royaltyFeeNumerator
    ) public initializer {
        __ERC721_init(name, symbol);
        __ERC721Enumerable_init();
        __ERC721URIStorage_init();
        __ERC2981_init(royaltyFeeNumerator);
        __AccessControl_init();
        __Pausable_init();
        __ReentrancyGuard_init();
        __UUPSUpgradeable_init();

        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(ADMIN_ROLE, msg.sender);
        _grantRole(MINTER_ROLE, msg.sender);
        _grantRole(PAUSER_ROLE, msg.sender);
        _grantRole(ROYALTY_ROLE, msg.sender);
        _grantRole(URI_SETTER_ROLE, msg.sender);
    }

    // ---------------------------------------------------------------------
    // Core ERC721 overrides
    // ---------------------------------------------------------------------
    function _beforeTokenTransfer(
        address from,
        address to,
        uint256 tokenId,
        uint256 batchSize
    ) internal override(ERC721Upgradeable, ERC721EnumerableUpgradeable) whenNotPaused {
        super._beforeTokenTransfer(from, to, tokenId, batchSize);
    }

    function _burn(uint256 tokenId) internal override(ERC721Upgradeable, ERC721URIStorageUpgradeable) whenNotPaused {
        super._burn(tokenId);
        delete tokenRoyaltyReceiver[tokenId];
        delete tokenRoyaltyFraction[tokenId];
    }

    function tokenURI(uint256 tokenId) public view override(ERC721Upgradeable, ERC721URIStorageUpgradeable) returns (string memory) {
        require(_exists(tokenId), "ERC721URIStorage: URI query for nonexistent token");

        string memory currentURI = _tokenURIs[tokenId];
        if (bytes(currentURI).length == 0) {
            if (bytes(baseURI).length == 0) {
                return "";
            }
            if (baseURIExtended) {
                return string(abi.encodePacked(baseURI, StringsUpgradeable.toString(tokenId), baseExtension));
            } else {
                return string(abi.encodePacked(baseURI, StringsUpgradeable.toString(tokenId)));
            }
        }
        return currentURI;
    }

    function supportsInterface(bytes4 interfaceId) public view override(ERC721Upgradeable, ERC721EnumerableUpgradeable, ERC721URIStorageUpgradeable, ERC2981Upgradeable, AccessControlUpgradeable, UUPSUpgradeable) returns (bool) {
        return super.supportsInterface(interfaceId);
    }

    // ---------------------------------------------------------------------
    // Minting functions
    // ---------------------------------------------------------------------
    function safeMint(address to, string memory uri) external onlyRole(MINTER_ROLE) nonReentrant {
        uint256 tokenId = _nextTokenId();
        require(tokenId < maxSupply, "MOP: max supply reached");
        _safeMint(to, tokenId);
        _setTokenURI(tokenId, uri);
        emit LazyMint(tokenId, msg.sender, to, uri);
    }

    function publicMint(uint256 quantity, string[] calldata uris) external payable nonReentrant whenNotPaused {
        require(publicMintEnabled, "MOP: public mint not enabled");
        require(quantity > 0 && quantity <= maxMintPerTx, "MOP: invalid quantity");
        require(msg.value >= mintPrice * quantity, "MOP: insufficient payment");
        require(totalSupply() + quantity <= maxSupply, "MOP: max supply reached");
        require(uris.length == quantity, "MOP: URI count mismatch");

        address minter = msg.sender;
        uint256[] memory tokenIds = new uint256[](quantity);
        string[] memory mintedURIs = new string[](quantity);

        for (uint256 i = 0; i < quantity; i++) {
            uint256 tokenId = _nextTokenId();
            _safeMint(minter, tokenId);
            _setTokenURI(tokenId, uris[i]);
            tokenIds[i] = tokenId;
            mintedURIs[i] = uris[i];
        }

        if (msg.value > mintPrice * quantity) {
            payable(minter).sendValue(msg.value - mintPrice * quantity);
        }

        emit BatchMint(minter, new address[](quantity), tokenIds, mintedURIs);
    }

    function allowlistMint(
        uint256 quantity,
        string[] calldata uris,
        bytes32[] calldata merkleProof
    ) external payable nonReentrant whenNotPaused {
        require(allowlistMintEnabled, "MOP: allowlist mint not enabled");
        require(quantity > 0 && quantity <= maxMintPerTx, "MOP: invalid quantity");
        require(msg.value >= mintPrice * quantity, "MOP: insufficient payment");
        require(totalSupply() + quantity <= maxSupply, "MOP: max supply reached");
        require(uris.length == quantity, "MOP: URI count mismatch");
        require(merkleRoot != bytes32(0), "MOP: no merkle root set");

        bytes32 leaf = keccak256(abi.encodePacked(msg.sender, quantity));
        require(MerkleProofUpgradeable.verify(merkleProof, merkleRoot, leaf), "MOP: invalid merkle proof");
        require(!usedMerkleProofs[leaf], "MOP: merkle proof already used");
        usedMerkleProofs[leaf] = true;

        address minter = msg.sender;
        uint256[] memory tokenIds = new uint256[](quantity);
        string[] memory mintedURIs = new string[](quantity);

        for (uint256 i = 0; i < quantity; i++) {
            uint256 tokenId = _nextTokenId();
            _safeMint(minter, tokenId);
            _setTokenURI(tokenId, uris[i]);
            tokenIds[i] = tokenId;
            mintedURIs[i] = uris[i];
        }

        if (msg.value > mintPrice * quantity) {
            payable(minter).sendValue(msg.value - mintPrice * quantity);
        }

        emit BatchMint(minter, new address[](quantity), tokenIds, mintedURIs);
    }

    function batchMint(
        address[] calldata recipients,
        string[] calldata uris
    ) external onlyRole(MINTER_ROLE) nonReentrant {
        require(recipients.length == uris.length, "MOP: recipients and URIs length mismatch");
        require(recipients.length > 0 && recipients.length <= 100, "MOP: invalid batch size");
        require(totalSupply() + recipients.length <= maxSupply, "MOP: max supply reached");

        uint256[] memory tokenIds = new uint256[](recipients.length);
        for (uint256 i = 0; i < recipients.length; i++) {
            uint256 tokenId = _nextTokenId();
            _safeMint(recipients[i], tokenId);
            _setTokenURI(tokenId, uris[i]);
            tokenIds[i] = tokenId;
        }

        emit BatchMint(msg.sender, recipients, tokenIds, uris);
    }

    // ---------------------------------------------------------------------
    // Royalty functions (ERC2981)
    // ---------------------------------------------------------------------
    function setTokenRoyalty(
        uint256 tokenId,
        address receiver,
        uint96 feeNumerator
    ) external onlyRole(ROYALTY_ROLE) {
        require(_exists(tokenId), "MOP: token does not exist");
        require(feeNumerator <= 10000, "MOP: royalty fee too high");
        tokenRoyaltyReceiver[tokenId] = receiver;
        tokenRoyaltyFraction[tokenId] = feeNumerator;
        _setTokenRoyalty(tokenId, receiver, feeNumerator);
        emit RoyaltySet(tokenId, receiver, feeNumerator);
    }

    function setDefaultRoyalty(address receiver, uint96 feeNumerator) external onlyRole(ROYALTY_ROLE) {
        require(feeNumerator <= 10000, "MOP: royalty fee too high");
        _setDefaultRoyalty(receiver, feeNumerator);
        emit RoyaltyUpdated(receiver, feeNumerator);
    }

    function royaltyInfo(uint256 tokenId, uint256 salePrice) external view override(ERC2981Upgradeable) returns (address receiver, uint256 royaltyAmount) {
        if (tokenRoyaltyReceiver[tokenId] != address(0)) {
            return (tokenRoyaltyReceiver[tokenId], (salePrice * tokenRoyaltyFraction[tokenId]) / 10000);
        }
        return super.royaltyInfo(tokenId, salePrice);
    }

    // ---------------------------------------------------------------------
    // URI Management
    // ---------------------------------------------------------------------
    function setBaseURI(string memory newBaseURI) external onlyRole(URI_SETTER_ROLE) {
        baseURI = newBaseURI;
        emit BaseURIUpdated(newBaseURI);
    }

    function setBaseExtension(string memory newBaseExtension) external onlyRole(URI_SETTER_ROLE) {
        baseExtension = newBaseExtension;
        emit BaseExtensionUpdated(newBaseExtension);
    }

    function setBaseURIExtended(bool extended) external onlyRole(URI_SETTER_ROLE) {
        baseURIExtended = extended;
    }

    function setTokenURI(uint256 tokenId, string memory uri) external onlyRole(URI_SETTER_ROLE) {
        require(_exists(tokenId), "MOP: token does not exist");
        _setTokenURI(tokenId, uri);
        emit URIUpdated(tokenId, uri);
    }

    function setContractURI(string memory uri) external onlyRole(URI_SETTER_ROLE) {
        _setContractURI(uri);
        emit ContractURIUpdated(uri);
    }

    // ---------------------------------------------------------------------
    // Configuration
    // ---------------------------------------------------------------------
    function setMintPrice(uint256 newPrice) external onlyRole(ADMIN_ROLE) {
        mintPrice = newPrice;
        emit MintPriceUpdated(newPrice);
    }

    function setMaxMintPerTx(uint256 newMax) external onlyRole(ADMIN_ROLE) {
        require(newMax > 0 && newMax <= 100, "MOP: invalid max mint per tx");
        maxMintPerTx = newMax;
        emit MaxMintPerTxUpdated(newMax);
    }

    function togglePublicMint(bool enabled) external onlyRole(ADMIN_ROLE) {
        publicMintEnabled = enabled;
        emit PublicMintToggled(enabled);
    }

    function toggleAllowlistMint(bool enabled) external onlyRole(ADMIN_ROLE) {
        allowlistMintEnabled = enabled;
        emit AllowlistMintToggled(enabled);
    }

    function setMaxSupply(uint256 newMaxSupply) external onlyRole(ADMIN_ROLE) {
        require(newMaxSupply >= totalSupply(), "MOP: new max supply < total supply");
        maxSupply = newMaxSupply;
        emit MaxSupplyUpdated(newMaxSupply);
    }

    function setMerkleRoot(bytes32 newRoot) external onlyRole(ADMIN_ROLE) {
        merkleRoot = newRoot;
        emit MerkleRootUpdated(newRoot);
    }

    // ---------------------------------------------------------------------
    // Pausable controls
    // ---------------------------------------------------------------------
    function pause() external onlyRole(PAUSER_ROLE) {
        _pause();
    }

    function unpause() external onlyRole(PAUSER_ROLE) {
        _unpause();
    }

    // ---------------------------------------------------------------------
    // Burn functionality
    // ---------------------------------------------------------------------
    function burn(uint256 tokenId) external nonReentrant whenNotPaused {
        require(_isApprovedOrOwner(msg.sender, tokenId), "ERC721: caller is not owner nor approved");
        _burn(tokenId);
    }

    function batchBurn(uint256[] calldata tokenIds) external nonReentrant whenNotPaused {
        for (uint256 i = 0; i < tokenIds.length; i++) {
            require(_isApprovedOrOwner(msg.sender, tokenIds[i]), "ERC721: caller is not owner nor approved");
            _burn(tokenIds[i]);
        }
        emit TokensBurned(msg.sender, tokenIds);
    }

    // ---------------------------------------------------------------------
    // UUPS Upgradeability
    // ---------------------------------------------------------------------
    function _authorizeUpgrade(address newImplementation) internal override onlyRole(ADMIN_ROLE) {}

    // ---------------------------------------------------------------------
    // Internal helpers
    // ---------------------------------------------------------------------
    function _nextTokenId() internal view returns (uint256) {
        return totalSupply();
    }

    // ---------------------------------------------------------------------
    // ETH withdrawal
    // ---------------------------------------------------------------------
    function withdraw() external onlyRole(ADMIN_ROLE) {
        payable(msg.sender).sendValue(address(this).balance);
    }

    // ---------------------------------------------------------------------
    // Receive ETH
    // ---------------------------------------------------------------------
    receive() external payable {}

    // ---------------------------------------------------------------------
    // View helpers
    // ---------------------------------------------------------------------
    function getMintConfig() external view returns (
        uint256 _maxSupply,
        uint256 _maxMintPerTx,
        uint256 _mintPrice,
        bool _publicMintEnabled,
        bool _allowlistMintEnabled,
        bytes32 _merkleRoot
    ) {
        return (maxSupply, maxMintPerTx, mintPrice, publicMintEnabled, allowlistMintEnabled, merkleRoot);
    }

    function getTokenRoyaltyInfo(uint256 tokenId) external view returns (address receiver, uint96 feeNumerator) {
        return (tokenRoyaltyReceiver[tokenId], tokenRoyaltyFraction[tokenId]);
    }

    function isMinter(address account) external view returns (bool) {
        return hasRole(MINTER_ROLE, account);
    }

    function contractURI() external view returns (string memory) {
        return _contractURI();
    }
}