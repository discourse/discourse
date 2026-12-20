import Component from "@glimmer/component";
import { service } from "@ember/service";
import UserFields from "discourse/admin/components/admin-config-areas/user-fields";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";

// Spike: People › Users › User fields is today's user fields list.
export default class AdminFeatureUserFields extends Component {
  @service adminUserFields;

  <template>
    <DPageSubheader @hideActions={{not this.adminUserFields.userFields.length}}>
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
