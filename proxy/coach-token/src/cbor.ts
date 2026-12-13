// Minimal CBOR (RFC 8949) decoder covering what App Attest sends: unsigned and
// negative integers, byte strings, text strings, arrays, maps and the simple
// values false, true and null. Indefinite lengths, tags and floats are rejected.

export type CborValue =
  | number
  | Uint8Array
  | string
  | boolean
  | null
  | CborValue[]
  | Map<CborValue, CborValue>;

export class CborError extends Error {}

const MAX_DEPTH = 16;

export function decodeCbor(bytes: Uint8Array): CborValue {
  const reader = { bytes, offset: 0 };
  const value = readItem(reader, 0);
  if (reader.offset !== bytes.length) throw new CborError("trailing bytes");
  return value;
}

interface Reader {
  bytes: Uint8Array;
  offset: number;
}

function take(r: Reader, n: number): Uint8Array {
  if (n < 0 || r.offset + n > r.bytes.length) throw new CborError("truncated");
  const out = r.bytes.subarray(r.offset, r.offset + n);
  r.offset += n;
  return out;
}

function readLength(r: Reader, info: number): number {
  if (info < 24) return info;
  const size = info === 24 ? 1 : info === 25 ? 2 : info === 26 ? 4 : info === 27 ? 8 : 0;
  if (size === 0) throw new CborError("unsupported length encoding");
  const raw = take(r, size);
  let value = 0;
  for (const b of raw) value = value * 256 + b;
  if (!Number.isSafeInteger(value)) throw new CborError("length too large");
  return value;
}

function readItem(r: Reader, depth: number): CborValue {
  if (depth > MAX_DEPTH) throw new CborError("nesting too deep");
  const initial = take(r, 1)[0];
  const major = initial >> 5;
  const info = initial & 0x1f;
  switch (major) {
    case 0:
      return readLength(r, info);
    case 1:
      return -1 - readLength(r, info);
    case 2:
      return take(r, readLength(r, info)).slice();
    case 3:
      return new TextDecoder("utf-8", { fatal: true, ignoreBOM: false }).decode(take(r, readLength(r, info)));
    case 4: {
      const count = readLength(r, info);
      const items: CborValue[] = [];
      for (let i = 0; i < count; i++) items.push(readItem(r, depth + 1));
      return items;
    }
    case 5: {
      const count = readLength(r, info);
      const map = new Map<CborValue, CborValue>();
      for (let i = 0; i < count; i++) {
        const key = readItem(r, depth + 1);
        map.set(key, readItem(r, depth + 1));
      }
      return map;
    }
    case 7:
      if (info === 20) return false;
      if (info === 21) return true;
      if (info === 22) return null;
      throw new CborError("unsupported simple value");
    default:
      throw new CborError("unsupported major type");
  }
}

export function asMap(value: CborValue): Map<CborValue, CborValue> | null {
  return value instanceof Map ? value : null;
}

export function bytesField(map: Map<CborValue, CborValue>, key: string): Uint8Array | null {
  const value = map.get(key);
  return value instanceof Uint8Array ? value : null;
}
