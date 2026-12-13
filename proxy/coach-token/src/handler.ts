import { verifyAssertion } from "./assert";
import { verifyAttestation } from "./attest";
import { fromBase64, toBase64Url } from "./bytes";
import { COUNTER_NAME, type Counter } from "./counter";
import { type Certificate, parseCertificate, parsePem } from "./der";
import { signToken, verifyToken } from "./token";

export interface Env {
  APP_ID: string;
  ALLOW_DEVELOP_AAGUID: string;
  GATEWAY_URL: string;
  BYOK_ALIAS: string;
  TOKEN_TTL_SECONDS: string;
  DEVICE_HOURLY_LIMIT: string;
  MONTHLY_REQUEST_CAP: string;
  GATEWAY_TOKEN: string;
  TOKEN_SECRET: string;
  ATTEST: KVNamespace;
  COUNTER: DurableObjectNamespace<Counter>;
}

interface RegisteredKey {
  publicKeyJwk: JsonWebKey;
  counter: number;
}

const CHALLENGE_TTL_SECONDS = 300;
const challengeKey = (challenge: string) => `challenge:${challenge}`;
const registeredKey = (keyId: string) => `key:${keyId}`;

function json(status: number, body: unknown, headers: Record<string, string> = {}): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json", ...headers },
  });
}

const error = (status: number, message: string, headers?: Record<string, string>) =>
  json(status, { error: message }, headers);

interface Config {
  appId: string;
  allowDevelopAaguid: boolean;
  gatewayUrl: string;
  byokAlias: string;
  tokenTtlSeconds: number;
  deviceHourlyLimit: number;
  monthlyRequestCap: number;
  gatewayToken: string;
  tokenSecret: string;
}

function positiveInt(value: string | undefined): number | null {
  const n = Number(value);
  return Number.isInteger(n) && n > 0 ? n : null;
}

function readConfig(env: Env): Config | null {
  const tokenTtlSeconds = positiveInt(env.TOKEN_TTL_SECONDS);
  const deviceHourlyLimit = positiveInt(env.DEVICE_HOURLY_LIMIT);
  const monthlyRequestCap = positiveInt(env.MONTHLY_REQUEST_CAP);
  if (!env.APP_ID || !env.GATEWAY_URL || !env.BYOK_ALIAS || !env.GATEWAY_TOKEN || !env.TOKEN_SECRET) return null;
  if (tokenTtlSeconds === null || deviceHourlyLimit === null || monthlyRequestCap === null) return null;
  return {
    appId: env.APP_ID,
    allowDevelopAaguid: env.ALLOW_DEVELOP_AAGUID === "true",
    gatewayUrl: env.GATEWAY_URL.replace(/\/+$/, ""),
    byokAlias: env.BYOK_ALIAS,
    tokenTtlSeconds,
    deviceHourlyLimit,
    monthlyRequestCap,
    gatewayToken: env.GATEWAY_TOKEN,
    tokenSecret: env.TOKEN_SECRET,
  };
}

async function readJsonObject(request: Request): Promise<Record<string, unknown> | null> {
  try {
    const body: unknown = await request.json();
    return typeof body === "object" && body !== null && !Array.isArray(body) ? (body as Record<string, unknown>) : null;
  } catch {
    return null;
  }
}

/** Decodes a base64 key identifier to its canonical base64url form; null unless it is 32 bytes. */
function canonicalKeyId(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const bytes = fromBase64(value);
  return bytes && bytes.length === 32 ? toBase64Url(bytes) : null;
}

function nonEmptyBase64(value: unknown): Uint8Array | null {
  if (typeof value !== "string" || value.length === 0) return null;
  const bytes = fromBase64(value);
  return bytes && bytes.length > 0 ? bytes : null;
}

/** Deletes the challenge and reports whether it was outstanding. */
async function consumeChallenge(env: Env, challenge: string): Promise<boolean> {
  const key = challengeKey(challenge);
  const found = await env.ATTEST.get(key);
  if (found === null) return false;
  await env.ATTEST.delete(key);
  return true;
}

async function handleChallenge(env: Env): Promise<Response> {
  const challenge = toBase64Url(crypto.getRandomValues(new Uint8Array(32)));
  await env.ATTEST.put(challengeKey(challenge), "1", { expirationTtl: CHALLENGE_TTL_SECONDS });
  return json(200, { challenge });
}

async function handleAttest(request: Request, env: Env, config: Config, trustRoot: Certificate): Promise<Response> {
  const body = await readJsonObject(request);
  if (!body) return error(400, "body must be a JSON object");
  const keyId = canonicalKeyId(body.keyId);
  const attestation = nonEmptyBase64(body.attestation);
  const challenge = body.challenge;
  if (!keyId || !attestation || typeof challenge !== "string" || challenge.length === 0) {
    return error(400, "keyId, attestation and challenge are required base64 strings");
  }
  if (!(await consumeChallenge(env, challenge))) return error(401, "unknown or used challenge");

  const result = await verifyAttestation({
    keyId: fromBase64(keyId)!,
    attestation,
    challenge,
    appId: config.appId,
    allowDevelopAaguid: config.allowDevelopAaguid,
    trustRoot,
    now: new Date(),
  });
  if (!result.ok) return error(401, "attestation rejected");

  const record: RegisteredKey = { publicKeyJwk: result.publicKeyJwk, counter: 0 };
  await env.ATTEST.put(registeredKey(keyId), JSON.stringify(record));
  return json(200, { registered: true });
}

async function handleToken(request: Request, env: Env, config: Config): Promise<Response> {
  const body = await readJsonObject(request);
  if (!body) return error(400, "body must be a JSON object");
  if (body.assertion === undefined || body.assertion === null || body.assertion === "") {
    return error(401, "assertion required");
  }
  const keyId = canonicalKeyId(body.keyId);
  const assertion = nonEmptyBase64(body.assertion);
  const challenge = body.challenge;
  if (!keyId || !assertion || typeof challenge !== "string" || challenge.length === 0) {
    return error(400, "keyId, assertion and challenge are required base64 strings");
  }
  if (!(await consumeChallenge(env, challenge))) return error(401, "unknown or used challenge");

  const stored = await env.ATTEST.get<RegisteredKey>(registeredKey(keyId), "json");
  if (!stored) return error(401, "key not registered");

  const result = await verifyAssertion({
    assertion,
    challenge,
    appId: config.appId,
    publicKeyJwk: stored.publicKeyJwk,
    storedCounter: stored.counter,
  });
  if (!result.ok) return error(401, "assertion rejected");

  const updated: RegisteredKey = { publicKeyJwk: stored.publicKeyJwk, counter: result.counter };
  await env.ATTEST.put(registeredKey(keyId), JSON.stringify(updated));

  const expiresAt = Math.floor(Date.now() / 1000) + config.tokenTtlSeconds;
  const token = await signToken(config.tokenSecret, { keyId, exp: expiresAt });
  return json(200, { token, expiresAt });
}

async function handleMessages(request: Request, env: Env, config: Config): Promise<Response> {
  const auth = request.headers.get("authorization") ?? "";
  const match = auth.match(/^Bearer\s+(\S+)$/i);
  if (!match) return error(401, "bearer token required");
  const claims = await verifyToken(config.tokenSecret, match[1], Math.floor(Date.now() / 1000));
  if (!claims) return error(401, "invalid or expired token");

  const counter = env.COUNTER.get(env.COUNTER.idFromName(COUNTER_NAME));
  const usage = await counter.consume(claims.keyId, config.deviceHourlyLimit, config.monthlyRequestCap, Date.now());
  if (!usage.ok) {
    const message = usage.scope === "device" ? "hourly request limit reached" : "monthly request cap reached";
    return error(429, message, { "retry-after": String(usage.retryAfterSeconds) });
  }

  const headers = new Headers({
    "cf-aig-authorization": `Bearer ${config.gatewayToken}`,
    "cf-aig-byok-alias": config.byokAlias,
    "content-type": request.headers.get("content-type") ?? "application/json",
  });
  const version = request.headers.get("anthropic-version");
  if (version) headers.set("anthropic-version", version);

  let upstream: Response;
  try {
    upstream = await fetch(`${config.gatewayUrl}/v1/messages`, { method: "POST", headers, body: request.body });
  } catch {
    return error(502, "gateway unreachable");
  }
  return new Response(upstream.body, { status: upstream.status, statusText: upstream.statusText, headers: upstream.headers });
}

export function createHandler(trustRootPem: string): (request: Request, env: Env) => Promise<Response> {
  let trustRoot: Certificate | null = null;

  return async (request, env) => {
    const { pathname } = new URL(request.url);
    const routes = ["/v1/challenge", "/v1/attest", "/v1/token", "/v1/messages"];
    if (!routes.includes(pathname)) return error(404, "not found");
    if (request.method !== "POST") return error(405, "method not allowed", { allow: "POST" });

    const config = readConfig(env);
    if (!config) return error(500, "server misconfigured");

    try {
      switch (pathname) {
        case "/v1/challenge":
          return await handleChallenge(env);
        case "/v1/attest":
          trustRoot ??= parseCertificate(parsePem(trustRootPem));
          return await handleAttest(request, env, config, trustRoot);
        case "/v1/token":
          return await handleToken(request, env, config);
        default:
          return await handleMessages(request, env, config);
      }
    } catch {
      return error(500, "internal error");
    }
  };
}
