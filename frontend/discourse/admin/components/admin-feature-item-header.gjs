import Component from "@glimmer/component";
import Helper from "@ember/component/helper";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import AdminFeatureFavorite from "discourse/admin/components/admin-feature-favorite";
import AdminFeatureModeratorBadge from "discourse/admin/components/admin-feature-moderator-badge";
import AdminFeatureToggle from "discourse/admin/components/admin-feature-toggle";
import {
  featureUrl,
  leavesAdmin,
  opensElsewhere,
} from "discourse/admin/lib/admin-ia-destination";
import { tabLinkParams } from "discourse/admin/lib/admin-ia-forms";
import {
  needsSetupFirst,
  toggleSettingFor,
} from "discourse/lib/admin-ia-sections";
import getURL from "discourse/lib/get-url";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DNavItem from "discourse/ui-kit/d-nav-item";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";

class tabQuery extends Helper {
  @service router;

  compute([item, tab]) {
    const { params, queryParams } = this.router.currentRoute ?? {};
    return tabLinkParams(item, tab, params?.tab_id, queryParams);
  }
}

// A feature that is one page has no tabs to pick from.
function singlePage(tabs) {
  return (tabs ?? []).length < 2;
}

// Where the open tab's own actions show (DPageSubheader).
class TabActions extends Component {
  @service pageHeaderActions;

  register = modifier((element) => {
    this.pageHeaderActions.slot = element;
    return () => {
      if (this.pageHeaderActions.slot === element) {
        this.pageHeaderActions.slot = null;
      }
    };
  });

  <template>
    <div class="admin-feature-item__tab-actions" {{this.register}}></div>
  </template>
}

// The open tab owns the page's primary action (Add, New draft…), so a
// plugin's header actions show as secondary buttons.
function secondaryActions(actions) {
  return { ...actions, Primary: actions.Default };
}

// Outside the feature's own route (`@section` given: the header frames a page
// a tab opens), in-place tabs link with the feature and tab ids; `@activeTabId` marks
// the tab owning the framed page. `@takesTabActions` shows the tab's actions
// here, after the ones every tab has. Without `@breadcrumbs` the header shows the
// trail registered elsewhere (AdminFeatureBreadcrumbs).
const AdminFeatureItemHeader = <template>
  <DPageHeader
    @descriptionLabel={{@item.description}}
    @hideTabs={{or @hideTabs (singlePage @item.tabs)}}
    @shouldDisplay={{@shouldDisplay}}
  >
    <:breadcrumbs>
      {{#if @breadcrumbs}}
        <DBreadcrumbsItem
          @label={{i18n "admin_title"}}
          @leadsTrail={{true}}
          @path="/admin"
        />
        {{#each @breadcrumbs as |crumb|}}
          <DBreadcrumbsItem
            @label={{crumb.label}}
            @leadsTrail={{true}}
            @path={{crumb.path}}
          />
        {{/each}}
      {{/if}}
    </:breadcrumbs>
    <:title>
      <span class="admin-feature-item__name">{{@item.name}}</span>
      <AdminFeatureModeratorBadge @item={{@item}} />
    </:title>
    <:actions as |actions|>
      {{! Rendered per setting: the header stays from one feature to the next,
        and the switch loads its state once. }}
      {{#let (toggleSettingFor @item.id) as |setting|}}
        {{#if setting}}
          <AdminFeatureToggle
            @name={{@item.name}}
            @setting={{setting}}
            @setupUrl={{if (needsSetupFirst @item) (getURL (featureUrl @item))}}
          />
        {{/if}}
      {{/let}}
      <AdminFeatureFavorite @actions={{actions}} />
      {{#if @headerActionComponent}}
        <@headerActionComponent @actions={{secondaryActions actions}} />
      {{/if}}
      {{#if @takesTabActions}}
        <TabActions />
      {{/if}}
    </:actions>
    <:tabs>
      {{#each @item.tabs as |tab|}}
        {{#if (opensElsewhere @item tab)}}
          {{! A tab whose page is elsewhere links to its route with all the
            route's models (an AI module's editor needs the plugin and the module) }}
          <DNavItem
            class="admin-feature-item__tab --elsewhere"
            data-tab-id={{tab.id}}
            @currentWhen={{eq tab.id @activeTabId}}
            @i18nLabel={{tab.name}}
            @icon={{if (leavesAdmin tab) "arrow-right"}}
            @models={{tab.routeModels}}
            @path={{tab.href}}
            @route={{unless tab.href tab.route}}
          />
        {{else if @section}}
          <DNavItem
            class="admin-feature-item__tab"
            data-tab-id={{tab.id}}
            @currentWhen={{eq tab.id @activeTabId}}
            @i18nLabel={{tab.name}}
            @models={{array @item.id tab.id}}
            @route="adminFeatures.item.tab"
          />
        {{else}}
          {{! With all the route's models too: one left out would come from the
            current route, which may already be another page's }}
          <DNavItem
            class="admin-feature-item__tab"
            data-tab-id={{tab.id}}
            @i18nLabel={{tab.name}}
            @models={{array @item.id tab.id}}
            @query={{tabQuery @item tab}}
            @route="adminFeatures.item.tab"
          />
        {{/if}}
      {{/each}}
    </:tabs>
  </DPageHeader>
</template>;

export default AdminFeatureItemHeader;
