import type { Env as WorkerEnv } from "../src/handler";

declare global {
  namespace Cloudflare {
    interface Env extends WorkerEnv {}
  }
}

export {};
