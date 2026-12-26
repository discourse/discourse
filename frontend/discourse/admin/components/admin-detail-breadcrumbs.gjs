import Component from "@glimmer/component";
import { service } from "@ember/service";
import { tabNameInFeature } from "discourse/admin/lib/admin-ia-breadcrumbs";
import { featureTabUrl } from "discourse/admin/lib/admin-ia-feature-route";
import { currentFeatureTrail } from "discourse/admin/lib/admin-ia-feature-trail";
import DBreadcrumbsContainer from "discourse/ui-kit/d-breadcrumbs-container";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import { i18n } from "discourse-i18n";

/**
 * The breadcrumbs of a page under a feature tab, on their own: the feature's,
 * then the tab unless it's named like the feature. Nothing when no feature
 * owns the page.
 */
export default class AdminDetailBreadcrumbs extends Component {
  @service currentUser;
  @service router;
  @service siteSettings;

  get trail() {
    const feature = currentFeatureTrail({
      currentUser: this.currentUser,
      router: this.router,
      siteSettings: this.siteSettings,
    });
    if (!feature) {
      return;
    }
    const label = tabNameInFeature(feature.item, feature.tab);
    const crumbs = label
      ? [...feature.crumbs, { label, path: featureTabUrl(feature) }]
      : feature.crumbs;
    return { key: crumbs.map((crumb) => crumb.path).join(), crumbs };
  }

  <template>
    {{! Keyed, as crumbs register in render order }}
    {{#each (array this.trail) key="key" as |trail|}}
      {{#if trail}}
        <DBreadcrumbsItem @label={{i18n "admin_title"}} @path="/admin" />
        {{#each trail.crumbs key="path" as |crumb|}}
          <DBreadcrumbsItem @label={{crumb.label}} @path={{crumb.path}} />
        {{/each}}
        <div class="admin-detail-page__breadcrumbs">
          <DBreadcrumbsContainer />
        </div>
      {{/if}}
    {{/each}}
  </template>
}
