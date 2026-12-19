import Helper from "@ember/component/helper";
import { service } from "@ember/service";
import AdminFeatureModeratorBadge from "discourse/admin/components/admin-feature-moderator-badge";
import AdminFeatureToggle from "discourse/admin/components/admin-feature-toggle";
import {
  leavesAdmin,
  opensElsewhere,
} from "discourse/admin/lib/admin-ia-destination";
import { toggleSettingFor } from "discourse/admin/lib/admin-ia-toggles";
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

// A feature that is one page has no tabs to pick from.
function singlePage(tabs) {
  return (tabs ?? []).length < 2;
}

const AdminFeatureItemHeader = <template>
  <DPageHeader
    @descriptionLabel={{@item.description}}
    @hideTabs={{singlePage @item.tabs}}
    @titleLabel={{@item.name}}
  >
    <:breadcrumbs>
      <DBreadcrumbsItem @label={{i18n "admin_title"}} @path="/admin" />
      {{#each @breadcrumbs as |crumb|}}
        <DBreadcrumbsItem @label={{crumb.label}} @path={{crumb.path}} />
      {{/each}}
    </:breadcrumbs>
    <:actions>
      <AdminFeatureModeratorBadge @item={{@item}} />
      <AdminFeatureToggle
        @name={{@item.name}}
        @setting={{toggleSettingFor @item.id}}
      />
    </:actions>
    <:tabs>
      {{#each @item.tabs as |tab|}}
        {{#if (opensElsewhere @item tab)}}
          <DNavItem
            class="admin-feature-item__tab --elsewhere"
            data-tab-id={{tab.id}}
            @i18nLabel={{tab.name}}
            @icon={{if (leavesAdmin tab) "arrow-right"}}
            @path={{elsewhereHref tab}}
          />
        {{else}}
          <DNavItem
            class="admin-feature-item__tab"
            data-tab-id={{tab.id}}
            @i18nLabel={{tab.name}}
            @route="adminFeatures.item.tab"
            @routeParam={{tab.id}}
          />
        {{/if}}
      {{/each}}
    </:tabs>
  </DPageHeader>
</template>;

export default AdminFeatureItemHeader;
