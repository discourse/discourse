import { withPluginApi } from "discourse/lib/plugin-api";
import markSiteDefault from "../components/examples/molecules/select/extensions/held-mark-extension.js";
import flagRareBirds from "../components/examples/molecules/select/extensions/option-attributes-extension.js";
import rewordSummitPicker from "../components/examples/molecules/select/extensions/texts-extension.js";

export default {
  name: "styleguide-d-select-extensions",

  initialize() {
    withPluginApi((api) => {
      markSiteDefault(api);
      rewordSummitPicker(api);
      flagRareBirds(api);
    });
  },
};
