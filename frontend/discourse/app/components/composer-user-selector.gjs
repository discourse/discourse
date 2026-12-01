import Component from "@glimmer/component";
import { hash } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import EmailGroupUserChooser from "discourse/select-kit/components/email-group-user-chooser";

export default class ComposerUserSelector extends Component {
  @service currentUser;

  focusOnInsert = modifier((element) => {
    if (this.#focusUsernames) {
      element.querySelector(".select-kit .select-kit-header").focus();
    }
  });

  #focusUsernames = this.args.focusTarget === "usernames";
  #groups = [];

  get splitRecipients() {
    const recipients = this.args.recipients;
    if (Array.isArray(recipients)) {
      return recipients;
    }
    return recipients ? recipients.split(",").filter(Boolean) : [];
  }

  @action
  updateRecipients(selected, content) {
    const newGroups = content
      .filter((group) => group.isGroup)
      .map((item) => item.id);
    this.#updateGroups(selected, newGroups);
    this.args.setRecipients?.(selected.join(","));
  }

  #updateGroups(selected, newGroups) {
    const groups = new Set();
    this.#groups.forEach((existing) => {
      if (selected.includes(existing)) {
        groups.add(existing);
      }
    });
    newGroups.forEach((newGroup) => {
      groups.add(newGroup);
    });
    this.#groups = Array.from(groups);
    this.args.setHasGroups?.(groups.size > 0);
  }

  <template>
    <div ...attributes {{this.focusOnInsert}}>
      <EmailGroupUserChooser
        @id="private-message-users"
        @onChange={{this.updateRecipients}}
        @options={{hash
          topicId=@topicId
          none="composer.users_placeholder"
          includeMessageableGroups=true
          allowEmails=this.currentUser.can_send_private_email_messages
          autoWrap=true
        }}
        @value={{this.splitRecipients}}
      />
    </div>
  </template>
}
