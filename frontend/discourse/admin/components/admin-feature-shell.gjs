import Component from "@glimmer/component";
import { service } from "@ember/service";
import { currentFeatureTrail } from "discourse/admin/components/admin-feature-breadcrumbs";
import AdminFeatureItemHeader from "discourse/admin/components/admin-feature-item-header";

/**
 * Spike: today's page a feature tab opens (a plugin page, a report) renders
 * inside that feature's header and tabs. Yields whether it does, so the page
 * can drop its own header. A tab whose page is an edit page (headless today)
 * still shows the header; detail pages under a tab stay headless.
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
          @activeTabId={{this.feature.tab.id}}
          @breadcrumbs={{this.feature.crumbs}}
          @headerActionComponent={{@headerActionComponent}}
          @item={{this.feature.item}}
          @section={{this.feature.section}}
          @shouldDisplay={{if this.feature.ownPage true}}
        />
        {{yield true}}
      </div>
    {{else}}
      {{yield false}}
    {{/if}}
  </template>
}
