# ArisanGuard — rotating savings circles in tUSD8 on Aevum

**Aevum Builder Challenge #1** · Track: Crowdfunding / Decentralized Payments / Confirmation of Payee

Arisan is Indonesia's rotating savings circle (ROSCA): a group of friends each pays a fixed
amount every round, and one member takes the whole pot, rotating until everyone has had a turn.
It runs on trust and a group chat — and breaks when someone skips a payment.

ArisanGuard puts the pot in escrow on **Aevum Testnet**, settled in **tUSD8**:

- **Create** a circle: contribution per round, 3–20 members, round length.
- **Join** by locking a security deposit equal to one contribution.
- **Contribute** each round; when everyone has paid (or the deadline passes) anyone can
  **release the pot** to that round's rotating recipient.
- **Skip protection:** a missing share is covered from the skipper's deposit, so the
  recipient always receives the full pot. Remaining deposits are claimable at the end.
- **Confirmation of payee:** members register a human name on-chain; the UI shows
  "Sari — Warung Kopi ← next pot" instead of a bare address.
- Organizer can cancel before the circle fills; all deposits refundable.

## Architecture

```
web/index.html (static, ethers v6) ──► Aevum RPC https://rpc-test.qday.info (chain 44005)
                                        ├─ ArisanGuard.sol  (escrow, rotation, deposits)
                                        └─ tUSD8 0x456569838f1d43009A91ebA4263147Afd7233483 (6 dp)
```

One contract, no admin keys, no upgradeability, reentrancy-guarded, Shanghai EVM.
The contract never holds funds beyond deposits + the current round's contributions.

## Run it

```bash
forge test                                   # 6 unit tests (mock tUSD8)
forge test --fork-url https://rpc-test.qday.info --match-contract ForkTest   # real tUSD8 rotation on a fork
DEPLOYER_KEY=<test-wallet-key> ./scripts/deploy.sh   # deploy to Aevum Testnet
python3 -m http.server -d web 8080           # serve the demo (set GUARD address in web/index.html)
```

Get test tokens from https://faucet.qday.info (tQDAY for gas, tUSD8 to play).

## Safety & controls

- Deposit-before-trust: nobody can take a pot without collateral locked.
- Payout is permissionless after deadline — the organizer cannot hold the pot hostage.
- Double-payment, early payout, and non-member contribution all revert (tested).
- Test tokens only; no real funds. Built during the challenge window (16 Nov–11 Dec 2026).
- Dependencies: Foundry (tests), ethers v6 via CDN (frontend). No copied contract code.

## Deployment

- Contract: see `DEPLOYMENT.md` (address, tx hashes, explorer links).
- Live demo: see `DEPLOYMENT.md`.
