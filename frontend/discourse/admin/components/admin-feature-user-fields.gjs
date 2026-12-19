import UserFields from "discourse/admin/components/admin-config-areas/user-fields";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

/**
 * Today's user fields list (/admin/config/user-fields) in the User fields
 * feature tab.
 */
const AdminFeatureUserFields = <template>
  <DPageSubheader
    @descriptionLabel={{i18n "admin.config.user_fields.header_description"}}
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
</template>;

export default AdminFeatureUserFields;
