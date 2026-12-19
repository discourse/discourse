import Component from "@glimmer/component";
import { service } from "@ember/service";
import { currentFeatureTrail } from "discourse/admin/lib/admin-ia-feature-trail";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import { i18n } from "discourse-i18n";

/**
 * A page's breadcrumbs: Admin, then the page. While the new admin navigation
 * is on, the trail of the feature that owns the page comes between them,
 * without the feature's own crumb when the page has its name.
 */
export default class AdminPageBreadcrumbs extends Component {
  @service currentUser;
  @service router;
  @service siteSettings;

  // Read once: crumbs register in render order, so a trail that changed later
  // would land after the page's crumb.
  trail = this.#featureTrail();

  #featureTrail() {
    const crumbs =
      currentFeatureTrail({
        currentUser: this.currentUser,
        router: this.router,
        siteSettings: this.siteSettings,
      })?.crumbs ?? [];
    return crumbs.at(-1)?.label === this.args.label
      ? crumbs.slice(0, -1)
      : crumbs;
  }

  <template>
    <DBreadcrumbsItem @label={{i18n "admin_title"}} @path="/admin" />
    {{#each this.trail as |crumb|}}
      <DBreadcrumbsItem @label={{crumb.label}} @path={{crumb.path}} />
    {{/each}}
    <DBreadcrumbsItem @label={{@label}} @path={{@path}} />
  </template>
}
