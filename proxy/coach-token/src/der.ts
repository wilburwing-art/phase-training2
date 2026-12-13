// Small DER reader and X.509 certificate parser. It reads only the fields the
// App Attest check needs and verifies ECDSA certificate signatures with Web Crypto.

export class DerError extends Error {}

export const TAG = {
  BOOLEAN: 0x01,
  INTEGER: 0x02,
  BIT_STRING: 0x03,
  OCTET_STRING: 0x04,
  OID: 0x06,
  UTC_TIME: 0x17,
  GENERALIZED_TIME: 0x18,
  SEQUENCE: 0x30,
} as const;

export interface Tlv {
  tag: number;
  /** The whole element, header included. */
  raw: Uint8Array;
  /** The content octets only. */
  content: Uint8Array;
}

export function readTlv(bytes: Uint8Array, offset = 0): Tlv {
  if (offset + 2 > bytes.length) throw new DerError("truncated header");
  const tag = bytes[offset];
  if ((tag & 0x1f) === 0x1f) throw new DerError("high tag numbers are not supported");
  let cursor = offset + 1;
  let length = bytes[cursor++];
  if (length & 0x80) {
    const count = length & 0x7f;
    if (count === 0 || count > 4) throw new DerError("unsupported length");
    if (cursor + count > bytes.length) throw new DerError("truncated length");
    length = 0;
    for (let i = 0; i < count; i++) length = length * 256 + bytes[cursor++];
  }
  const end = cursor + length;
  if (end > bytes.length) throw new DerError("truncated content");
  return { tag, raw: bytes.subarray(offset, end), content: bytes.subarray(cursor, end) };
}

export function children(parent: Tlv): Tlv[] {
  const out: Tlv[] = [];
  let offset = 0;
  while (offset < parent.content.length) {
    const child = readTlv(parent.content, offset);
    out.push(child);
    offset += child.raw.length;
  }
  return out;
}

function expect(tlv: Tlv | undefined, tag: number, what: string): Tlv {
  if (!tlv || tlv.tag !== tag) throw new DerError(`expected ${what}`);
  return tlv;
}

export function decodeOid(content: Uint8Array): string {
  if (content.length === 0) throw new DerError("empty OID");
  const parts: number[] = [];
  let value = 0;
  for (const b of content) {
    value = value * 128 + (b & 0x7f);
    if ((b & 0x80) === 0) {
      if (parts.length === 0) {
        const first = value < 80 ? Math.floor(value / 40) : 2;
        parts.push(first, value - first * 40);
      } else {
        parts.push(value);
      }
      value = 0;
    }
  }
  return parts.join(".");
}

function decodeTime(tlv: Tlv): Date {
  const text = new TextDecoder().decode(tlv.content);
  let match: RegExpMatchArray | null;
  let year: number;
  if (tlv.tag === TAG.UTC_TIME) {
    match = text.match(/^(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})Z$/);
    if (!match) throw new DerError("bad UTCTime");
    const yy = Number(match[1]);
    year = yy >= 50 ? 1900 + yy : 2000 + yy;
  } else if (tlv.tag === TAG.GENERALIZED_TIME) {
    match = text.match(/^(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})Z$/);
    if (!match) throw new DerError("bad GeneralizedTime");
    year = Number(match[1]);
  } else {
    throw new DerError("expected time");
  }
  return new Date(
    Date.UTC(year, Number(match[2]) - 1, Number(match[3]), Number(match[4]), Number(match[5]), Number(match[6])),
  );
}

export interface CertExtension {
  critical: boolean;
  value: Uint8Array;
}

export interface Certificate {
  tbs: Uint8Array;
  signatureAlgorithm: string;
  signature: Uint8Array;
  issuer: Uint8Array;
  subject: Uint8Array;
  notBefore: Date;
  notAfter: Date;
  spki: Uint8Array;
  curve: string;
  /** The subject public key as an uncompressed EC point. */
  publicKeyPoint: Uint8Array;
  extensions: Map<string, CertExtension>;
}

const EC_PUBLIC_KEY = "1.2.840.10045.2.1";
const CURVES: Record<string, { name: string; size: number }> = {
  "1.2.840.10045.3.1.7": { name: "P-256", size: 32 },
  "1.3.132.0.34": { name: "P-384", size: 48 },
};
const SIGNATURE_HASHES: Record<string, string> = {
  "1.2.840.10045.4.3.2": "SHA-256",
  "1.2.840.10045.4.3.3": "SHA-384",
};
const BASIC_CONSTRAINTS = "2.5.29.19";

function bitStringBytes(tlv: Tlv): Uint8Array {
  expect(tlv, TAG.BIT_STRING, "BIT STRING");
  if (tlv.content.length < 1 || tlv.content[0] !== 0) throw new DerError("unexpected unused bits");
  return tlv.content.subarray(1);
}

export function parseCertificate(der: Uint8Array): Certificate {
  const cert = expect(readTlv(der), TAG.SEQUENCE, "certificate");
  if (cert.raw.length !== der.length) throw new DerError("trailing bytes after certificate");
  const [tbsTlv, sigAlgTlv, sigTlv] = children(cert);
  expect(tbsTlv, TAG.SEQUENCE, "tbsCertificate");
  const sigAlgOid = decodeOid(expect(children(expect(sigAlgTlv, TAG.SEQUENCE, "algorithm"))[0], TAG.OID, "OID").content);

  const fields = children(tbsTlv);
  let i = 0;
  if (fields[i]?.tag === 0xa0) i++; // version
  expect(fields[i++], TAG.INTEGER, "serial");
  expect(fields[i++], TAG.SEQUENCE, "signature algorithm");
  const issuer = expect(fields[i++], TAG.SEQUENCE, "issuer");
  const validity = children(expect(fields[i++], TAG.SEQUENCE, "validity"));
  const subject = expect(fields[i++], TAG.SEQUENCE, "subject");
  const spki = expect(fields[i++], TAG.SEQUENCE, "subjectPublicKeyInfo");

  const [keyAlg, keyBits] = children(spki);
  const keyAlgParts = children(expect(keyAlg, TAG.SEQUENCE, "key algorithm"));
  if (decodeOid(expect(keyAlgParts[0], TAG.OID, "OID").content) !== EC_PUBLIC_KEY) {
    throw new DerError("public key is not EC");
  }
  const curve = decodeOid(expect(keyAlgParts[1], TAG.OID, "curve").content);

  const extensions = new Map<string, CertExtension>();
  for (; i < fields.length; i++) {
    if (fields[i].tag !== 0xa3) continue;
    const list = expect(children(fields[i])[0], TAG.SEQUENCE, "extensions");
    for (const ext of children(list)) {
      const parts = children(expect(ext, TAG.SEQUENCE, "extension"));
      const oid = decodeOid(expect(parts[0], TAG.OID, "OID").content);
      let critical = false;
      let valueTlv = parts[1];
      if (valueTlv?.tag === TAG.BOOLEAN) {
        critical = valueTlv.content[0] !== 0;
        valueTlv = parts[2];
      }
      extensions.set(oid, { critical, value: expect(valueTlv, TAG.OCTET_STRING, "extension value").content });
    }
  }

  return {
    tbs: tbsTlv.raw,
    signatureAlgorithm: sigAlgOid,
    signature: bitStringBytes(sigTlv),
    issuer: issuer.raw,
    subject: subject.raw,
    notBefore: decodeTime(validity[0]),
    notAfter: decodeTime(validity[1]),
    spki: spki.raw,
    curve,
    publicKeyPoint: bitStringBytes(keyBits),
    extensions,
  };
}

export function parsePem(pem: string): Uint8Array {
  const body = pem
    .replace(/-----BEGIN CERTIFICATE-----/, "")
    .replace(/-----END CERTIFICATE-----/, "")
    .replace(/\s+/g, "");
  const binary = atob(body);
  const out = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) out[i] = binary.charCodeAt(i);
  return out;
}

export function isCertificateAuthority(cert: Certificate): boolean {
  const ext = cert.extensions.get(BASIC_CONSTRAINTS);
  if (!ext) return false;
  const seq = readTlv(ext.value);
  const first = children(seq)[0];
  return first?.tag === TAG.BOOLEAN && first.content[0] !== 0;
}

/** Converts a DER ECDSA-Sig-Value to the fixed-width r‖s form Web Crypto expects. */
export function derSignatureToRaw(der: Uint8Array, size: number): Uint8Array {
  const seq = expect(readTlv(der), TAG.SEQUENCE, "ECDSA signature");
  if (seq.raw.length !== der.length) throw new DerError("trailing bytes after signature");
  const parts = children(seq);
  if (parts.length !== 2) throw new DerError("ECDSA signature needs r and s");
  const out = new Uint8Array(size * 2);
  parts.forEach((part, index) => {
    let value = expect(part, TAG.INTEGER, "INTEGER").content;
    while (value.length > 1 && value[0] === 0) value = value.subarray(1);
    if (value.length > size) throw new DerError("integer too large");
    out.set(value, index * size + (size - value.length));
  });
  return out;
}

export async function importCertificateKey(cert: Certificate): Promise<CryptoKey> {
  const curve = CURVES[cert.curve];
  if (!curve) throw new DerError("unsupported curve");
  return crypto.subtle.importKey("spki", cert.spki, { name: "ECDSA", namedCurve: curve.name }, true, ["verify"]);
}

/** Verifies that `issuerCert` signed `cert`. */
export async function verifyCertificateSignature(cert: Certificate, issuerCert: Certificate): Promise<boolean> {
  const hash = SIGNATURE_HASHES[cert.signatureAlgorithm];
  const curve = CURVES[issuerCert.curve];
  if (!hash || !curve) return false;
  let raw: Uint8Array;
  try {
    raw = derSignatureToRaw(cert.signature, curve.size);
  } catch {
    return false;
  }
  const key = await importCertificateKey(issuerCert);
  return crypto.subtle.verify({ name: "ECDSA", hash }, key, raw, cert.tbs);
}
