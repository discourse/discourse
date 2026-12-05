import Component from "@glimmer/component";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

export default class ShowUserNotes extends Component {
  get label() {
    if (this.args.count > 0) {
      return i18n("user_notes.show", { count: this.args.count });
    } else {
      return i18n("user_notes.title");
    }
  }

  get labelForUser() {
    if (this.args.count > 0) {
      return i18n("user_notes.show_for_user", {
        count: Number(this.args.count),
        username: this.args.username,
      });
    } else {
      return i18n("user_notes.title_for_user", {
        username: this.args.username,
      });
    }
  }

  <template>
    <DButton
      class="btn-default show-user-notes-btn"
      @action={{@show}}
      @icon="pen-to-square"
      @translatedAriaLabel={{if @iconOnly this.labelForUser}}
      @translatedLabel={{unless @iconOnly this.label}}
      @translatedTitle={{if @iconOnly this.labelForUser}}
    />
  </template>
}
