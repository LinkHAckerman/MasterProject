// SPDX-License-Identifier: MIT
pragma solidity ^0.8.12;

import "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import "@openzeppelin/contracts/token/ERC721/extensions/ERC721Enumerable.sol";
import "@openzeppelin/contracts/token/ERC721/extensions/ERC721URIStorage.sol";
import "@openzeppelin/contracts/token/ERC2981/ERC2981.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/security/Pausable.sol";
import "@openzeppelin/contracts/utils/Strings.sol";

/**
 * @title MyNFT
 * @dev ERC721 NFT with enumerable, URI storage, royalty (ERC2981), and minting with payment.
 */
contract MyNFT is ERC721, ERC721Enumerable, ERC721URIStorage, ERC2981, Ownable, Pausable {
    using Strings for uint256;

    uint256 public constant MAX_SUPPLY = 1_000_000;
    uint256 public constant MINT_PRICE = 0.05 ether;
    uint256 public totalMinted;

    string public constant name = "MyNFT";
    string public constant symbol = "MNT";

    /**
     * @dev Constructor sets token name, symbol, and default royalty.
     */
    constructor() ERC721(name, symbol) {
        // Default royalty: 5% to contract owner
        _setDefaultRoyalty(msg.sender, 500); // 500 basis points = 5%
    }

    /**
     * @dev Mint `amount` tokens to `to`. Requires payment of MINT_PRICE per token.
     * @param to Recipient address.
     * @param amount Number of tokens to mint.
     */
    function mint(address to, uint256 amount) external payable onlyOwner whenNotPaused {
        require(totalMinted + amount <= MAX_SUPPLY, "Max supply exceeded");
        require(msg.value >= amount * MINT_PRICE, "Insufficient payment");

        for (uint256 i = 0; i < amount; i++) {
            uint256 tokenId = totalMinted + 1;
            _mint(to, tokenId);
            // Example metadata URI; replace with actual logic as needed
            _setTokenURI(tokenId, string(abi.encodePacked("https://api.magnusopus.com/metadata/", tokenId.toString())));
            totalMinted++;
        }
    }

    /**
     * @dev Set royalty for a specific token.
     * @param tokenId Token ID.
     * @param receiver Royalty receiver address.
     * @param royaltyFraction Royalty fraction in basis points.
     */
    function setTokenRoyalty(uint256 tokenId, address receiver, uint96 royaltyFraction) external onlyOwner {
        require(_exists(tokenId), "Nonexistent token");
        _setTokenRoyalty(tokenId, receiver, royaltyFraction);
    }

    /**
     * @dev Set default royalty for all tokens.
     * @param receiver Royalty receiver address.
     * @param royaltyFraction Royalty fraction in basis points.
     */
    function setDefaultRoyalty(address receiver, uint96 royaltyFraction) external onlyOwner {
        _setDefaultRoyalty(receiver, royaltyFraction);
    }

    /**
     * @dev Withdraw contract balance to owner.
     */
    function withdraw() external onlyOwner {
        uint256 balance = address(this).balance;
        require(balance > 0, "No funds to withdraw");
        (bool success, ) = owner().call{value: balance}(
            ""
        );
        require(success, "Transfer failed");
    }

    /**
     * @dev Pause the contract.
     */
    function pause() external onlyOwner {
        _pause();
    }

    /**
     * @dev Unpause the contract.
     */
    function unpause() external onlyOwner {
        _unpause();
    }

    // The following functions are overrides required by Solidity.

    function _beforeTokenTransfer(address from, address to, uint256 tokenId) internal override(ERC721, ERC721Enumerable) whenNotPaused {
        super._beforeTokenTransfer(from, to, tokenId);
    }

    function supportsInterface(bytes4 interfaceId) public view override(ERC721, ERC721Enumerable, ERC2981) returns (bool) {
        return super.supportsInterface(interfaceId);
    }

    function tokenURI(uint256 tokenId) public view override(ERC721, ERC721URIStorage) returns (string memory) {
        return super.tokenURI(tokenId);
    }

    function _burn(uint256 tokenId) internal override(ERC721, ERC721URIStorage) {
        super._burn(tokenId);
    }
}
