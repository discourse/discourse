import Component from "@glimmer/component";
import { service } from "@ember/service";
import FlagsSwitch from "discourse/admin/components/admin-config-areas/flags-switch";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

// Spike: Moderation › Flags is today's flags list, with its Add action.
export default class AdminFeatureFlags extends Component {
  @service site;
  @service siteSettings;

  get addFlagDisabled() {
    return (
      this.site.flagTypes.filter((flag) => !flag.system).length >=
      this.siteSettings.custom_flags_limit
    );
  }

  <template>
    <DPageSubheader @titleLabel={{i18n "admin.config.flags.title"}}>
      <:actions as |actions|>
        <actions.Primary
          class="admin-flags__header-add-flag"
          @disabled={{this.addFlagDisabled}}
          @label="admin.config_areas.flags.add"
          @route="adminConfig.flags.new"
          @title="admin.config_areas.flags.add"
        />
      </:actions>
    </DPageSubheader>
    <FlagsSwitch />
  </template>
}
