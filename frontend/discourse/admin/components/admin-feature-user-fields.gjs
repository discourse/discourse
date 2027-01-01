import Component from "@glimmer/component";
import { service } from "@ember/service";
import UserFields from "discourse/admin/components/admin-config-areas/user-fields";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

/**
 * Today's user fields list (/admin/config/user-fields) in the User fields
 * feature tab.
 */
export default class AdminFeatureUserFields extends Component {
  @service adminUserFields;

  <template>
    <DPageSubheader
      @descriptionLabel={{i18n "admin.config.user_fields.header_description"}}
      @hideHeaderActions={{not this.adminUserFields.userFields.length}}
      @titleLabel={{i18n "admin.config.user_fields.title"}}
    >
      <:actions as |actions|>
        <actions.Primary
          @label="admin.user_fields.add"
          @route="adminUserFieldNew"
        />
      </:actions>
    </DPageSubheader>
    <div class="user-fields">
      <UserFields />
    </div>
  </template>
}
