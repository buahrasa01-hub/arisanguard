#!/usr/bin/env bash
# Deploy ArisanGuard to Aevum Testnet (chain 44005). Needs a funded TEST wallet key in $DEPLOYER_KEY.
set -euo pipefail
RPC=https://rpc-test.qday.info
TUSD8=0x456569838f1d43009A91ebA4263147Afd7233483
forge build
forge create contracts/src/ArisanGuard.sol:ArisanGuard \
  --rpc-url "$RPC" --private-key "$DEPLOYER_KEY" --legacy --broadcast \
  --constructor-args "$TUSD8"
