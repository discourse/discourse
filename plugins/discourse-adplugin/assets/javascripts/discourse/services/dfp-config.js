import Service, { service } from "@ember/service";
import Site from "discourse/models/site";
import ViewerScopedRefetch from "discourse/plugins/discourse-adplugin/discourse/lib/viewer-scoped-refetch";

const MAP_URL = "/ad_plugin/dfp_category_settings";

export default class DfpConfig extends Service {
  @service currentUser;

  #refetch = new ViewerScopedRefetch({
    target: this,
    url: MAP_URL,
    apply: (map) => Site.currentProp("dfp_category_settings", map),
  });

  onSignal({ public: publicMap, secure }) {
    // The public subset would drop private categories this member can see.
    if (secure && this.currentUser) {
      this.#refetch.refetchSoon();
    } else {
      this.#refetch.invalidate();
      Site.currentProp("dfp_category_settings", publicMap);
    }
  }
}
