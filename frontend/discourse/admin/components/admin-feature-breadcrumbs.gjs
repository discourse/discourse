import Component from "@glimmer/component";
import { service } from "@ember/service";
import {
  featureBreadcrumbs,
  tabNameInFeature,
} from "discourse/admin/lib/admin-ia-breadcrumbs";
import { tabUrl } from "discourse/admin/lib/admin-ia-destination";
import { featureTabForRoute } from "discourse/admin/lib/admin-ia-feature-route";
import { visibleAdminIaSections } from "discourse/admin/lib/admin-ia-registry";
import getURL from "discourse/lib/get-url";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import { i18n } from "discourse-i18n";

const OWN_TRAIL =
  /^(adminFeatures|adminHistory|adminAllSettings|adminRecentChanges)\b/;

// A page under a tab names that tab after its feature, whose own crumb opens
// the tabs as cards.
function tabCrumbs({ item, tab }, router) {
  const label = tabNameInFeature(item, tab);
  return label ? [{ label, path: tabUrl(item, tab, router) }] : [];
}

// A page that fails to load (deleted since) becomes the current route without
// ever showing; the page still open is the one at the current URL.
function shownRoute(router) {
  const { currentRoute, currentRouteName, currentURL } = router;
  return currentURL && currentRoute?.name !== currentRouteName
    ? router.recognize(getURL(currentURL))
    : currentRoute;
}

/**
 * The feature trail for today's admin page at the current route, or nothing
 * when the page has its own (feature pages) or no feature owns it.
 */
export function currentFeatureTrail({ currentUser, router }) {
  const route = shownRoute(router);
  if (
    !currentUser?.staff ||
    !route ||
    OWN_TRAIL.test(route.name) ||
    route.name === "admin.dashboard"
  ) {
    return;
  }

  const found = featureTabForRoute(route, visibleAdminIaSections(currentUser));
  if (!found) {
    return;
  }
  // The tab's own page, not a detail page under it.
  const ownPage =
    !found.detail &&
    (found.route === route ||
      (route.name.endsWith(".index") && found.route === route.parent));
  const crumbs = [
    ...featureBreadcrumbs(found.section, found.item, currentUser),
    ...(ownPage ? [] : tabCrumbs(found, router)),
  ];
  return {
    key: crumbs.map((crumb) => crumb.path).join(),
    crumbs,
    section: found.section,
    item: found.item,
    tab: found.tab,
    ownPage,
  };
}

/**
 * Spike: on today's admin pages a feature leads to (a user, a theme, a page a
 * tab opens), the feature's trail comes first in the breadcrumbs. It is the
 * only place registering it there (AdminFeatureShell's header shows it). It
 * leads the trail, so the container puts it first and skips the page's own
 * crumbs naming the same places ("Admin", "Users", the tab). On the tab's own page the trail ends with the feature,
 * as on core tabs: the page's own crumbs after it are skipped.
 */
export default class AdminFeatureBreadcrumbs extends Component {
  @service currentUser;
  @service router;

  get trail() {
    return currentFeatureTrail({
      currentUser: this.currentUser,
      router: this.router,
    });
  }

  <template>
    {{#each (array this.trail) key="key" as |trail|}}
      {{#if trail}}
        <DBreadcrumbsItem
          @label={{i18n "admin_title"}}
          @leadsTrail={{true}}
          @path="/admin"
        />
        {{#each trail.crumbs key="path" as |crumb|}}
          <DBreadcrumbsItem
            @endsTrail={{trail.ownPage}}
            @label={{crumb.label}}
            @leadsTrail={{true}}
            @path={{crumb.path}}
          />
        {{/each}}
      {{/if}}
    {{/each}}
  </template>
}
