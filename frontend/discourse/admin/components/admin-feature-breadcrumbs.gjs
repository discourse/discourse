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
 * Spike: on today's admin pages a feature leads to (a user, a theme, a page a
 * tab opens), the feature's trail comes first in the breadcrumbs. It renders
 * before the page, so its crumbs register first; the container skips the
 * page's own "Admin" and any crumb that repeats a label.
 */
export default class AdminFeatureBreadcrumbs extends Component {
  @service currentUser;
  @service router;
  @service siteSettings;

  get trail() {
    const route = this.router.currentRoute;
    if (
      !this.siteSettings.admin_new_navigation ||
      !this.currentUser?.staff ||
      !route ||
      OWN_TRAIL.test(route.name) ||
      (route.name === "admin.dashboard" && this.currentUser.admin)
    ) {
      return;
    }

    const found = featureTabForRoute(
      route,
      visibleAdminIaSections(this.currentUser)
    );
    if (!found) {
      return;
    }
    const crumbs = featureBreadcrumbs(
      found.section,
      found.item,
      this.currentUser
    );
    return { key: crumbs.map((crumb) => crumb.path).join(), crumbs };
  }

  <template>
    {{#each (array this.trail) key="key" as |trail|}}
      {{#if trail}}
        <DBreadcrumbsItem @label={{i18n "admin_title"}} @path="/admin" />
        {{#each trail.crumbs as |crumb|}}
          <DBreadcrumbsItem @label={{crumb.label}} @path={{crumb.path}} />
        {{/each}}
      {{/if}}
    {{/each}}
  </template>
}
