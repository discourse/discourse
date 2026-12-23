import Helper from "@ember/component/helper";
import { service } from "@ember/service";
import AdminFeatureFavorite from "discourse/admin/components/admin-feature-favorite";
import AdminFeatureModeratorBadge from "discourse/admin/components/admin-feature-moderator-badge";
import AdminFeatureToggle from "discourse/admin/components/admin-feature-toggle";
import {
  leavesAdmin,
  opensElsewhere,
} from "discourse/admin/lib/admin-ia-destination";
import { featureTabUrl } from "discourse/admin/lib/admin-ia-feature-route";
import { tabLinkQueryParams } from "discourse/admin/lib/admin-ia-forms";
import { toggleSettingFor } from "discourse/admin/lib/admin-ia-plugin-features";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DNavItem from "discourse/ui-kit/d-nav-item";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

// A tab whose page is elsewhere links to it with all its route's models (an
// AI module's editor needs the plugin and the module).
class elsewhereHref extends Helper {
  @service router;

  compute([tab]) {
    return (
      tab.href ?? this.router.urlFor(tab.route, ...(tab.routeModels ?? []))
    );
  }
}

class tabQuery extends Helper {
  @service router;

  compute([item, tab]) {
    const { params, queryParams } = this.router.currentRoute ?? {};
    return tabLinkQueryParams(item, tab, params?.tab_id, queryParams);
  }
}

// A feature that is one page has no tabs to pick from.
function singlePage(tabs) {
  return (tabs ?? []).length < 2;
}

// The tab below owns the page's primary action (Add, New draft…), so a
// plugin's header actions show as secondary buttons.
function secondaryActions(actions) {
  return { ...actions, Primary: actions.Default };
}

function tabUrl(section, item, tab) {
  return featureTabUrl({ section, item, tab });
}

// Outside the feature's own route (`@section` given: the header frames a page
// a tab opens), in-place tabs link by URL; a route link would merge in that
// page's query params; `@activeTabId` marks the tab owning the framed page.
const AdminFeatureItemHeader = <template>
  <DPageHeader
    @descriptionLabel={{@item.description}}
    @hideTabs={{singlePage @item.tabs}}
    @shouldDisplay={{@shouldDisplay}}
    @titleLabel={{@item.name}}
  >
    <:breadcrumbs>
      <DBreadcrumbsItem @label={{i18n "admin_title"}} @path="/admin" />
      {{#each @breadcrumbs as |crumb|}}
        <DBreadcrumbsItem @label={{crumb.label}} @path={{crumb.path}} />
      {{/each}}
    </:breadcrumbs>
    <:actions as |actions|>
      {{#if @headerActionComponent}}
        <@headerActionComponent @actions={{secondaryActions actions}} />
      {{/if}}
      <AdminFeatureModeratorBadge @item={{@item}} />
      <AdminFeatureFavorite @actions={{actions}} />
      {{! Rendered per setting: the header stays from one feature to the next,
        and the switch loads its state once. }}
      {{#let (toggleSettingFor @item.id) as |setting|}}
        {{#if setting}}
          <AdminFeatureToggle @name={{@item.name}} @setting={{setting}} />
        {{/if}}
      {{/let}}
    </:actions>
    <:tabs>
      {{#each @item.tabs as |tab|}}
        {{#if (opensElsewhere @item tab)}}
          <DNavItem
            class="admin-feature-item__tab --elsewhere"
            data-tab-id={{tab.id}}
            @currentWhen={{eq tab.id @activeTabId}}
            @i18nLabel={{tab.name}}
            @icon={{if (leavesAdmin tab) "arrow-right"}}
            @path={{elsewhereHref tab}}
          />
        {{else if @section}}
          <DNavItem
            class="admin-feature-item__tab"
            data-tab-id={{tab.id}}
            @currentWhen={{eq tab.id @activeTabId}}
            @i18nLabel={{tab.name}}
            @path={{tabUrl @section @item tab}}
          />
        {{else}}
          <DNavItem
            class="admin-feature-item__tab"
            data-tab-id={{tab.id}}
            @i18nLabel={{tab.name}}
            @query={{tabQuery @item tab}}
            @route="adminFeatures.item.tab"
            @routeParam={{tab.id}}
          />
        {{/if}}
      {{/each}}
    </:tabs>
  </DPageHeader>
</template>;

export default AdminFeatureItemHeader;
