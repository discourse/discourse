import Component from "@glimmer/component";
import { service } from "@ember/service";
import {
  currentFeatureTrail,
  routeFeatureTrail,
} from "discourse/admin/lib/admin-ia-feature-trail";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import { i18n } from "discourse-i18n";

/**
 * A page's breadcrumbs: Admin, then the page. While the new admin navigation
 * is on, the trail of the feature that owns the page comes between them,
 * without the feature's own crumb when the page has its name. A page with
 * child routes names its `@route` and gets the trail of the one feature that
 * owns them all, as its crumbs stay while the children change; without a
 * `@label` its children name the page.
 */
export default class AdminPageBreadcrumbs extends Component {
  @service currentUser;
  @service router;
  @service siteSettings;

  // Read once: crumbs register in render order, so a trail that changed later
  // would land after the page's crumb.
  trail = this.#featureTrail();

  #featureTrail() {
    const context = {
      currentUser: this.currentUser,
      router: this.router,
      siteSettings: this.siteSettings,
    };
    const crumbs =
      (this.args.route
        ? routeFeatureTrail(this.args.route, context)
        : currentFeatureTrail(context)
      )?.crumbs ?? [];
    return crumbs.at(-1)?.label === this.args.label
      ? crumbs.slice(0, -1)
      : crumbs;
  }

  <template>
    <DBreadcrumbsItem @label={{i18n "admin_title"}} @path="/admin" />
    {{#each this.trail as |crumb|}}
      <DBreadcrumbsItem @label={{crumb.label}} @path={{crumb.path}} />
    {{/each}}
    {{#if @label}}
      <DBreadcrumbsItem @label={{@label}} @path={{@path}} />
    {{/if}}
  </template>
}
