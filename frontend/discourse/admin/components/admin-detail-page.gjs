import Component from "@glimmer/component";
import { service } from "@ember/service";
import { featureTabUrl } from "discourse/admin/lib/admin-ia-feature-route";
import { currentFeatureTrail } from "discourse/admin/lib/admin-ia-feature-trail";
import DBreadcrumbsContainer from "discourse/ui-kit/d-breadcrumbs-container";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import { i18n } from "discourse-i18n";

/**
 * A detail page under a feature tab (a new or edited record), listed in the
 * tab's `details` in the registry. It has no page header of its own: the
 * feature's breadcrumbs down to the tab, then the page.
 */
export default class AdminDetailPage extends Component {
  @service currentUser;
  @service router;
  @service siteSettings;

  // Read once: crumbs register in render order.
  trail = this.#trail();

  #trail() {
    const feature = currentFeatureTrail({
      currentUser: this.currentUser,
      router: this.router,
      siteSettings: this.siteSettings,
    });
    if (!feature) {
      return [];
    }
    const crumbs = [...feature.crumbs];
    if (feature.item.tabs?.length > 1) {
      crumbs.push({ label: feature.tab.name, path: featureTabUrl(feature) });
    }
    return crumbs;
  }

  <template>
    <DBreadcrumbsItem @label={{i18n "admin_title"}} @path="/admin" />
    {{#each this.trail as |crumb|}}
      <DBreadcrumbsItem @label={{crumb.label}} @path={{crumb.path}} />
    {{/each}}
    <div class="admin-detail-page__breadcrumbs">
      <DBreadcrumbsContainer />
    </div>
    <div class="admin-container admin-config-page__main-area {{@className}}">
      {{yield}}
    </div>
  </template>
}
