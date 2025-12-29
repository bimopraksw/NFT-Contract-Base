# Contract Verification Instructions for TestNFT

## Prerequisites

1. **BaseScan API Key**
   - Go to https://basescan.org/myapikey
   - Create an account if needed
   - Generate a new API key
   - Add to your .env file: `BASESCAN_API_KEY=your_key_here`

2. **Deployed Contract**
   - Contract must be deployed to base-sepolia
   - Note the contract address from deployment output
   - Update DEPLOYED_CONTRACT_ADDRESS in .env

## Verification Steps

### Option 1: Using the Verification Script

```bash
# Set your contract address
export DEPLOYED_CONTRACT_ADDRESS=0x...

# Run verification
npx hardhat run scripts/verify.js --network base-sepolia
```

### Option 2: Using Hardhat Verify Command

```bash
npx hardhat verify --network base-sepolia \
  YOUR_CONTRACT_ADDRESS \
  "https://api.example.com/metadata/" \
  "ROYALTY_RECIPIENT_ADDRESS" \
  500
```

### Option 3: Manual Verification on BaseScan

1. Go to https://sepolia.basescan.org/address/YOUR_CONTRACT_ADDRESS#code
2. Click "Verify and Publish"
3. Select:
   - Compiler Type: Solidity (Single file)
   - Compiler Version: v0.8.20
   - License: MIT
4. Paste your flattened contract code
5. Enter constructor arguments (ABI-encoded)

## Troubleshooting

### "Already Verified"
Contract is already verified - no action needed.

### "Contract not found"
- Wait a few minutes after deployment
- Verify you're on the correct network
- Check the contract address is correct

### "Invalid API key"
- Verify BASESCAN_API_KEY in .env
- Ensure API key is for BaseScan (not Etherscan)

### "Constructor arguments mismatch"
- Ensure arguments match exactly what was used in deployment
- Check deployment logs or deployments/*.json for exact values

## Verification Status

After successful verification, your contract will show:
- ✓ Green checkmark on BaseScan
- Source code visible under "Contract" tab
- Read/Write contract functions available
- ABI automatically generated

View your verified contract at:
https://sepolia.basescan.org/address/YOUR_CONTRACT_ADDRESS#code
