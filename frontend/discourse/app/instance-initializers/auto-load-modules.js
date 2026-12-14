import { lookup } from "discourse/lib/service";
import { setOwner } from "@ember/owner";
import { createHelperContext, registerHelpers } from "discourse/lib/helpers";
import SiteSettingsService from "discourse/services/site-settings";
import KeyValueStoreService from "discourse/services/key-value-store";
import CapabilitiesService from "discourse/services/capabilities";
import CurrentUserService from "discourse/services/current-user";
import SiteService from "discourse/services/site";
import SessionService from "discourse/services/session";
import TopicTrackingStateService from "discourse/services/topic-tracking-state";

export function autoLoadModules(owner, registry) {
  let context = {
    siteSettings: lookup(owner, SiteSettingsService),
    keyValueStore: lookup(owner, KeyValueStoreService),
    capabilities: lookup(owner, CapabilitiesService),
    currentUser: lookup(owner, CurrentUserService),
    site: lookup(owner, SiteService),
    session: lookup(owner, SessionService),
    topicTrackingState: lookup(owner, TopicTrackingStateService),
    registry,
  };
  setOwner(context, owner);

  createHelperContext(context);
  registerHelpers(registry);
}

export default {
  after: "inject-objects",
  initialize: (owner) => {
    autoLoadModules(owner, owner.__container__.registry);
  },
};
