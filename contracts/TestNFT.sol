// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

/* @depends ERC721A, Ownable, ReentrancyGuard */
/* @feature batchMinting */

import "erc721a/contracts/ERC721A.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/security/ReentrancyGuard.sol";

import "@openzeppelin/contracts/security/Pausable.sol";


import "@openzeppelin/contracts/interfaces/IERC2981.sol";

import "erc721a/contracts/ERC721A.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/security/ReentrancyGuard.sol";
import "@openzeppelin/contracts/interfaces/IERC2981.sol";
import "@openzeppelin/contracts/security/Pausable.sol";

/**
 * @title TestNFT
 * @dev ERC721A NFT contract with batch minting optimization for Base network
 * @notice This contract implements a gas-optimized NFT with multi-phase minting using ERC721A
 */
contract TestNFT is 
    ERC721A,
    Ownable,
    ReentrancyGuard,
    Pausable,
    IERC2981
{
    // ============ STATE VARIABLES ============
    
    /// @notice Maximum supply of tokens (0 = unlimited)
    
    uint256 public constant MAX_SUPPLY = 10000;
    
    
    /// @notice Base URI for token metadata
    string private _baseTokenURI;
    
    
    
    
    /// @notice Royalty recipient address
    address public royaltyRecipient;
    
    /// @notice Royalty percentage in basis points (e.g., 500 = 5%)
    uint96 public royaltyPercentage;
    
    
    // ============ PHASE MANAGEMENT ============
    
    /// @notice Current active phase
    uint256 public currentPhase = 0;
    
    /// @notice Phase configurations
    mapping(uint256 => Phase) public phases;
    
    /// @notice Per-address mint count for each phase
    mapping(address => mapping(uint256 => uint256)) public phaseMintCounts;
    
    /// @notice Merkle roots for whitelist verification per phase
    mapping(uint256 => bytes32) public phaseMerkleRoots;
    
    /// @notice Total number of configured phases
    uint256 public totalPhases;
    
    struct Phase {
        string name;
        PhaseType phaseType;
        uint256 startTime;
        uint256 endTime;
        uint256 price;
        uint256 maxSupply;
        uint256 perWalletLimit;
        uint256 minted;
        bool active;
    }
    
    enum PhaseType {
        GTD,    // Guaranteed allocation
        FCFS,   // First-come-first-serve
        PUBLIC  // Public minting
    }
    
    // ============ EVENTS ============
    
    event PhaseConfigured(uint256 indexed phaseId, string name, PhaseType phaseType);
    event PhaseActivated(uint256 indexed phaseId);
    event PhaseDeactivated(uint256 indexed phaseId);
    event TokensMinted(address indexed to, uint256 indexed startTokenId, uint256 quantity, uint256 phaseId);
    
    
    event RoyaltyConfigured(address recipient, uint96 percentage);
    
    
    // ============ ERRORS ============
    
    error PhaseNotActive();
    error PhaseSupplyExceeded();
    error InsufficientPayment();
    error ExceedsWalletLimit();
    error NotWhitelisted();
    error AllocationExceeded();
    
    error MaxSupplyExceeded();
    
    error InvalidPhaseConfiguration();
    error UnauthorizedAccess();
    error InvalidTokenId();
    error InvalidQuantity();
    
    
    // ============ CONSTRUCTOR ============
    
    constructor(
        string memory baseTokenURI,
        address _royaltyRecipient,
        uint96 _royaltyPercentage
    ) ERC721A("TestNFT", "TNFT") {
        _baseTokenURI = baseTokenURI;
        
        royaltyRecipient = _royaltyRecipient;
        royaltyPercentage = _royaltyPercentage;
        
    }
    
    // ============ MINTING FUNCTIONS ============
    
    /**
     * @notice Mint tokens during active phase (batch optimized)
     * @param quantity Number of tokens to mint
     * @param merkleProof Merkle proof for whitelist verification (if applicable)
     */
    function mint(
        uint256 quantity,
        bytes32[] calldata merkleProof
    ) external payable nonReentrant whenNotPaused {
        if (quantity == 0) {
            revert InvalidQuantity();
        }
        
        Phase storage phase = phases[currentPhase];
        
        // Validate phase is active
        if (!phase.active || block.timestamp < phase.startTime) {
            revert PhaseNotActive();
        }
        
        if (phase.endTime > 0 && block.timestamp > phase.endTime) {
            revert PhaseNotActive();
        }
        
        // Validate payment
        if (msg.value < phase.price * quantity) {
            revert InsufficientPayment();
        }
        
        // Validate phase supply
        if (phase.maxSupply > 0 && phase.minted + quantity > phase.maxSupply) {
            revert PhaseSupplyExceeded();
        }
        
        
        // Validate total supply
        if (totalSupply() + quantity > MAX_SUPPLY) {
            revert MaxSupplyExceeded();
        }
        
        
        // Validate per-wallet limit
        if (phase.perWalletLimit > 0) {
            if (phaseMintCounts[msg.sender][currentPhase] + quantity > phase.perWalletLimit) {
                revert ExceedsWalletLimit();
            }
        }
        
        // Validate whitelist for GTD and FCFS phases
        if (phase.phaseType != PhaseType.PUBLIC) {
            if (!_verifyWhitelist(msg.sender, merkleProof, currentPhase)) {
                revert NotWhitelisted();
            }
        }
        
        // Update counters
        phase.minted += quantity;
        phaseMintCounts[msg.sender][currentPhase] += quantity;
        
        // Batch mint tokens (ERC721A optimization)
        uint256 startTokenId = _nextTokenId();
        _safeMint(msg.sender, quantity);
        
        emit TokensMinted(msg.sender, startTokenId, quantity, currentPhase);
    }
    
    /**
     * @notice Owner mint function for airdrops and team allocation (batch optimized)
     * @param to Recipient address
     * @param quantity Number of tokens to mint
     */
    function ownerMint(address to, uint256 quantity) external onlyOwner {
        if (quantity == 0) {
            revert InvalidQuantity();
        }
        
        
        if (totalSupply() + quantity > MAX_SUPPLY) {
            revert MaxSupplyExceeded();
        }
        
        
        uint256 startTokenId = _nextTokenId();
        _safeMint(to, quantity);
        
        emit TokensMinted(to, startTokenId, quantity, type(uint256).max); // Special phase ID for owner mints
    }
    
    /**
     * @notice Batch mint to multiple addresses (owner only)
     * @param recipients Array of recipient addresses
     * @param quantities Array of quantities for each recipient
     */
    function batchOwnerMint(
        address[] calldata recipients,
        uint256[] calldata quantities
    ) external onlyOwner {
        if (recipients.length != quantities.length) {
            revert InvalidQuantity();
        }
        
        uint256 totalQuantity = 0;
        for (uint256 i = 0; i < quantities.length; i++) {
            totalQuantity += quantities[i];
        }
        
        
        if (totalSupply() + totalQuantity > MAX_SUPPLY) {
            revert MaxSupplyExceeded();
        }
        
        
        for (uint256 i = 0; i < recipients.length; i++) {
            if (quantities[i] > 0) {
                uint256 startTokenId = _nextTokenId();
                _safeMint(recipients[i], quantities[i]);
                emit TokensMinted(recipients[i], startTokenId, quantities[i], type(uint256).max);
            }
        }
    }
    
    // ============ PHASE MANAGEMENT ============
    
    /**
     * @notice Configure a minting phase
     */
    function configurePhase(
        uint256 phaseId,
        string calldata name,
        PhaseType phaseType,
        uint256 startTime,
        uint256 endTime,
        uint256 price,
        uint256 maxSupply,
        uint256 perWalletLimit,
        bytes32 merkleRoot
    ) external onlyOwner {
        if (startTime >= endTime && endTime > 0) {
            revert InvalidPhaseConfiguration();
        }
        
        phases[phaseId] = Phase({
            name: name,
            phaseType: phaseType,
            startTime: startTime,
            endTime: endTime,
            price: price,
            maxSupply: maxSupply,
            perWalletLimit: perWalletLimit,
            minted: 0,
            active: false
        });
        
        if (merkleRoot != bytes32(0)) {
            phaseMerkleRoots[phaseId] = merkleRoot;
        }
        
        if (phaseId >= totalPhases) {
            totalPhases = phaseId + 1;
        }
        
        emit PhaseConfigured(phaseId, name, phaseType);
    }
    
    /**
     * @notice Activate a phase
     */
    function activatePhase(uint256 phaseId) external onlyOwner {
        if (phaseId >= totalPhases) {
            revert InvalidPhaseConfiguration();
        }
        
        // Deactivate current phase
        if (currentPhase < totalPhases) {
            phases[currentPhase].active = false;
            emit PhaseDeactivated(currentPhase);
        }
        
        // Activate new phase
        phases[phaseId].active = true;
        currentPhase = phaseId;
        emit PhaseActivated(phaseId);
    }
    
    // ============ WHITELIST VERIFICATION ============
    
    /**
     * @notice Verify whitelist using Merkle proof
     */
    function _verifyWhitelist(
        address account,
        bytes32[] calldata merkleProof,
        uint256 phaseId
    ) internal view returns (bool) {
        bytes32 merkleRoot = phaseMerkleRoots[phaseId];
        if (merkleRoot == bytes32(0)) {
            return true; // No whitelist configured
        }
        
        bytes32 node = keccak256(abi.encodePacked(account));
        return _verifyMerkleProof(merkleProof, merkleRoot, node);
    }
    
    /**
     * @notice Verify Merkle proof
     */
    function _verifyMerkleProof(
        bytes32[] memory proof,
        bytes32 root,
        bytes32 leaf
    ) internal pure returns (bool) {
        bytes32 computedHash = leaf;
        
        for (uint256 i = 0; i < proof.length; i++) {
            bytes32 proofElement = proof[i];
            if (computedHash <= proofElement) {
                computedHash = keccak256(abi.encodePacked(computedHash, proofElement));
            } else {
                computedHash = keccak256(abi.encodePacked(proofElement, computedHash));
            }
        }
        
        return computedHash == root;
    }
    
    // ============ METADATA FUNCTIONS ============
    
    /**
     * @notice Get token URI
     */
    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        if (!_exists(tokenId)) {
            revert InvalidTokenId();
        }
        
        return bytes(_baseTokenURI).length > 0
            ? string(abi.encodePacked(_baseTokenURI, _toString(tokenId)))
            : "";
    }
    
    
    
    // ============ ROYALTY FUNCTIONS ============
    
    
    /**
     * @notice Configure royalties (EIP-2981)
     */
    function setRoyaltyInfo(address recipient, uint96 percentage) external onlyOwner {
        require(percentage <= 1000, "Royalty too high"); // Max 10%
        royaltyRecipient = recipient;
        royaltyPercentage = percentage;
        emit RoyaltyConfigured(recipient, percentage);
    }
    
    /**
     * @notice Get royalty info for a token
     */
    function royaltyInfo(uint256, uint256 salePrice)
        external
        view
        override
        returns (address receiver, uint256 royaltyAmount)
    {
        receiver = royaltyRecipient;
        royaltyAmount = (salePrice * royaltyPercentage) / 10000;
    }
    
    
    // ============ QUERY FUNCTIONS ============
    
    /**
     * @notice Get current phase information
     */
    function getCurrentPhase() external view returns (Phase memory) {
        return phases[currentPhase];
    }
    
    /**
     * @notice Get remaining allocation for an address in current phase
     */
    function getRemainingAllocation(address account) external view returns (uint256) {
        Phase memory phase = phases[currentPhase];
        if (phase.perWalletLimit == 0) {
            return type(uint256).max; // No limit
        }
        
        uint256 minted = phaseMintCounts[account][currentPhase];
        return minted >= phase.perWalletLimit ? 0 : phase.perWalletLimit - minted;
    }
    
    /**
     * @notice Get tokens owned by address (gas-optimized)
     */
    function tokensOfOwner(address owner) external view returns (uint256[] memory) {
        uint256 tokenCount = balanceOf(owner);
        if (tokenCount == 0) {
            return new uint256[](0);
        }
        
        uint256[] memory tokens = new uint256[](tokenCount);
        uint256 index = 0;
        uint256 supply = totalSupply();
        
        for (uint256 tokenId = _startTokenId(); tokenId < supply && index < tokenCount; tokenId++) {
            if (ownerOf(tokenId) == owner) {
                tokens[index++] = tokenId;
            }
        }
        
        return tokens;
    }
    
    // ============ ADMIN FUNCTIONS ============
    
    
    /**
     * @notice Pause contract
     */
    function pause() external onlyOwner {
        _pause();
    }
    
    /**
     * @notice Unpause contract
     */
    function unpause() external onlyOwner {
        _unpause();
    }
    
    
    /**
     * @notice Withdraw contract balance
     */
    function withdraw() external onlyOwner {
        uint256 balance = address(this).balance;
        require(balance > 0, "No funds to withdraw");
        
        (bool success, ) = payable(owner()).call{value: balance}("");
        require(success, "Withdrawal failed");
    }
    
    // ============ ERC721A OVERRIDES ============
    
    /**
     * @notice Starting token ID (ERC721A override)
     */
    function _startTokenId() internal pure override returns (uint256) {
        return 1; // Start from token ID 1 instead of 0
    }
    
    
    /**
     * @notice Hook called before token transfers (includes minting)
     */
    function _beforeTokenTransfers(
        address from,
        address to,
        uint256 startTokenId,
        uint256 quantity
    ) internal override whenNotPaused {
        super._beforeTokenTransfers(from, to, startTokenId, quantity);
    }
    
    
    // ============ UTILITY FUNCTIONS ============
    
    /**
     * @notice Convert uint256 to string
     */
    function _toString(uint256 value) internal pure returns (string memory) {
        if (value == 0) {
            return "0";
        }
        uint256 temp = value;
        uint256 digits;
        while (temp != 0) {
            digits++;
            temp /= 10;
        }
        bytes memory buffer = new bytes(digits);
        while (value != 0) {
            digits -= 1;
            buffer[digits] = bytes1(uint8(48 + uint256(value % 10)));
            value /= 10;
        }
        return string(buffer);
    }
    
    // ============ INTERFACE SUPPORT ============
    
    /**
     * @notice Check interface support
     */
    function supportsInterface(bytes4 interfaceId)
        public
        view
        override(ERC721A, IERC2981)
        returns (bool)
    {
        return interfaceId == type(IERC2981).interfaceId ||
               super.supportsInterface(interfaceId);
    }
}