import Component from "@glimmer/component";
import { service } from "@ember/service";
import AdminFeatureItemHeader from "discourse/admin/components/admin-feature-item-header";
import AdminFeatureTab from "discourse/admin/components/admin-feature-tab";
import { currentFeatureTrail } from "discourse/admin/lib/admin-ia-feature-trail";
import { tabSettings } from "discourse/admin/lib/admin-ia-registry";

/**
 * Today's page a feature tab opens (a plugin page) renders inside that
 * feature's header and tabs. Yields whether it does, so the page can drop its
 * own header. Detail pages under a tab keep the trail but not the header.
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
    return { ...feature, settings: tabSettings(feature.item, feature.tab) };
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
              {{yield true}}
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
