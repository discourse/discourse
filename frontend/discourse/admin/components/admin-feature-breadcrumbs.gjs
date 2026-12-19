import Component from "@glimmer/component";
import { service } from "@ember/service";
import { featureBreadcrumbs } from "discourse/admin/lib/admin-ia-breadcrumbs";
import { featureTabForRoute } from "discourse/admin/lib/admin-ia-feature-route";
import { visibleAdminIaSections } from "discourse/admin/lib/admin-ia-registry";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import { i18n } from "discourse-i18n";

const OWN_TRAIL =
  /^(adminFeatures|adminHistory|adminAllSettings|adminRecentChanges)\b/;

/**
 * The feature trail for today's admin page at the current route, or nothing
 * when the page has its own (feature pages) or no feature owns it.
 */
export function currentFeatureTrail({ currentUser, router }) {
  const route = router.currentRoute;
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
  const crumbs = featureBreadcrumbs(found.section, found.item, currentUser);
  return {
    key: crumbs.map((crumb) => crumb.path).join(),
    crumbs,
    section: found.section,
    item: found.item,
    tab: found.tab,
    // The tab's own page, not a detail page under it.
    ownPage:
      !found.detail &&
      (found.route === route ||
        (route.name.endsWith(".index") && found.route === route.parent)),
  };
}

/**
 * Spike: on today's admin pages a feature leads to (a user, a theme, a page a
 * tab opens), the feature's trail comes first in the breadcrumbs. It renders
 * before the page, so its crumbs register first; the container skips the
 * page's own "Admin" and any crumb that repeats a label. On the tab's own
 * page the trail ends with the feature, as on core tabs: the page's own
 * crumbs after it are skipped.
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
        <DBreadcrumbsItem @label={{i18n "admin_title"}} @path="/admin" />
        {{#each trail.crumbs as |crumb|}}
          <DBreadcrumbsItem
            @endsTrail={{trail.ownPage}}
            @label={{crumb.label}}
            @path={{crumb.path}}
          />
        {{/each}}
      {{/if}}
    {{/each}}
  </template>
}
