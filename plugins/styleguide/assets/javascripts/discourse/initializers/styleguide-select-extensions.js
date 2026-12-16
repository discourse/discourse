import { withPluginApi } from "discourse/lib/plugin-api";
import { markSiteDefault } from "../components/examples/molecules/select/extensions/held-mark.gjs";
import { flagRareBirds } from "../components/examples/molecules/select/extensions/option-attributes.gjs";
import { rewordSummitPicker } from "../components/examples/molecules/select/extensions/texts.gjs";

export default {
  name: "styleguide-d-select-extensions",

  initialize() {
    withPluginApi((api) => {
      api.registerValueTransformer("d-select-extensions", ({ value }) => {
        markSiteDefault(value);
        rewordSummitPicker(value);
        flagRareBirds(value);
      });
    });
  },
};
