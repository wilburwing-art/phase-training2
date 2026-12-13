// Short-lived device token: base64url(JSON {keyId, exp}) "." base64url(HMAC-SHA256).

import { fromBase64, toBase64Url, utf8 } from "./bytes";

export interface TokenClaims {
  keyId: string;
  /** Expiry, seconds since the Unix epoch. */
  exp: number;
}

async function hmacKey(secret: string): Promise<CryptoKey> {
  return crypto.subtle.importKey("raw", utf8(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign", "verify"]);
}

export async function signToken(secret: string, claims: TokenClaims): Promise<string> {
  const payload = toBase64Url(utf8(JSON.stringify({ keyId: claims.keyId, exp: claims.exp })));
  const mac = new Uint8Array(await crypto.subtle.sign("HMAC", await hmacKey(secret), utf8(payload)));
  return `${payload}.${toBase64Url(mac)}`;
}

/** Returns the claims when the MAC is valid and the token has not expired. */
export async function verifyToken(secret: string, token: string, nowSeconds: number): Promise<TokenClaims | null> {
  const parts = token.split(".");
  if (parts.length !== 2) return null;
  const [payload, macText] = parts;
  const mac = fromBase64(macText);
  if (!mac) return null;
  const valid = await crypto.subtle.verify("HMAC", await hmacKey(secret), mac, utf8(payload));
  if (!valid) return null;
  const decoded = fromBase64(payload);
  if (!decoded) return null;
  let claims: unknown;
  try {
    claims = JSON.parse(new TextDecoder().decode(decoded));
  } catch {
    return null;
  }
  if (typeof claims !== "object" || claims === null) return null;
  const { keyId, exp } = claims as Record<string, unknown>;
  if (typeof keyId !== "string" || typeof exp !== "number") return null;
  if (exp <= nowSeconds) return null;
  return { keyId, exp };
}
