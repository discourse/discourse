import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { hash } from "@ember/helper";
import { action, get } from "@ember/object";
import { service } from "@ember/service";
import IgnoreDurationModal from "discourse/components/modal/ignore-duration-with-username";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

const NORMAL = "normal";
const MUTED = "mute";
const IGNORED = "ignore";

/**
 * Picks how much the current user hears from another user. Ignoring asks for how long in a
 * dialog, and is only shown as held once that dialog is confirmed.
 */
export default class UserNotificationLevel extends Component {
  @service modal;

  /** The last saved level and its user, since saving doesn't update the user's own fields. */
  @tracked _saved = null;

  /** @returns {string} the level held for the user: `"normal"`, `"mute"` or `"ignore"` */
  get level() {
    const { user } = this.args;

    if (this._saved?.user === user) {
      return this._saved.level;
    } else if (get(user, "ignored")) {
      return IGNORED;
    } else if (get(user, "muted")) {
      return MUTED;
    } else {
      return NORMAL;
    }
  }

  @cached
  get options() {
    const options = [
      {
        id: NORMAL,
        icon: "bell",
        name: i18n("user.user_notifications.normal_option"),
        description: i18n("user.user_notifications.normal_option_title"),
      },
      {
        id: MUTED,
        icon: "bell-slash",
        name: i18n("user.user_notifications.mute_option"),
        description: i18n("user.user_notifications.mute_option_title"),
      },
    ];

    if (get(this.args.user, "can_ignore_user")) {
      options.push({
        id: IGNORED,
        icon: "far-eye-slash",
        name: i18n("user.user_notifications.ignore_option"),
        description: i18n("user.user_notifications.ignore_option_title"),
      });
    }

    return options;
  }

  get heldOption() {
    return this.options.find(({ id }) => id === this.level);
  }

  get title() {
    return i18n("user.user_notifications.notification_level_for_user", {
      username: this.args.user.username,
      level: this.heldOption?.name,
    });
  }

  /** Picking "Ignored" while it is held asks again, to change for how long. */
  @action
  pick(level) {
    if (level === IGNORED) {
      this.#ignore();
    } else if (level !== this.level) {
      this.#save(level);
    }
  }

  #ignore() {
    const { user, onUserIgnored } = this.args;

    this.modal.show(IgnoreDurationModal, {
      model: {
        ignoredUsername: user.username,
        enableSelection: false,
        onUserIgnored: (username) => {
          this._saved = { user, level: IGNORED };
          onUserIgnored?.(username);
        },
      },
    });
  }

  async #save(level) {
    const { user, updateNotificationLevel } = this.args;

    try {
      await updateNotificationLevel({ level });
      this._saved = { user, level };
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <DSelect
      class="user-notifications-dropdown"
      title={{this.title}}
      ...attributes
      @clearMode="never"
      @descriptionField="description"
      @icon={{this.heldOption.icon}}
      @iconField="icon"
      @iconOnly={{true}}
      @identifier="user-notifications-dropdown"
      @onSelect={{this.pick}}
      @options={{this.options}}
      @texts={{hash
        ariaLabel=(i18n
          "user.user_notifications.notifications_from_user"
          username=@user.username
        )
      }}
      @value={{this.level}}
      @variant="static"
    />
  </template>
}
