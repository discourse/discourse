import UserFields from "discourse/admin/components/admin-config-areas/user-fields";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";

// Spike: People › Users › User fields is today's user fields list.
const AdminFeatureUserFields = <template>
  <DPageSubheader>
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
