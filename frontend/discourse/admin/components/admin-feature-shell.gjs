import Component from "@glimmer/component";
import { service } from "@ember/service";
import { currentFeatureTrail } from "discourse/admin/components/admin-feature-breadcrumbs";
import AdminFeatureItemHeader from "discourse/admin/components/admin-feature-item-header";

/**
 * Spike: today's page a feature tab opens (a plugin page, a report) renders
 * inside that feature's header and tabs. Yields whether it does, so the page
 * can drop its own header.
 */
export default class AdminFeatureShell extends Component {
  @service currentUser;
  @service router;
  @service siteSettings;

  get feature() {
    return currentFeatureTrail({
      currentUser: this.currentUser,
      router: this.router,
      siteSettings: this.siteSettings,
    });
  }

  <template>
    {{#if this.feature}}
      <div class="admin-feature-item" data-feature-id={{this.feature.item.id}}>
        <AdminFeatureItemHeader
          @breadcrumbs={{this.feature.crumbs}}
          @headerActionComponent={{@headerActionComponent}}
          @item={{this.feature.item}}
          @section={{this.feature.section}}
        />
        {{yield true}}
      </div>
    {{else}}
      {{yield false}}
    {{/if}}
  </template>
}
