import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import ShowUserNotes from "../../components/show-user-notes.gjs";
import { showUserNotes } from "../../lib/user-notes.js";

export default class ShowNotesOnProfile extends Component {
  static shouldRender(args, { siteSettings, currentUser }) {
    return (
      siteSettings.user_notes_enabled &&
      currentUser?.staff &&
      !siteSettings.user_profile_redesign
    );
  }

  @service store;

  @tracked
  userNotesCount =
    this.args.model.user_notes_count ||
    this.args.model.custom_fields?.user_notes_count ||
    0;

  @action
  showUserNotes() {
    showUserNotes(
      this.store,
      this.args.model.id,
      (count) => (this.userNotesCount = count)
    );
  }

  <template>
    <li class="user-profile-controls-outlet show-notes-on-profile">
      <ShowUserNotes
        @count={{this.userNotesCount}}
        @iconOnly={{true}}
        @show={{this.showUserNotes}}
        @username={{@model.username}}
      />
    </li>
  </template>
}
