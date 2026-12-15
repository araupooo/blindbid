# Evidence

Committed run traces live here so reviewers can check observed behaviour
without trusting the README:

- `test-output.txt` — full `gno test . -v` output for `realm/`
- `demo-output.txt` — full `demo/run-demo.sh` log against a local chain
- `testnet-txs.txt` — testnet deployment + demo auction transaction hashes
- `mainnet-txs.txt` — mainnet deployment transaction hash (after GNOT batch)

Each file is the unedited stdout of the command named in its first line,
with full SHA-256 digests of the realm sources it ran against.
