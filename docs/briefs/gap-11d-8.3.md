# Brief: 11d 8.3 Coach token proxy, server side

Backlog item: `docs/PLAN-gap-backlog-2026-11d.md` 8.3. Owner said "do it" on 2026-12-13.
Context: Phase 0 #11 in the same doc; `PhaseTraining/Coach/CoachConfig.swift`, `CoachClient.swift:96-120` show what the app sends today.

## Problem

The app ships the AI gateway token in the binary (`CoachSecrets.gatewayToken`). Anyone who extracts it can spend the gateway's monthly cap and switch the coach off for every user. The Worker holds the real token and hands each genuine app install a short-lived token after an App Attest check.

## Files (all new, nothing outside this folder)

`proxy/coach-token/`: `package.json`, `package-lock.json`, `tsconfig.json`, `wrangler.toml`, `src/*.ts`, `test/*.ts`, `vitest.config.ts`, `README.md` (endpoints, secrets, deploy and local run commands; no attribution lines). Add `proxy/coach-token/node_modules/` and `.wrangler/` and `.dev.vars` to the root `.gitignore`.

No Swift, no `Project.yml`, no `xcodegen`. No simulator slot needed.

## Design (rule on anything left open conservatively and record it)

TypeScript Worker, Web Crypto only for signatures and hashes. A small CBOR decoder and a DER/X.509 parser are fine as deps (e.g. `cbor-x`, `@peculiar/x509` or `pkijs`) if they run in workerd; check that in the vitest pool.

Config (`wrangler.toml` vars): `APP_ID = "A2Z2RXR65P.com.phasetraining.app"`, `ALLOW_DEVELOP_AAGUID = "false"`, `GATEWAY_URL = "https://gateway.ai.cloudflare.com/v1/192ffcc4f56e84386ddc0875eab97826/phasetraining/anthropic"`, `BYOK_ALIAS = "phasetraining-anthropic"`, `TOKEN_TTL_SECONDS = "3600"`, `DEVICE_HOURLY_LIMIT = "30"`, `MONTHLY_REQUEST_CAP = "3000"`. Secrets: `GATEWAY_TOKEN`, `TOKEN_SECRET`. Bindings: KV `ATTEST` (challenges with 300 s TTL, registered keys), Durable Object `Counter` (per-device hourly window and the global monthly count; KV is eventually consistent so it does not count).

Endpoints:

1. `POST /v1/challenge` → `{challenge}`: 32 random bytes, base64url, stored single-use with 300 s TTL.
2. `POST /v1/attest` `{keyId, attestation, challenge}` (base64): verify per Apple's "Validating apps that connect to your server": fmt `apple-appattest`; x5c chain to the Apple App Attestation Root CA (PEM embedded in source; the trust root is injectable so tests can use their own CA); nonce = SHA256(authData ‖ SHA256(challenge)) equals the credCert extension `1.2.840.113635.100.8.2`; SHA256 of the credCert public key equals keyId; rpIdHash = SHA256(APP_ID); counter 0; aaguid `appattest` (or `appattestdevelop` only when `ALLOW_DEVELOP_AAGUID` is true); credentialId equals keyId. On pass store `{publicKeyJwk, counter: 0}` under keyId. Challenge consumed either way.
3. `POST /v1/token` `{keyId, assertion, challenge}`: keyId must be registered; decode `{signature, authenticatorData}`; ECDSA P-256 SHA-256 verify of `authenticatorData ‖ SHA256(challenge)` against the stored key (convert DER signature to raw r‖s); rpIdHash matches; counter strictly greater than stored, then store it. Return `{token, expiresAt}`: HMAC-SHA256 over `{keyId, exp}` with `TOKEN_SECRET`.
4. `POST /v1/messages` with `Authorization: Bearer <token>`: verify HMAC and expiry (401 otherwise); per-device hourly limit and global monthly cap through the Durable Object (429 with `retry-after` past either); forward the body to `GATEWAY_URL + /v1/messages` with `cf-aig-authorization: Bearer GATEWAY_TOKEN`, `cf-aig-byok-alias`, `anthropic-version` and `content-type` passed through; stream the response back untouched (the app uses streaming at `CoachClient.swift:186`).

Every failure path returns JSON `{error}` and never echoes secrets. Missing or malformed input is 400 on 1 to 3, missing assertion or bad signature is 401.

## Done

- `cd proxy/coach-token && npm test` passes, with vitest (`@cloudflare/vitest-pool-workers`) cases for: token request with no assertion → 401; attestation built from a test CA and a generated P-256 key → registered, then a signed assertion → token; replayed assertion (same counter) → 401; reused challenge → 400 or 401; expired token → 401; request past `DEVICE_HOURLY_LIMIT` → 429; past `MONTHLY_REQUEST_CAP` → 429; forward sends the gateway headers and not the device token (mock the upstream with `fetchMock`).
- `npx tsc --noEmit` clean.
- `npx wrangler dev --local` starts, and `curl -s -o /dev/null -w '%{http_code}' -X POST localhost:8787/v1/token -d '{}'` prints 400 or 401. Report the exact command and output.
- Do not deploy and do not run `wrangler login` or any command that reads Cloudflare credentials. The lead handles deploy.

Final report: files, test counts, rulings on anything left open, anything outside scope.
