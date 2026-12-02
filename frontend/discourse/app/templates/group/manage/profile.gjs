import { fn } from "@ember/helper";
import GroupManageSaveButton from "discourse/components/group-manage-save-button";
import GroupsFormProfileFields from "discourse/components/groups-form-profile-fields";

export default <template>
  <form class="groups-form form-vertical">
    <GroupsFormProfileFields
      @model={{@controller.model}}
      @setDisableSave={{fn (mut @controller.saving)}}
    />
    <GroupManageSaveButton
      @disabled={{@controller.saving}}
      @model={{@controller.model}}
    />
  </form>
</template>
