import "reflect-metadata";
import * as x509 from "@peculiar/x509";
import { concat, sha256, utf8 } from "../src/bytes";

// ---------- CBOR encoder (test side only) ----------

export type CborInput = number | Uint8Array | string | CborInput[] | Map<string, CborInput>;

function header(major: number, length: number): Uint8Array {
  if (length < 24) return new Uint8Array([(major << 5) | length]);
  if (length < 0x100) return new Uint8Array([(major << 5) | 24, length]);
  if (length < 0x10000) return new Uint8Array([(major << 5) | 25, length >> 8, length & 0xff]);
  return new Uint8Array([(major << 5) | 26, length >>> 24, (length >> 16) & 0xff, (length >> 8) & 0xff, length & 0xff]);
}

export function encodeCbor(value: CborInput): Uint8Array {
  if (typeof value === "number") return value >= 0 ? header(0, value) : header(1, -1 - value);
  if (value instanceof Uint8Array) return concat(header(2, value.length), value);
  if (typeof value === "string") {
    const bytes = utf8(value);
    return concat(header(3, bytes.length), bytes);
  }
  if (Array.isArray(value)) return concat(header(4, value.length), ...value.map(encodeCbor));
  const parts: Uint8Array[] = [header(5, value.size)];
  for (const [k, v] of value) parts.push(encodeCbor(k), encodeCbor(v));
  return concat(...parts);
}

// ---------- Base64 ----------

export function toBase64(bytes: Uint8Array): string {
  let binary = "";
  for (const b of bytes) binary += String.fromCharCode(b);
  return btoa(binary);
}

// ---------- Test certificate authority ----------

export interface TestCa {
  rootPem: string;
  intermediate: x509.X509Certificate;
  intermediateKeys: CryptoKeyPair;
}

interface EcCurve {
  name: "ECDSA";
  namedCurve: string;
}

const P384: EcCurve = { name: "ECDSA", namedCurve: "P-384" };
const P256: EcCurve = { name: "ECDSA", namedCurve: "P-256" };
const DAY = 86_400_000;

async function keyPair(params: EcCurve): Promise<CryptoKeyPair> {
  return (await crypto.subtle.generateKey(params, true, ["sign", "verify"])) as CryptoKeyPair;
}

export async function createTestCa(name = "Test Attestation Root"): Promise<TestCa> {
  const rootKeys = await keyPair(P384);
  const now = Date.now();
  const root = await x509.X509CertificateGenerator.createSelfSigned({
    serialNumber: "01",
    name: `CN=${name}`,
    notBefore: new Date(now - DAY),
    notAfter: new Date(now + 365 * DAY),
    signingAlgorithm: { name: "ECDSA", hash: "SHA-384" },
    keys: rootKeys,
    extensions: [new x509.BasicConstraintsExtension(true, undefined, true)],
  });
  const intermediateKeys = await keyPair(P384);
  const intermediate = await x509.X509CertificateGenerator.create({
    serialNumber: "02",
    subject: `CN=${name} Intermediate`,
    issuer: root.subject,
    notBefore: new Date(now - DAY),
    notAfter: new Date(now + 365 * DAY),
    signingAlgorithm: { name: "ECDSA", hash: "SHA-384" },
    publicKey: intermediateKeys.publicKey,
    signingKey: rootKeys.privateKey,
    extensions: [new x509.BasicConstraintsExtension(true, 0, true)],
  });
  return { rootPem: root.toString("pem"), intermediate, intermediateKeys };
}

// ---------- Device key and App Attest objects ----------

export interface Device {
  keys: CryptoKeyPair;
  keyIdBytes: Uint8Array;
  keyId: string;
}

export async function createDevice(): Promise<Device> {
  const keys = await keyPair(P256);
  const point = new Uint8Array((await crypto.subtle.exportKey("raw", keys.publicKey)) as ArrayBuffer);
  const keyIdBytes = await sha256(point);
  return { keys, keyIdBytes, keyId: toBase64(keyIdBytes) };
}

export const APP_ID = "A2Z2RXR65P.com.phasetraining.app";
export const AAGUID_PRODUCTION = concat(utf8("appattest"), new Uint8Array(7));
export const AAGUID_DEVELOP = utf8("appattestdevelop");

function uint32(n: number): Uint8Array {
  return new Uint8Array([n >>> 24, (n >> 16) & 0xff, (n >> 8) & 0xff, n & 0xff]);
}

export interface AttestationOptions {
  appId?: string;
  counter?: number;
  aaguid?: Uint8Array;
  credentialId?: Uint8Array;
  /** Challenge used for the nonce; defaults to the one sent. */
  nonceChallenge?: string;
}

export async function buildAttestation(
  ca: TestCa,
  device: Device,
  challenge: string,
  options: AttestationOptions = {},
): Promise<string> {
  const rpIdHash = await sha256(utf8(options.appId ?? APP_ID));
  const credentialId = options.credentialId ?? device.keyIdBytes;
  const coseKey = encodeCbor(new Map<string, CborInput>([["kty", 2]]));
  const authData = concat(
    rpIdHash,
    new Uint8Array([0x40]),
    uint32(options.counter ?? 0),
    options.aaguid ?? AAGUID_PRODUCTION,
    new Uint8Array([credentialId.length >> 8, credentialId.length & 0xff]),
    credentialId,
    coseKey,
  );
  const clientDataHash = await sha256(utf8(options.nonceChallenge ?? challenge));
  const nonce = await sha256(concat(authData, clientDataHash));
  const nonceExtension = concat(new Uint8Array([0x30, 0x24, 0xa1, 0x22, 0x04, 0x20]), nonce);

  const now = Date.now();
  const credCert = await x509.X509CertificateGenerator.create({
    serialNumber: "03",
    subject: "CN=Test Credential",
    issuer: ca.intermediate.subject,
    notBefore: new Date(now - DAY),
    notAfter: new Date(now + 30 * DAY),
    signingAlgorithm: { name: "ECDSA", hash: "SHA-256" },
    publicKey: device.keys.publicKey,
    signingKey: ca.intermediateKeys.privateKey,
    extensions: [new x509.Extension("1.2.840.113635.100.8.2", false, nonceExtension)],
  });

  const object = new Map<string, CborInput>([
    ["fmt", "apple-appattest"],
    [
      "attStmt",
      new Map<string, CborInput>([
        ["x5c", [new Uint8Array(credCert.rawData), new Uint8Array(ca.intermediate.rawData)]],
        ["receipt", new Uint8Array([1, 2, 3])],
      ]),
    ],
    ["authData", authData],
  ]);
  return toBase64(encodeCbor(object));
}

function rawToDer(raw: Uint8Array): Uint8Array {
  const integer = (bytes: Uint8Array) => {
    let i = 0;
    while (i < bytes.length - 1 && bytes[i] === 0) i++;
    let v = bytes.subarray(i);
    if (v[0] & 0x80) v = concat(new Uint8Array([0]), v);
    return concat(new Uint8Array([0x02, v.length]), v);
  };
  const half = raw.length / 2;
  const body = concat(integer(raw.subarray(0, half)), integer(raw.subarray(half)));
  return concat(new Uint8Array([0x30, body.length]), body);
}

export interface AssertionOptions {
  appId?: string;
  signingKey?: CryptoKey;
}

export async function buildAssertion(
  device: Device,
  challenge: string,
  counter: number,
  options: AssertionOptions = {},
): Promise<string> {
  const rpIdHash = await sha256(utf8(options.appId ?? APP_ID));
  const authenticatorData = concat(rpIdHash, new Uint8Array([0x40]), uint32(counter));
  const nonce = await sha256(concat(authenticatorData, await sha256(utf8(challenge))));
  const raw = new Uint8Array(
    await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, options.signingKey ?? device.keys.privateKey, nonce),
  );
  const object = new Map<string, CborInput>([
    ["signature", rawToDer(raw)],
    ["authenticatorData", authenticatorData],
  ]);
  return toBase64(encodeCbor(object));
}


