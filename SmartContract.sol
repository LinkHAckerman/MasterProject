// SPDX-License-Identifier: MIT
pragma solidity ^0.8.12;

import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/math/SafeMath.sol";
import "@openzeppelin/contracts/security/Pausable.sol";

contract MyNFT is
    Ownable,
    Pausable,
    ERC721,
    ERC721Enumerable,
    ERC721URIStorage,
    ERC165,
    ERC998RoyaltyFreeReceiver,
    ERC998Receiver
{
    using SafeMath for uint256;

    // Set max supply of tokens
    uint256 public constant MAX_SUPPLY = 1000000;

    // Set name and symbol of the NFT
    string public constant name = "MyNFT";
    string public constant symbol = "MNT";

    // Set constructor variables
    constructor() {
        _name(name);
        _symbol(symbol);
    }

    // Set function to mint new tokens
    function mint(address to, uint256 amount) external onlyOwner {
        require(totalSupply() + amount <= MAX_SUPPLY, "Max supply exceeded");
        _mint(to, amount);
    }

    // Set function to transfer tokens
    function transferFrom(address from, address to, uint256 tokenId) external override {
        _transferFrom(from, to, tokenId);
    }

    // Set function to set token URI
    function setTokenURI(uint256 tokenId, string memory _uri) external onlyOwner {
        _setTokenURI(tokenId, _uri);
    }

    // Set function to pause and unpause the contract
    function pause() external onlyOwner {
        _pause();
    }

    function unpause() external onlyOwner {
        _unpause();
    }

    // Set function to get the token URI
    function tokenURI(uint256 tokenId) external view returns (string memory) {
        return _tokenURI(tokenId);
    }

    // Set function to get the total supply of tokens
    function totalSupply() external view returns (uint256) {
        return _totalSupply();
    }

    // Set function to get the balance of an address
    function balanceOf(address owner) external view returns (uint256) {
        return _balanceOf(owner);
    }

    // Set function to approve a spender to transfer tokens on behalf of an owner
    function approve(address spender, uint256 tokenId) external {
        _approve(spender, tokenId);
    }

    // Set function to get the approved spender for a token
    function isApprovedForAll(address owner, address operator) external view returns (bool) {
        return _isApprovedForAll(owner, operator);
    }

    // Set function to transferFrom an operator on behalf of an owner
    function safeTransferFrom(address from, address to, uint256 tokenId, bytes memory _data) external override {
        _safeTransferFrom(from, to, tokenId, _data);
    }

    // Set function to transferFrom an operator on behalf of an owner and approve it for further transfers
    function safeTransferFrom(address from, address to, uint256 tokenId, bytes memory _data) external override {
        _safeTransferFrom(from, to, tokenId, _data);
        _approve(to, tokenId);
    }

    // Set function to get the royalty information for a token
    function royaltyInfo(address tokenAddress, address to) external view returns (uint256, uint256) {
        return _royaltyInfo(tokenAddress, to);
    }

    // Set function to set the royalty information for a token
    function setRoyaltyInfo(address tokenAddress, address to, uint256 royaltyPercentage) external onlyOwner {
        _setRoyaltyInfo(tokenAddress, to, royaltyPercentage);
    }

}
