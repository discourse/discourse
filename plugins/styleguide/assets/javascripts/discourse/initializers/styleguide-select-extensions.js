import { withPluginApi } from "discourse/lib/plugin-api";
import { markSiteDefault } from "../components/examples/molecules/select/content/held-mark.gjs";

export default {
  name: "styleguide-d-select-extensions",

  initialize() {
    withPluginApi((api) => {
      api.registerValueTransformer("d-select-extensions", ({ value }) => {
        markSiteDefault(value);
      });
    });
  },
};
