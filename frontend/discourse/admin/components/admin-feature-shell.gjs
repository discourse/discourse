import Component from "@glimmer/component";
import { service } from "@ember/service";
import { currentFeatureTrail } from "discourse/admin/components/admin-feature-breadcrumbs";
import AdminFeatureItemHeader from "discourse/admin/components/admin-feature-item-header";
import DBreadcrumbsContainer from "discourse/ui-kit/d-breadcrumbs-container";
import { HEADLESS_ACTIONS } from "discourse/ui-kit/d-page-header";

/**
 * Spike: today's page a feature tab opens (a plugin page, a report) renders
 * inside that feature's header and tabs. Yields whether it does, so the page
 * can drop its own header. A tab whose page is an edit page (headless today)
 * still shows the header; detail pages under a tab stay headless.
 */
export default class AdminFeatureShell extends Component {
  @service currentUser;
  @service router;

  get feature() {
    return currentFeatureTrail({
      currentUser: this.currentUser,
      router: this.router,
    });
  }

  // A new/edit page under a tab is headless (DPageHeader), so it shows the
  // feature's breadcrumbs on their own, as AdminDetailPage does for core.
  get showDetailCrumbs() {
    if (!this.feature || this.feature.ownPage) {
      return false;
    }
    const segments = this.router.currentRouteName?.split(".") ?? [];
    return HEADLESS_ACTIONS.some((action) => segments.includes(action));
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
        {{#if this.showDetailCrumbs}}
          <div class="admin-detail-page__breadcrumbs">
            <DBreadcrumbsContainer />
          </div>
        {{/if}}
        {{yield true}}
      </div>
    {{else}}
      {{yield false}}
    {{/if}}
  </template>
}
