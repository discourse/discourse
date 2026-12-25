import Component from "@glimmer/component";
import { service } from "@ember/service";
import AdminFeatureItemHeader from "discourse/admin/components/admin-feature-item-header";
import AdminFeatureTab from "discourse/admin/components/admin-feature-tab";
import { tabNameInFeature } from "discourse/admin/lib/admin-ia-breadcrumbs";
import { featureTabUrl } from "discourse/admin/lib/admin-ia-feature-route";
import { currentFeatureTrail } from "discourse/admin/lib/admin-ia-feature-trail";
import { tabSettings } from "discourse/admin/lib/admin-ia-registry";
import DBreadcrumbsContainer from "discourse/ui-kit/d-breadcrumbs-container";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import { HEADLESS_ACTIONS } from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

/**
 * Today's page a feature tab opens (a plugin page) renders inside that
 * feature's header and tabs. Yields whether it does, so the page can drop its
 * own header. Detail pages under a tab (new and edit pages, headless today)
 * show the feature's breadcrumbs instead of the header.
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

  // A new or edit page under a tab is headless (DPageHeader), so it shows the
  // feature's breadcrumbs on their own, as AdminDetailPage does for core's
  // detail pages; the page's own crumbs (its list) follow them.
  get showDetailCrumbs() {
    const { feature } = this;
    if (!feature || feature.ownPage) {
      return false;
    }
    const segments = this.router.currentRouteName?.split(".") ?? [];
    return HEADLESS_ACTIONS.some((action) => segments.includes(action));
  }

  // The feature's crumbs lead the page's own. A page under a tab gets the
  // tab's too.
  get trail() {
    const { feature } = this;
    const label =
      !feature.ownPage && tabNameInFeature(feature.item, feature.tab);
    return {
      key: feature.key,
      endsHere: feature.ownPage,
      crumbs: label
        ? [...feature.crumbs, { label, path: featureTabUrl(feature) }]
        : feature.crumbs,
    };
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
      this.router.currentRoute?.name !== "adminPlugins.show.settings"
    ) {
      return;
    }
    return {
      ...feature,
      key: `${feature.item.id}/${feature.tab.id}`,
      settings: tabSettings(feature.item, feature.tab),
    };
  }

  <template>
    {{#if this.feature}}
      {{! Keyed, as crumbs register in render order }}
      {{#each (array this.trail) key="key" as |trail|}}
        <DBreadcrumbsItem
          @label={{i18n "admin_title"}}
          @leadsTrail={{true}}
          @path="/admin"
        />
        {{#each trail.crumbs key="path" as |crumb|}}
          <DBreadcrumbsItem
            @endsTrail={{trail.endsHere}}
            @label={{crumb.label}}
            @leadsTrail={{true}}
            @path={{crumb.path}}
          />
        {{/each}}
      {{/each}}
      <div class="admin-feature-item" data-feature-id={{this.feature.item.id}}>
        <AdminFeatureItemHeader
          @activeTabId={{this.feature.tab.id}}
          @headerActionComponent={{@headerActionComponent}}
          @item={{this.feature.item}}
          @section={{this.feature.section}}
          @shouldDisplay={{if this.feature.ownPage true}}
          @takesTabActions={{this.feature.ownPage}}
        />
        {{#if this.settingsTab}}
          {{! Keyed, so another plugin's settings get a form of their own }}
          {{#each (array this.settingsTab) key="key" as |settingsTab|}}
            <AdminFeatureTab
              @item={{settingsTab.item}}
              @settings={{settingsTab.settings}}
              @tab={{settingsTab.tab}}
            />
          {{/each}}
        {{else if this.feature.ownPage}}
          {{! The tab's own page sits in the same tab layout as core tabs. It
              drops its subheader's title (the feature header names it) but
              keeps its description: it says how to use the page (webhook
              URLs, Learn more), which the feature's description doesn't }}
          <div class="admin-feature-tab">
            <div class="admin-feature-tab__page-embed --own-page">
              {{yield true}}
            </div>
          </div>
        {{else}}
          {{#if this.showDetailCrumbs}}
            <div class="admin-detail-page__breadcrumbs">
              <DBreadcrumbsContainer />
            </div>
          {{/if}}
          {{yield true}}
        {{/if}}
      </div>
    {{else}}
      {{yield false}}
    {{/if}}
  </template>
}
