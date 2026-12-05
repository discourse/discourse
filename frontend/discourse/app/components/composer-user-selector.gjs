import Component from "@glimmer/component";
import { untrack } from "@glimmer/validator";
import { hash } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import { selectControl } from "discourse/lib/select-control";
import EmailGroupUserChooser from "discourse/select-kit/components/email-group-user-chooser";
import DSelectUser from "discourse/ui-kit/select/recipes/users/d-select-user";
import { i18n } from "discourse-i18n";

export default class ComposerUserSelector extends Component {
  @service currentUser;
  @service siteSettings;

  focusOnInsert = modifier((element) => {
    if (this.#focusUsernames) {
      // Focusing the select reads its state. Tracking that would focus it again on every change.
      untrack(() => selectControl(element)?.focus());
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
    // TODO (select-kit-replacement-cleanup): Only `type` remains once select-kit is removed.
    const newGroups = content
      .filter((group) => group.isGroup || group.type === "group")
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
      {{! TODO (select-kit-replacement-cleanup): Keep the picker switch until rollout completes. }}
      {{#if this.siteSettings.enable_new_select_controls}}
        <DSelectUser
          @emails={{this.currentUser.can_send_private_email_messages}}
          @id="private-message-users"
          @includeGroups="messageable"
          @listRecent={{false}}
          @multiple={{true}}
          @onChange={{this.updateRecipients}}
          @texts={{hash placeholder=(i18n "composer.users_placeholder")}}
          @topicId={{@topicId}}
          @value={{this.splitRecipients}}
        />
      {{else}}
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy picker after rollout. }}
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
      {{/if}}
    </div>
  </template>
}
