// One Durable Object instance counts every forwarded request: a fixed UTC-hour
// window per device and a UTC calendar-month total. Storage calls inside a
// single method run under the object's input gate, so check-then-increment
// cannot interleave with another request.

import { DurableObject } from "cloudflare:workers";

export const COUNTER_NAME = "global";

export type ConsumeResult =
  | { ok: true }
  | { ok: false; scope: "device" | "monthly"; retryAfterSeconds: number };

interface Window {
  start: number;
  count: number;
}

export function hourStart(nowMs: number): number {
  return Math.floor(nowMs / 3_600_000) * 3_600_000;
}

export function monthStart(nowMs: number): number {
  const d = new Date(nowMs);
  return Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), 1);
}

export function nextMonthStart(nowMs: number): number {
  const d = new Date(nowMs);
  return Date.UTC(d.getUTCFullYear(), d.getUTCMonth() + 1, 1);
}

export class Counter extends DurableObject {
  async consume(keyId: string, hourlyLimit: number, monthlyCap: number, nowMs: number): Promise<ConsumeResult> {
    const storage = this.ctx.storage;
    const hour = hourStart(nowMs);
    const month = monthStart(nowMs);

    const storedMonth = await storage.get<Window>("month");
    const monthly: Window = storedMonth && storedMonth.start === month ? storedMonth : { start: month, count: 0 };
    if (monthly.count >= monthlyCap) {
      return { ok: false, scope: "monthly", retryAfterSeconds: Math.ceil((nextMonthStart(nowMs) - nowMs) / 1000) };
    }

    const deviceKey = `device:${keyId}`;
    const storedDevice = await storage.get<Window>(deviceKey);
    const device: Window = storedDevice && storedDevice.start === hour ? storedDevice : { start: hour, count: 0 };
    if (device.count >= hourlyLimit) {
      return { ok: false, scope: "device", retryAfterSeconds: Math.ceil((hour + 3_600_000 - nowMs) / 1000) };
    }

    monthly.count += 1;
    device.count += 1;
    await storage.put({ month: monthly, [deviceKey]: device });
    return { ok: true };
  }
}
