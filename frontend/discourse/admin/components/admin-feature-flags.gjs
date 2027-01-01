import Component from "@glimmer/component";
import { service } from "@ember/service";
import FlagsSwitch from "discourse/admin/components/admin-config-areas/flags-switch";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

/**
 * Today's flags list (/admin/config/flags) in the Flags feature tab.
 */
export default class AdminFeatureFlags extends Component {
  @service site;
  @service siteSettings;

  get addFlagButtonDisabled() {
    return (
      this.site.flagTypes.filter((flag) => !flag.system).length >=
      this.siteSettings.custom_flags_limit
    );
  }

  <template>
    <DPageSubheader
      @descriptionLabel={{i18n "admin.config.flags.header_description"}}
      @titleLabel={{i18n "admin.config.flags.title"}}
    >
      <:actions as |actions|>
        <actions.Primary
          class="admin-flags__header-add-flag"
          @disabled={{this.addFlagButtonDisabled}}
          @label="admin.config_areas.flags.add"
          @route="adminFlagNew"
          @title="admin.config_areas.flags.add"
        />
      </:actions>
    </DPageSubheader>
    <FlagsSwitch />
  </template>
}
