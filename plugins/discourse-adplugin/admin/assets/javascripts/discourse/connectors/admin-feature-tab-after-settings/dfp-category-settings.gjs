import Component from "@glimmer/component";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import DAsyncContent from "discourse/ui-kit/d-async-content";
import DButton from "discourse/ui-kit/d-button";
import DfpCategorySettingsPanel from "discourse/plugins/discourse-adplugin/admin/components/dfp-category-settings-panel";
import {
  loadDfpCategorySettings,
  PLUGIN_ID,
} from "discourse/plugins/discourse-adplugin/admin/lib/dfp-settings";

// The admin navigation's DFP / GAM tab: per-category targeting follows the
// global settings it overrides.
export default class DfpCategorySettings extends Component {
  static shouldRender(args) {
    return args.item?.id === "ads" && args.tab?.id === "dfp-gam";
  }

  <template>
    <DAsyncContent @asyncData={{loadDfpCategorySettings}}>
      <:content as |settings|>
        <AdminConfigAreaCard
          class="discourse-adplugin__dfp-category-targeting"
          @description="admin.adplugin.dfp_settings.category_targeting_description"
          @heading="admin.adplugin.dfp_settings.category_targeting_title"
        >
          <:headerAction>
            {{! An empty list's call to action adds the first entry }}
            {{#if settings.length}}
              <DButton
                class="btn-default btn-small discourse-adplugin__dfp-category-add"
                @icon="plus"
                @label="admin.adplugin.dfp_settings.add"
                @route="adminPlugins.show.dfpSettings.new"
                @routeModels={{PLUGIN_ID}}
              />
            {{/if}}
          </:headerAction>
          <:content>
            <DfpCategorySettingsPanel @settings={{settings}} />
          </:content>
        </AdminConfigAreaCard>
      </:content>
    </DAsyncContent>
  </template>
}
