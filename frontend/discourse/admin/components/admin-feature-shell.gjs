import Component from "@glimmer/component";
import { service } from "@ember/service";
import { currentFeatureTrail } from "discourse/admin/components/admin-feature-breadcrumbs";
import AdminFeatureItemHeader from "discourse/admin/components/admin-feature-item-header";
import AdminFeaturePageOutlet from "discourse/admin/components/admin-feature-page-outlet";
import AdminFeatureTab from "discourse/admin/components/admin-feature-tab";
import { tabSettings } from "discourse/admin/lib/admin-ia-registry";
import DBreadcrumbsContainer from "discourse/ui-kit/d-breadcrumbs-container";
import { HEADLESS_ACTIONS } from "discourse/ui-kit/d-page-header";

/**
 * Spike: today's page a feature tab opens (a plugin page, a report) renders
 * inside that feature's header and tabs. Yields whether it does, so the page
 * can drop its own header, and whether the tab's layout spaces it. A tab whose
 * page is an edit page (headless today) still shows the header; detail pages
 * under a tab stay headless.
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

  // A plugin's settings page that stands for its feature's Settings tab (a
  // plugin redirecting there, or an old link) shows that tab, not today's
  // list of every plugin setting.
  get settingsTab() {
    const { feature } = this;
    if (
      !feature?.ownPage ||
      feature.tab.route ||
      feature.tab.href ||
      this.router.currentRouteName !== "adminPlugins.show.settings"
    ) {
      return;
    }
    return { ...feature, settings: tabSettings(feature.item, feature.tab) };
  }

  <template>
    {{#if this.feature}}
      <div class="admin-feature-item" data-feature-id={{this.feature.item.id}}>
        <AdminFeatureItemHeader
          @activeTabId={{this.feature.tab.id}}
          @headerActionComponent={{@headerActionComponent}}
          @item={{this.feature.item}}
          @section={{this.feature.section}}
          @shouldDisplay={{if this.feature.ownPage true}}
          @takesTabActions={{this.feature.ownPage}}
        />
        {{#if this.showDetailCrumbs}}
          <div class="admin-detail-page__breadcrumbs">
            <DBreadcrumbsContainer />
          </div>
        {{/if}}
        {{#if this.settingsTab}}
          <AdminFeatureTab
            @item={{this.settingsTab.item}}
            @settings={{this.settingsTab.settings}}
            @tab={{this.settingsTab.tab}}
          />
        {{else if this.feature.ownPage}}
          {{! The tab's own page sits in the same tab layout as core tabs. It
              drops its subheader's title (the feature header names it) but
              keeps its description: it says how to use the page (webhook
              URLs, Learn more), which the feature's description doesn't }}
          <div class="admin-feature-tab">
            <div class="admin-feature-tab__page-embed --own-page">
              <AdminFeaturePageOutlet
                @item={{this.feature.item}}
                @tab={{this.feature.tab}}
              >
                {{yield true true}}
              </AdminFeaturePageOutlet>
            </div>
          </div>
        {{else}}
          {{yield true}}
        {{/if}}
      </div>
    {{else}}
      {{yield false}}
    {{/if}}
  </template>
}
