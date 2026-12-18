import Component from "@glimmer/component";
import { service } from "@ember/service";
import { opensElsewhere } from "discourse/admin/lib/admin-ia-destination";
import { adminIaForm } from "discourse/admin/lib/admin-ia-forms";
import DNavItem from "discourse/ui-kit/d-nav-item";
import { i18n } from "discourse-i18n";

// Spike: a tool's tabs: its lists, named with their count once known, then
// Settings. Lists that still open today's page are marked.
export default class AdminFeatureTabs extends Component {
  @service adminFeatureLists;
  @service router;

  // The list on screen reports its own count, so only the others are loaded.
  constructor() {
    super(...arguments);
    const { item, page } = this.args;
    const shown = this.router.currentRoute?.params?.tab_id;
    for (const tab of page.listTabs) {
      const count = adminIaForm(item, tab)?.count;
      if (count && tab.id !== shown) {
        this.adminFeatureLists.loadCount(`${item.id}/${tab.id}`, count);
      }
    }
  }

  get tabs() {
    const { item, page } = this.args;
    const lists = page.listTabs.map((tab) => {
      const count = this.adminFeatureLists.count(`${item.id}/${tab.id}`);
      return {
        ...tab,
        label:
          count === undefined
            ? tab.name
            : i18n("admin.new_navigation.page.tab_count", {
                name: tab.name,
                count,
              }),
        elsewhere: opensElsewhere(item, tab),
        routeParam: tab.routeModels?.[0],
      };
    });
    const { settingsTab } = page;
    return settingsTab
      ? [...lists, { ...settingsTab, label: settingsTab.name }]
      : lists;
  }

  <template>
    {{#each this.tabs key="id" as |tab|}}
      {{#if tab.elsewhere}}
        <DNavItem
          class="admin-feature-item__tab --elsewhere"
          data-tab-id={{tab.id}}
          @i18nLabel={{tab.label}}
          @path={{tab.href}}
          @route={{tab.route}}
          @routeParam={{tab.routeParam}}
        />
      {{else}}
        <DNavItem
          class="admin-feature-item__tab"
          data-tab-id={{tab.id}}
          @i18nLabel={{tab.label}}
          @route="adminFeatures.item.tab"
          @routeParam={{tab.id}}
        />
      {{/if}}
    {{/each}}
  </template>
}
