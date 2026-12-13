import { APPLE_APP_ATTESTATION_ROOT_CA } from "./appleRoot";
import { createHandler, type Env } from "./handler";

export { Counter } from "./counter";

const handle = createHandler(APPLE_APP_ATTESTATION_ROOT_CA);

export default {
  fetch(request, env) {
    return handle(request, env);
  },
} satisfies ExportedHandler<Env>;
