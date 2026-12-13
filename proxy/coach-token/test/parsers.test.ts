import { describe, expect, it } from "vitest";
import { APPLE_APP_ATTESTATION_ROOT_CA } from "../src/appleRoot";
import { CborError, decodeCbor } from "../src/cbor";
import { derSignatureToRaw, isCertificateAuthority, parseCertificate, parsePem, verifyCertificateSignature } from "../src/der";
import { hourStart, nextMonthStart } from "../src/counter";
import { verifyToken, signToken } from "../src/token";
import { encodeCbor } from "./helpers";

describe("X.509 parser", () => {
  it("parses the embedded Apple root and verifies its self-signature", async () => {
    const root = parseCertificate(parsePem(APPLE_APP_ATTESTATION_ROOT_CA));
    expect(root.curve).toBe("1.3.132.0.34");
    expect(root.signatureAlgorithm).toBe("1.2.840.10045.4.3.3");
    expect(root.notBefore.toISOString()).toBe("2020-03-18T18:32:53.000Z");
    expect(root.notAfter.toISOString()).toBe("2045-03-15T00:00:00.000Z");
    expect(root.publicKeyPoint.length).toBe(97);
    expect(isCertificateAuthority(root)).toBe(true);
    expect(await verifyCertificateSignature(root, root)).toBe(true);
  });

  it("rejects a tampered certificate signature", async () => {
    const der = parsePem(APPLE_APP_ATTESTATION_ROOT_CA).slice();
    der[40] ^= 0x01; // inside the tbsCertificate
    const tampered = parseCertificate(der);
    expect(await verifyCertificateSignature(tampered, tampered)).toBe(false);
  });

  it("converts DER ECDSA signatures to fixed-width r‖s", () => {
    const der = new Uint8Array([0x30, 0x08, 0x02, 0x02, 0x00, 0x81, 0x02, 0x02, 0x01, 0x02]);
    const raw = derSignatureToRaw(der, 32);
    expect(raw.length).toBe(64);
    expect(raw[31]).toBe(0x81);
    expect(raw[62]).toBe(0x01);
    expect(raw[63]).toBe(0x02);
    expect(raw.slice(0, 31).every((b) => b === 0)).toBe(true);
  });
});

describe("CBOR decoder", () => {
  it("round-trips maps, arrays, byte and text strings", () => {
    const encoded = encodeCbor(
      new Map<string, any>([
        ["fmt", "apple-appattest"],
        ["list", [new Uint8Array([1, 2, 3]), 300, -5]],
      ]),
    );
    const decoded = decodeCbor(encoded) as Map<string, any>;
    expect(decoded.get("fmt")).toBe("apple-appattest");
    expect(decoded.get("list")[0]).toEqual(new Uint8Array([1, 2, 3]));
    expect(decoded.get("list")[1]).toBe(300);
    expect(decoded.get("list")[2]).toBe(-5);
  });

  it("rejects indefinite lengths, truncation and trailing bytes", () => {
    expect(() => decodeCbor(new Uint8Array([0x5f]))).toThrow(CborError);
    expect(() => decodeCbor(new Uint8Array([0x43, 1, 2]))).toThrow(CborError);
    expect(() => decodeCbor(new Uint8Array([0x01, 0x02]))).toThrow(CborError);
  });
});

describe("token", () => {
  it("accepts until expiry and rejects after", async () => {
    const token = await signToken("s", { keyId: "k", exp: 1000 });
    expect(await verifyToken("s", token, 999)).toEqual({ keyId: "k", exp: 1000 });
    expect(await verifyToken("s", token, 1000)).toBeNull();
  });

  it("rejects a changed payload", async () => {
    const token = await signToken("s", { keyId: "k", exp: 1000 });
    const [, mac] = token.split(".");
    const forged = `${btoa(JSON.stringify({ keyId: "other", exp: 1000 })).replace(/=+$/, "")}.${mac}`;
    expect(await verifyToken("s", forged, 0)).toBeNull();
  });
});

describe("counter windows", () => {
  it("aligns hour and month windows to UTC", () => {
    const now = Date.UTC(2026, 11, 31, 23, 59, 30);
    expect(hourStart(now)).toBe(Date.UTC(2026, 11, 31, 23));
    expect(nextMonthStart(now)).toBe(Date.UTC(2027, 0, 1));
  });
});
