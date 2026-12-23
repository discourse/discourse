import { jsonApiSchemas } from "../data/schemas/json-api/index.ts";

export default {
  name: "initialize-data-explorer",
  initialize(container) {
    container.lookup("service:store").addPluralization("query", "queries");

    // Avoid instantiating `service:warp-store` on boot for non-admins until a
    // non-admin Data Explorer route uses WarpDrive.
    if (container.lookup("service:current-user")?.admin) {
      container
        .lookup("service:warp-store")
        .schema.registerResources(jsonApiSchemas);
    }
  },
};
