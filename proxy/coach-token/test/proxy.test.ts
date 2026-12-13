import { env, reset } from "cloudflare:test";
import { afterEach, beforeAll, describe, expect, it, vi } from "vitest";
import { createHandler, type Env } from "../src/handler";
import { signToken } from "../src/token";
import {
  AAGUID_DEVELOP,
  buildAssertion,
  buildAttestation,
  createDevice,
  createTestCa,
  type Device,
  type TestCa,
} from "./helpers";

const BASE = "https://proxy.test";
let ca: TestCa;
let handle: (request: Request, env: Env) => Promise<Response>;

beforeAll(async () => {
  ca = await createTestCa();
  handle = createHandler(ca.rootPem);
});

afterEach(async () => {
  vi.restoreAllMocks();
  await reset();
});

function post(path: string, body?: unknown, headers: Record<string, string> = {}): Request {
  return new Request(`${BASE}${path}`, {
    method: "POST",
    headers: { "content-type": "application/json", ...headers },
    body: body === undefined ? undefined : typeof body === "string" ? body : JSON.stringify(body),
  });
}

async function call(request: Request, overrides: Partial<Env> = {}) {
  const response = await handle(request, { ...env, ...overrides });
  return { response, body: (await response.clone().json().catch(() => null)) as Record<string, unknown> | null };
}

async function challenge(): Promise<string> {
  const { response, body } = await call(post("/v1/challenge"));
  expect(response.status).toBe(200);
  return body!.challenge as string;
}

async function register(device: Device, overrides: Partial<Env> = {}): Promise<Response> {
  const c = await challenge();
  const attestation = await buildAttestation(ca, device, c);
  return (await call(post("/v1/attest", { keyId: device.keyId, attestation, challenge: c }), overrides)).response;
}

async function requestToken(device: Device, counter: number) {
  const c = await challenge();
  const assertion = await buildAssertion(device, c, counter);
  return call(post("/v1/token", { keyId: device.keyId, assertion, challenge: c }));
}

describe("challenge", () => {
  it("issues 32 random bytes as base64url", async () => {
    const a = await challenge();
    const b = await challenge();
    expect(a).toMatch(/^[A-Za-z0-9_-]{43}$/);
    expect(a).not.toBe(b);
  });
});

describe("attest", () => {
  it("registers a key from a valid attestation", async () => {
    const device = await createDevice();
    const response = await register(device);
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({ registered: true });
  });

  it("rejects a reused challenge", async () => {
    const device = await createDevice();
    const c = await challenge();
    const attestation = await buildAttestation(ca, device, c);
    const first = await call(post("/v1/attest", { keyId: device.keyId, attestation, challenge: c }));
    expect(first.response.status).toBe(200);
    const second = await call(post("/v1/attest", { keyId: device.keyId, attestation, challenge: c }));
    expect([400, 401]).toContain(second.response.status);
    expect(second.body).toHaveProperty("error");
  });

  it("consumes the challenge when verification fails", async () => {
    const device = await createDevice();
    const c = await challenge();
    const bad = await buildAttestation(ca, device, c, { appId: "OTHER.app" });
    expect((await call(post("/v1/attest", { keyId: device.keyId, attestation: bad, challenge: c }))).response.status).toBe(401);
    const good = await buildAttestation(ca, device, c);
    expect((await call(post("/v1/attest", { keyId: device.keyId, attestation: good, challenge: c }))).response.status).toBe(401);
  });

  it("rejects a chain from another root", async () => {
    const other = await createTestCa("Other Root");
    const device = await createDevice();
    const c = await challenge();
    const attestation = await buildAttestation(other, device, c);
    const { response, body } = await call(post("/v1/attest", { keyId: device.keyId, attestation, challenge: c }));
    expect(response.status).toBe(401);
    expect(body).toEqual({ error: "attestation rejected" });
  });

  it.each([
    ["nonce for another challenge", { nonceChallenge: "something-else" }],
    ["wrong app id", { appId: "A2Z2RXR65P.com.other.app" }],
    ["non-zero counter", { counter: 1 }],
    ["credential id differs from key id", { credentialId: new Uint8Array(32).fill(7) }],
  ])("rejects %s", async (_label, options) => {
    const device = await createDevice();
    const c = await challenge();
    const attestation = await buildAttestation(ca, device, c, options);
    const { response } = await call(post("/v1/attest", { keyId: device.keyId, attestation, challenge: c }));
    expect(response.status).toBe(401);
  });

  it("rejects a key id that is not the hash of the certified key", async () => {
    const device = await createDevice();
    const other = await createDevice();
    const c = await challenge();
    const attestation = await buildAttestation(ca, device, c, { credentialId: other.keyIdBytes });
    const { response } = await call(post("/v1/attest", { keyId: other.keyId, attestation, challenge: c }));
    expect(response.status).toBe(401);
  });

  it("accepts the develop aaguid only when allowed", async () => {
    const device = await createDevice();
    const c1 = await challenge();
    const dev1 = await buildAttestation(ca, device, c1, { aaguid: AAGUID_DEVELOP });
    const denied = await call(post("/v1/attest", { keyId: device.keyId, attestation: dev1, challenge: c1 }));
    expect(denied.response.status).toBe(401);

    const c2 = await challenge();
    const dev2 = await buildAttestation(ca, device, c2, { aaguid: AAGUID_DEVELOP });
    const allowed = await call(post("/v1/attest", { keyId: device.keyId, attestation: dev2, challenge: c2 }), {
      ALLOW_DEVELOP_AAGUID: "true",
    });
    expect(allowed.response.status).toBe(200);
  });

  it.each([
    ["malformed JSON", "{"],
    ["missing keyId", { attestation: "AAAA", challenge: "abc" }],
    ["keyId of the wrong length", { keyId: "AAAA", attestation: "AAAA", challenge: "abc" }],
    ["missing challenge", { keyId: btoa("x".repeat(32)), attestation: "AAAA" }],
  ])("returns 400 for %s", async (_label, body) => {
    const { response, body: json } = await call(post("/v1/attest", body));
    expect(response.status).toBe(400);
    expect(json).toHaveProperty("error");
  });
});

describe("token", () => {
  it("returns 401 when the assertion is missing", async () => {
    const device = await createDevice();
    const c = await challenge();
    const { response, body } = await call(post("/v1/token", { keyId: device.keyId, challenge: c }));
    expect(response.status).toBe(401);
    expect(body).toHaveProperty("error");
  });

  it("returns 401 for an empty body", async () => {
    expect((await call(post("/v1/token", {}))).response.status).toBe(401);
  });

  it("issues a token for a signed assertion from a registered key", async () => {
    const device = await createDevice();
    expect((await register(device)).status).toBe(200);
    const before = Math.floor(Date.now() / 1000);
    const { response, body } = await requestToken(device, 1);
    expect(response.status).toBe(200);
    expect(typeof body!.token).toBe("string");
    expect(body!.expiresAt).toBeGreaterThanOrEqual(before + 3600);
    expect(body!.expiresAt).toBeLessThanOrEqual(Math.floor(Date.now() / 1000) + 3600);
  });

  it("rejects a replayed counter", async () => {
    const device = await createDevice();
    await register(device);
    expect((await requestToken(device, 1)).response.status).toBe(200);
    expect((await requestToken(device, 1)).response.status).toBe(401);
    expect((await requestToken(device, 2)).response.status).toBe(200);
  });

  it("rejects a reused challenge", async () => {
    const device = await createDevice();
    await register(device);
    const c = await challenge();
    const first = await call(post("/v1/token", { keyId: device.keyId, assertion: await buildAssertion(device, c, 1), challenge: c }));
    expect(first.response.status).toBe(200);
    const second = await call(post("/v1/token", { keyId: device.keyId, assertion: await buildAssertion(device, c, 2), challenge: c }));
    expect([400, 401]).toContain(second.response.status);
  });

  it("rejects a signature from another key", async () => {
    const device = await createDevice();
    const impostor = await createDevice();
    await register(device);
    const c = await challenge();
    const assertion = await buildAssertion(device, c, 1, { signingKey: impostor.keys.privateKey });
    const { response } = await call(post("/v1/token", { keyId: device.keyId, assertion, challenge: c }));
    expect(response.status).toBe(401);
  });

  it("rejects an assertion for another app id", async () => {
    const device = await createDevice();
    await register(device);
    const c = await challenge();
    const assertion = await buildAssertion(device, c, 1, { appId: "A2Z2RXR65P.com.other.app" });
    expect((await call(post("/v1/token", { keyId: device.keyId, assertion, challenge: c }))).response.status).toBe(401);
  });

  it("rejects an unregistered key", async () => {
    const device = await createDevice();
    const { response } = await requestToken(device, 1);
    expect(response.status).toBe(401);
  });

  it("returns 400 for malformed input", async () => {
    expect((await call(post("/v1/token", "not json"))).response.status).toBe(400);
    expect((await call(post("/v1/token", { assertion: "AAAA", challenge: "abc" }))).response.status).toBe(400);
  });
});

describe("messages", () => {
  const upstreamBody = 'event: message_start\ndata: {"type":"message_start"}\n\n';

  function mockUpstream() {
    return vi.spyOn(globalThis, "fetch").mockImplementation(async () =>
      new Response(upstreamBody, { status: 200, headers: { "content-type": "text/event-stream" } }),
    );
  }

  async function tokenFor(keyId: string, exp = Math.floor(Date.now() / 1000) + 600) {
    return signToken(env.TOKEN_SECRET, { keyId, exp });
  }

  function message(token: string) {
    return post("/v1/messages", { model: "claude-haiku-4-5", stream: true, messages: [] }, {
      authorization: `Bearer ${token}`,
      "anthropic-version": "2023-06-01",
    });
  }

  it("rejects a missing token", async () => {
    const fetchSpy = mockUpstream();
    expect((await call(post("/v1/messages", {}))).response.status).toBe(401);
    expect(fetchSpy).not.toHaveBeenCalled();
  });

  it("rejects an expired token", async () => {
    const fetchSpy = mockUpstream();
    const token = await tokenFor("device-a", Math.floor(Date.now() / 1000) - 1);
    const { response, body } = await call(message(token));
    expect(response.status).toBe(401);
    expect(body).toHaveProperty("error");
    expect(fetchSpy).not.toHaveBeenCalled();
  });

  it("rejects a token signed with another secret", async () => {
    mockUpstream();
    const token = await signToken("not-the-secret", { keyId: "device-a", exp: Math.floor(Date.now() / 1000) + 600 });
    expect((await call(message(token))).response.status).toBe(401);
  });

  it("forwards with the gateway headers and streams the reply back", async () => {
    const fetchSpy = mockUpstream();
    const token = await tokenFor("device-a");
    const response = await handle(message(token), env);
    expect(response.status).toBe(200);
    expect(response.headers.get("content-type")).toBe("text/event-stream");
    expect(await response.text()).toBe(upstreamBody);

    expect(fetchSpy).toHaveBeenCalledTimes(1);
    const [url, init] = fetchSpy.mock.calls[0] as [string, RequestInit];
    expect(url).toBe(`${env.GATEWAY_URL}/v1/messages`);
    const headers = new Headers(init.headers);
    expect(headers.get("cf-aig-authorization")).toBe(`Bearer ${env.GATEWAY_TOKEN}`);
    expect(headers.get("cf-aig-byok-alias")).toBe(env.BYOK_ALIAS);
    expect(headers.get("anthropic-version")).toBe("2023-06-01");
    expect(headers.get("content-type")).toBe("application/json");
    expect(headers.has("authorization")).toBe(false);
    for (const [, value] of headers) expect(value).not.toContain(token);
    const forwarded = await new Response(init.body).json();
    expect(forwarded).toEqual({ model: "claude-haiku-4-5", stream: true, messages: [] });
  });

  it("returns 429 past the per-device hourly limit", async () => {
    const fetchSpy = mockUpstream();
    const overrides = { DEVICE_HOURLY_LIMIT: "2" };
    const a = await tokenFor("device-a");
    const b = await tokenFor("device-b");
    expect((await call(message(a), overrides)).response.status).toBe(200);
    expect((await call(message(a), overrides)).response.status).toBe(200);
    const { response, body } = await call(message(a), overrides);
    expect(response.status).toBe(429);
    expect(body).toEqual({ error: "hourly request limit reached" });
    const retryAfter = Number(response.headers.get("retry-after"));
    expect(retryAfter).toBeGreaterThan(0);
    expect(retryAfter).toBeLessThanOrEqual(3600);
    expect((await call(message(b), overrides)).response.status).toBe(200);
    expect(fetchSpy).toHaveBeenCalledTimes(3);
  });

  it("returns 429 past the monthly cap across devices", async () => {
    const fetchSpy = mockUpstream();
    const overrides = { MONTHLY_REQUEST_CAP: "3" };
    for (const id of ["device-a", "device-b", "device-c"]) {
      expect((await call(message(await tokenFor(id)), overrides)).response.status).toBe(200);
    }
    const { response, body } = await call(message(await tokenFor("device-d")), overrides);
    expect(response.status).toBe(429);
    expect(body).toEqual({ error: "monthly request cap reached" });
    const retryAfter = Number(response.headers.get("retry-after"));
    expect(retryAfter).toBeGreaterThan(0);
    expect(retryAfter).toBeLessThanOrEqual(31 * 86400);
    expect(fetchSpy).toHaveBeenCalledTimes(3);
  });

  it("runs the whole flow from attestation to a forwarded message", async () => {
    const fetchSpy = mockUpstream();
    const device = await createDevice();
    expect((await register(device)).status).toBe(200);
    const { body } = await requestToken(device, 1);
    const response = await handle(message(body!.token as string), env);
    expect(response.status).toBe(200);
    expect(fetchSpy).toHaveBeenCalledTimes(1);
  });
});

describe("routing and secrets", () => {
  it("returns JSON 404 and 405", async () => {
    expect((await call(post("/nope"))).response.status).toBe(404);
    const get = await call(new Request(`${BASE}/v1/token`));
    expect(get.response.status).toBe(405);
    expect(get.body).toHaveProperty("error");
  });

  it("never echoes secrets in error bodies", async () => {
    const responses = [
      await handle(post("/v1/token", {}), env),
      await handle(post("/v1/attest", "{"), env),
      await handle(post("/v1/messages", {}, { authorization: "Bearer junk" }), env),
    ];
    for (const r of responses) {
      const text = await r.text();
      expect(text).not.toContain(env.GATEWAY_TOKEN);
      expect(text).not.toContain(env.TOKEN_SECRET);
    }
  });

  it("returns 500 without leaking when a secret is missing", async () => {
    const { response, body } = await call(post("/v1/challenge"), { TOKEN_SECRET: "" });
    expect(response.status).toBe(500);
    expect(body).toEqual({ error: "server misconfigured" });
  });
});
