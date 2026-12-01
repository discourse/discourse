import Service from "@ember/service";
import Site from "discourse/models/site";
import ViewerScopedRefetch from "discourse/plugins/discourse-adplugin/discourse/lib/viewer-scoped-refetch";

const CREATIVES_URL = "/ad_plugin/house_creatives";

export default class HouseCreativesConfig extends Service {
  #refetch = new ViewerScopedRefetch({
    target: this,
    url: CREATIVES_URL,
    apply: (creatives) => Site.currentProp("house_creatives", creatives),
  });

  onSignal() {
    this.#refetch.refetchSoon();
  }
}
