# BlindBid — sealed-bid second-price auctions on Gno.land

Bid in secret. Pay the second price.

BlindBid is a Gno realm that runs **sealed-bid Vickrey auctions** settled in
native coin (ugnot). Bids are committed as SHA-256 hashes with a
fully-collateralising deposit, revealed after the commit window closes, and
settled at the second-highest bid — so bidding your true value is the
dominant strategy, and nobody can snipe or react to anyone else's bid.

## Why this exists

Open auctions leak information: every bid is public, so rational bidders
wait, watch, and snipe at the deadline. Sealed bidding fixes that, but
on-chain it needs three mechanisms working together:

1. **Commit–reveal** so amounts stay hidden until bidding is over.
2. **Full collateral** so settlement cannot fail for non-payment. The fixed
   deposit is also the maximum bid; the winner's price is taken from the
   deposit and the difference is credited back.
3. **Forfeiture for non-reveal** so a bidder cannot commit, watch everyone
   else reveal, and walk away from a losing position for free. Unrevealed
   (or invalidly revealed) deposits go to the seller.

BlindBid implements all three in one small, auditable realm.

## How an auction runs

| Phase | Who | What |
|---|---|---|
| Create | seller | `CreateAuction(title, description, reserveUgnot, depositUgnot, commitSecs, revealSecs)` |
| Commit | bidders | `CommitBid(id, commitment)` sending exactly the deposit |
| Reveal | bidders | `RevealBid(id, amountUgnot, salt)` |
| Settle | anyone | `Settle(id)` after the reveal window; books all payouts as credits |
| Withdraw | everyone owed | `Withdraw(id)` pull-payment of your credit |

Commitment format (compute it with any SHA-256 tool):

```
sha256("<yourAddress>:<amountUgnot>:<salt>")   →  lowercase hex
```

Rules worth knowing:

- One bid per address; the seller cannot bid on their own auction.
- Bids above the deposit cap are invalid and forfeit the deposit, exactly
  like never revealing. Bids below the reserve are valid reveals (deposit
  refunded) but cannot win.
- Ties go to the earliest reveal; the winner then pays the tied amount.
- A single bidder above reserve pays the reserve.
- Cancellation is only possible before the first bid is committed. Once a
  deposit is escrowed, the auction runs under the published rules.
- The realm settles **payment only**. Delivery of the item is the seller's
  obligation; the settled record (winner, price, timestamps) is public and
  permanent, which is what makes non-delivery visible.

## Try it

The realm renders its own UI in gnoweb: auction list at the realm root,
one page per auction (`<realm>:<id>`), including phase, deadlines, sealed
commitments, and — after reveal — the opened bids.

- Testnet (Onyx): _link added at deployment_
- Mainnet: _link added at deployment_

### Run the tests

Requires the Gno toolchain (`gno` from [gnolang/gno](https://github.com/gnolang/gno)):

```bash
cd realm
gno test . -v
```

13 tests cover the Vickrey price, reserve handling, ties, forfeiture,
invalid reveals, phase guards, cancellation rules, commitment binding,
and render output (including that sealed amounts do not leak pre-reveal).

### Scripted demo

`demo/run-demo.sh` drives a full auction against a local `gnodev` chain —
create, three sealed bids, reveals, settle, withdrawals — and prints every
step. Its captured output is committed under `evidence/` so the run can be
checked without trusting this README.

## Design notes

- **Pull payments.** `Settle` never loops over payouts; it books credits
  and each party withdraws. Settlement gas stays predictable and one
  broken receiver cannot block everyone else.
- **Bounded settle.** At most 256 bids per auction, so the settle loop has
  a hard gas ceiling.
- **User-call only deposits.** `CommitBid` rejects non-EOA callers:
  `OriginSend` only describes coins that actually landed at the realm for
  a direct user call, and accepting relayed calls would let a phantom
  deposit be paid out of other bidders' escrow.
- **No admin keys.** There is no owner, pause switch, or upgrade path in
  the realm. The rules above are the rules forever for a deployed path.

## Limitations (honest list)

- The deposit caps the bid, and the cap is public. Very high-value items
  need a correspondingly large deposit.
- Item delivery is off-chain and trust-based (see above). This realm is
  the payment/auction layer, not an escrow for physical goods.
- Salt management is the bidder's problem: lose the salt, lose the deposit.
  The commitment binds address + amount + salt, so a copied commitment is
  useless to anyone else — but the amount range is public (at most the
  deposit), so the salt must be long and random (16+ characters), or the
  bid can be brute-forced from the commitment before reveal.

## License

MIT.
