# coach-token

Cloudflare Worker that sits between the app and the AI gateway. The gateway token lives only here, as a Worker secret. Each app install proves itself with App Attest and gets a short-lived device token, and every coach request is counted against a per-device hourly limit and a global monthly cap.

## Endpoints

All endpoints take `POST`. Every failure returns JSON `{"error": "..."}`.

| Path | Body | Success | Failures |
|---|---|---|---|
| `/v1/challenge` | none | `{"challenge"}`: 32 random bytes, base64url, single use, 300 s TTL | |
| `/v1/attest` | `{"keyId", "attestation", "challenge"}` | `{"registered": true}` | 400 malformed or missing input, 401 unknown or used challenge, 401 attestation rejected |
| `/v1/token` | `{"keyId", "assertion", "challenge"}` | `{"token", "expiresAt"}` (`expiresAt` in Unix seconds) | 401 missing assertion, 400 malformed input, 401 unknown or used challenge, unregistered key, bad signature, app id mismatch or counter not increasing |
| `/v1/messages` | Anthropic Messages body, header `Authorization: Bearer <token>` | upstream response streamed back as is | 401 missing, invalid or expired token, 429 with `retry-after` past either limit, 502 gateway unreachable |

Client rules (for the app side, backlog item 8.4):

- `keyId` is the App Attest key identifier, base64 (standard or URL-safe), 32 bytes once decoded.
- `attestation` and `assertion` are the raw App Attest objects, base64.
- The client data hash for both `attestKey` and `generateAssertion` is `SHA256(UTF-8 bytes of the challenge string exactly as returned by /v1/challenge)`.
- Every attest and token call needs a fresh challenge. A challenge is consumed on first use, pass or fail.
- `/v1/messages` forwards `content-type` and `anthropic-version` from the request. Send no gateway headers; the Worker adds `cf-aig-authorization` and `cf-aig-byok-alias`.

## Configuration

`wrangler.toml` vars: `APP_ID`, `ALLOW_DEVELOP_AAGUID` (`"true"` accepts the `appattestdevelop` environment), `GATEWAY_URL`, `BYOK_ALIAS`, `TOKEN_TTL_SECONDS`, `DEVICE_HOURLY_LIMIT`, `MONTHLY_REQUEST_CAP`.

Secrets: `GATEWAY_TOKEN` (the AI gateway token) and `TOKEN_SECRET` (HMAC key for device tokens, at least 32 random bytes). The Worker answers 500 `server misconfigured` on every endpoint until both are set.

Bindings: KV `ATTEST` holds challenges and registered keys. Durable Object `Counter` (binding `COUNTER`, one instance named `global`) holds the per-device hourly windows and the monthly count. Windows are fixed UTC hours and UTC calendar months.

## Local run

```sh
npm ci
printf 'TOKEN_SECRET=local-dev-only\nGATEWAY_TOKEN=local-dev-only\n' > .dev.vars
npx wrangler dev --local
curl -s -w ' %{http_code}\n' -X POST localhost:8787/v1/token -d '{}'
# {"error":"assertion required"} 401
```

Without `.dev.vars` (or `--var TOKEN_SECRET:... --var GATEWAY_TOKEN:...`) every endpoint returns 500. `.dev.vars` and `.wrangler/` are gitignored.

## Tests

```sh
npm test            # vitest in the workerd pool
npx tsc --noEmit
```

The tests build attestations from their own P-384 root and intermediate and a generated P-256 device key. `createHandler(trustRootPem)` takes the trust root, so production code always uses the embedded Apple App Attestation Root CA (`src/appleRoot.ts`) and tests pass their own. The upstream gateway is mocked by spying on `fetch`.

## Deploy

```sh
npx wrangler secret put GATEWAY_TOKEN
npx wrangler secret put TOKEN_SECRET
npx wrangler deploy
```

The `ATTEST` binding has no namespace id in `wrangler.toml`; `wrangler deploy` provisions the namespace on first deploy and records it. To use an existing namespace, add its `id` under `[[kv_namespaces]]`.
