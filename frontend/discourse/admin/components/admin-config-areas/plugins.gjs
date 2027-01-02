import AdminPluginsList from "discourse/admin/components/admin-plugins-list";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import DFilterControls from "discourse/ui-kit/d-filter-controls";
import { i18n } from "discourse-i18n";

const SEARCHABLE_PROPS = ["nameTitleized", "author", "about"];

function dropdownOptions() {
  return [
    { value: "all", label: i18n("admin.plugins.filters.all") },
    {
      value: "enabled",
      label: i18n("admin.plugins.filters.enabled"),
      filterFn: (item) => item.enabled,
    },
    {
      value: "disabled",
      label: i18n("admin.plugins.filters.disabled"),
      filterFn: (item) => !item.enabled,
    },
    {
      value: "preinstalled",
      label: i18n("admin.plugins.filters.preinstalled"),
      filterFn: (item) =>
        item.url?.includes("/discourse/discourse/tree/main/plugins/"),
    },
  ];
}

// Installed plugins with their filters. `@plugins` are AdminPlugin models.
const AdminConfigAreasPlugins = <template>
  <PluginOutlet
    @name="admin-above-plugins-index"
    @outletArgs={{lazyHash model=@plugins}}
  />

  {{#if @plugins.length}}
    <DFilterControls
      @array={{@plugins}}
      @dropdownOptions={{(dropdownOptions)}}
      @inputPlaceholder={{i18n "admin.plugins.filters.search_placeholder"}}
      @noResultsMessage={{i18n "admin.plugins.filters.no_results"}}
      @searchableProps={{SEARCHABLE_PROPS}}
      @textFilterQueryParam="filter"
    >
      <:content as |filteredPlugins|>
        <AdminPluginsList @plugins={{filteredPlugins}} />
      </:content>
    </DFilterControls>
  {{else}}
    <p>{{i18n "admin.plugins.none_installed"}}</p>
  {{/if}}

  <span>
    <PluginOutlet
      @name="admin-below-plugins-index"
      @outletArgs={{lazyHash model=@plugins}}
    />
  </span>
</template>;

export default AdminConfigAreasPlugins;
