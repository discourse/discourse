import Component from "@glimmer/component";
import DAsyncContent from "discourse/ui-kit/d-async-content";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";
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
    <section class="discourse-adplugin__dfp-category-targeting">
      <DPageSubheader
        @descriptionLabel={{i18n
          "admin.adplugin.dfp_settings.category_targeting_description"
        }}
        @titleLabel={{i18n
          "admin.adplugin.dfp_settings.category_targeting_title"
        }}
      >
        <:actions as |actions|>
          <actions.Primary
            @icon="plus"
            @label="admin.adplugin.dfp_settings.add"
            @route="adminPlugins.show.dfpSettings.new"
            @routeModels={{PLUGIN_ID}}
          />
        </:actions>
      </DPageSubheader>

      <DAsyncContent @asyncData={{loadDfpCategorySettings}}>
        <:content as |settings|>
          <DfpCategorySettingsPanel @settings={{settings}} />
        </:content>
      </DAsyncContent>
    </section>
  </template>
}
