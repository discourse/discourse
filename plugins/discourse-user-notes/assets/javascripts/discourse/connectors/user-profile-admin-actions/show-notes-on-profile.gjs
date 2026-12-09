import ShowUserNotes from "../../components/show-user-notes.gjs";
import ShowNotesOnProfile from "../user-profile-controls/show-notes-on-profile.gjs";

export default class ShowNotesOnProfileAdminActions extends ShowNotesOnProfile {
  static shouldRender(args, { siteSettings, currentUser }) {
    return (
      siteSettings.user_notes_enabled &&
      currentUser?.staff &&
      siteSettings.user_profile_redesign
    );
  }

  <template>
    <li class="show-notes-on-profile">
      <ShowUserNotes
        @count={{this.userNotesCount}}
        @iconOnly={{true}}
        @show={{this.showUserNotes}}
        @username={{@model.username}}
      />
    </li>
  </template>
}
