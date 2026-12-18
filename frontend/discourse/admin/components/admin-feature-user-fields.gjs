import UserFields from "discourse/admin/components/admin-config-areas/user-fields";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

// Spike: People › Users › User fields is today's user fields list.
const AdminFeatureUserFields = <template>
  <DPageSubheader @titleLabel={{i18n "admin.config.user_fields.title"}}>
    <:actions as |actions|>
      <actions.Primary
        @label="admin.user_fields.add"
        @route="adminUserFields.new"
      />
    </:actions>
  </DPageSubheader>
  <div class="user-fields">
    <UserFields />
  </div>
</template>;

export default AdminFeatureUserFields;
