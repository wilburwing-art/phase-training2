// App Attest assertion check, following Apple's "Validating apps that connect
// to your server" (assertion steps 1 to 5).

import { concat, equal, sha256, utf8 } from "./bytes";
import { asMap, bytesField, decodeCbor } from "./cbor";
import { derSignatureToRaw } from "./der";
import { parseAuthenticatorData } from "./attest";

export interface AssertionInput {
  assertion: Uint8Array;
  challenge: string;
  appId: string;
  publicKeyJwk: JsonWebKey;
  storedCounter: number;
}

export type AssertionResult = { ok: true; counter: number } | { ok: false; reason: string };

export async function verifyAssertion(input: AssertionInput): Promise<AssertionResult> {
  try {
    return await check(input);
  } catch {
    return { ok: false, reason: "malformed assertion" };
  }
}

async function check(input: AssertionInput): Promise<AssertionResult> {
  const fail = (reason: string): AssertionResult => ({ ok: false, reason });

  const object = asMap(decodeCbor(input.assertion));
  if (!object) return fail("assertion is not a map");
  const signature = bytesField(object, "signature");
  const authenticatorData = bytesField(object, "authenticatorData");
  if (!signature || !authenticatorData) return fail("missing fields");

  // Steps 1 to 3: the key signed nonce = SHA256(authenticatorData ‖ SHA256(challenge)).
  const clientDataHash = await sha256(utf8(input.challenge));
  const nonce = await sha256(concat(authenticatorData, clientDataHash));
  const key = await crypto.subtle.importKey(
    "jwk",
    input.publicKeyJwk,
    { name: "ECDSA", namedCurve: "P-256" },
    false,
    ["verify"],
  );
  const valid = await crypto.subtle.verify(
    { name: "ECDSA", hash: "SHA-256" },
    key,
    derSignatureToRaw(signature, 32),
    nonce,
  );
  if (!valid) return fail("bad signature");

  // Steps 4 and 5: app id and a strictly increasing counter.
  const parsed = parseAuthenticatorData(authenticatorData, false);
  if (!parsed) return fail("authenticator data too short");
  if (!equal(parsed.rpIdHash, await sha256(utf8(input.appId)))) return fail("app id mismatch");
  if (parsed.counter <= input.storedCounter) return fail("counter did not increase");
  return { ok: true, counter: parsed.counter };
}
