// App Attest attestation check, following Apple's "Validating apps that connect
// to your server" (attestation steps 1 to 9).

import { concat, equal, readUint32, sha256, utf8 } from "./bytes";
import { asMap, bytesField, decodeCbor } from "./cbor";
import {
  type Certificate,
  children,
  importCertificateKey,
  isCertificateAuthority,
  parseCertificate,
  readTlv,
  TAG,
  verifyCertificateSignature,
} from "./der";

const NONCE_EXTENSION = "1.2.840.113635.100.8.2";
const P256 = "1.2.840.10045.3.1.7";
const AAGUID_PRODUCTION = concat(utf8("appattest"), new Uint8Array(7));
const AAGUID_DEVELOP = utf8("appattestdevelop");

export interface AttestationInput {
  keyId: Uint8Array;
  attestation: Uint8Array;
  challenge: string;
  appId: string;
  allowDevelopAaguid: boolean;
  trustRoot: Certificate;
  now: Date;
}

export type AttestationResult = { ok: true; publicKeyJwk: JsonWebKey } | { ok: false; reason: string };

export interface AuthenticatorData {
  rpIdHash: Uint8Array;
  counter: number;
  aaguid?: Uint8Array;
  credentialId?: Uint8Array;
}

/** Parses authenticator data. Attested credential data is read when `attested` is true. */
export function parseAuthenticatorData(data: Uint8Array, attested: boolean): AuthenticatorData | null {
  if (data.length < 37) return null;
  const parsed: AuthenticatorData = { rpIdHash: data.subarray(0, 32), counter: readUint32(data, 33) };
  if (!attested) return parsed;
  if (data.length < 55) return null;
  const idLength = (data[53] << 8) | data[54];
  if (data.length < 55 + idLength) return null;
  parsed.aaguid = data.subarray(37, 53);
  parsed.credentialId = data.subarray(55, 55 + idLength);
  return parsed;
}

function withinValidity(cert: Certificate, now: Date): boolean {
  return cert.notBefore.getTime() <= now.getTime() && now.getTime() <= cert.notAfter.getTime();
}

function readNonce(cert: Certificate): Uint8Array | null {
  const ext = cert.extensions.get(NONCE_EXTENSION);
  if (!ext) return null;
  const seq = readTlv(ext.value);
  if (seq.tag !== TAG.SEQUENCE) return null;
  const tagged = children(seq).find((c) => c.tag === 0xa1);
  if (!tagged) return null;
  const octets = readTlv(tagged.content);
  return octets.tag === TAG.OCTET_STRING ? octets.content : null;
}

export async function verifyAttestation(input: AttestationInput): Promise<AttestationResult> {
  try {
    return await check(input);
  } catch {
    return { ok: false, reason: "malformed attestation" };
  }
}

async function check(input: AttestationInput): Promise<AttestationResult> {
  const fail = (reason: string): AttestationResult => ({ ok: false, reason });

  const object = asMap(decodeCbor(input.attestation));
  if (!object) return fail("attestation is not a map");
  if (object.get("fmt") !== "apple-appattest") return fail("unexpected format");
  const statement = asMap(object.get("attStmt") ?? null);
  const authData = bytesField(object, "authData");
  const x5c = statement?.get("x5c");
  if (!statement || !authData || !Array.isArray(x5c) || x5c.length < 2) return fail("missing fields");
  if (!x5c.every((c) => c instanceof Uint8Array)) return fail("bad certificate list");

  // Step 1: credCert chains through the intermediate to the trust root.
  const credCert = parseCertificate(x5c[0] as Uint8Array);
  const intermediate = parseCertificate(x5c[1] as Uint8Array);
  const root = input.trustRoot;
  if (!equal(credCert.issuer, intermediate.subject) || !equal(intermediate.issuer, root.subject)) {
    return fail("certificate chain names do not link");
  }
  if (!isCertificateAuthority(intermediate)) return fail("intermediate is not a CA");
  if (![credCert, intermediate, root].every((c) => withinValidity(c, input.now))) {
    return fail("certificate outside its validity period");
  }
  if (!(await verifyCertificateSignature(credCert, intermediate))) return fail("credential certificate signature");
  if (!(await verifyCertificateSignature(intermediate, root))) return fail("intermediate certificate signature");

  // Steps 2 to 4: nonce = SHA256(authData ‖ SHA256(challenge)) sits in the credCert extension.
  const clientDataHash = await sha256(utf8(input.challenge));
  const nonce = await sha256(concat(authData, clientDataHash));
  const certNonce = readNonce(credCert);
  if (!certNonce || !equal(certNonce, nonce)) return fail("nonce mismatch");

  // Step 5: the key identifier is the SHA256 of the credCert public key.
  if (credCert.curve !== P256) return fail("credential key is not P-256");
  if (!equal(await sha256(credCert.publicKeyPoint), input.keyId)) return fail("key identifier mismatch");

  // Steps 6 to 9: authenticator data.
  const parsed = parseAuthenticatorData(authData, true);
  if (!parsed || !parsed.aaguid || !parsed.credentialId) return fail("authenticator data too short");
  if (!equal(parsed.rpIdHash, await sha256(utf8(input.appId)))) return fail("app id mismatch");
  if (parsed.counter !== 0) return fail("counter is not zero");
  const aaguidOk =
    equal(parsed.aaguid, AAGUID_PRODUCTION) || (input.allowDevelopAaguid && equal(parsed.aaguid, AAGUID_DEVELOP));
  if (!aaguidOk) return fail("environment not allowed");
  if (!equal(parsed.credentialId, input.keyId)) return fail("credential id mismatch");

  const key = await importCertificateKey(credCert);
  return { ok: true, publicKeyJwk: await crypto.subtle.exportKey("jwk", key) as JsonWebKey };
}
