import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { get } from "@ember/object";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import {
  canPostAgainAt,
  formatCooldownTime,
  formatCountdown,
  formatSlowModeGroups,
  isRestrictedBySlowMode,
  remainingCooldownSeconds,
} from "discourse/helpers/slow-mode";
import { formatShortcut } from "discourse/lib/shortcut-format";
import { applyValueTransformer } from "discourse/lib/transformer";
import DButton from "discourse/ui-kit/d-button";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";

export default class ComposerSaveButton extends Component {
  @service capabilities;
  @service composer;
  @service currentUser;

  @tracked nowMs = Date.now();

  shortcut = formatShortcut("mod+enter");

  syncCooldownTimer = modifier((_element, [active]) => {
    if (!active) {
      return;
    }

    const timer = setInterval(() => {
      this.nowMs = Date.now();
    }, 1000);

    return () => clearInterval(timer);
  });

  get composerTopic() {
    return this.composer?.model?.topic;
  }

  get slowModeSeconds() {
    return this.composerTopic
      ? get(this.composerTopic, "slow_mode_seconds")
      : 0;
  }

  get userLastPostedAt() {
    return this.composerTopic
      ? get(this.composerTopic, "user_last_posted_at")
      : null;
  }

  get isSlowModeReply() {
    if (
      !this.composer?.model?.replyingToTopic ||
      !this.currentUser ||
      this.currentUser.staff ||
      !this.composerTopic
    ) {
      return false;
    }

    return this.slowModeSeconds > 0 && !get(this.composerTopic, "closed");
  }

  get isSlowModeRestricted() {
    if (!this.isSlowModeReply) {
      return false;
    }

    get(this.composerTopic, "slow_mode_restricted");
    get(this.composerTopic, "slow_mode_allowed_groups");
    return isRestrictedBySlowMode(this.composerTopic, this.currentUser);
  }

  get cooldownRemainingSeconds() {
    if (!this.isSlowModeReply || this.isSlowModeRestricted) {
      return 0;
    }

    void this.nowMs;
    return remainingCooldownSeconds(
      this.currentUser,
      this.slowModeSeconds,
      this.userLastPostedAt,
      Date.now()
    );
  }

  get isSlowModeCooldown() {
    return this.cooldownRemainingSeconds > 0;
  }

  get isDisabled() {
    return Boolean(
      this.args.disabled || this.isSlowModeCooldown || this.isSlowModeRestricted
    );
  }

  get icon() {
    if (this.isSlowModeCooldown) {
      return "hourglass-start";
    }

    return this.args.icon;
  }

  get slowModeCountdownLabel() {
    if (!this.isSlowModeCooldown) {
      return null;
    }

    return i18n("composer.slow_mode.reply_in", {
      countdown: formatCountdown(this.cooldownRemainingSeconds),
    });
  }

  get translatedTitle() {
    if (this.isSlowModeRestricted) {
      const groups = formatSlowModeGroups(
        get(this.composerTopic, "slow_mode_allowed_groups")
      );
      if (groups) {
        return i18n("composer.slow_mode.restricted_tooltip", { groups });
      }
      return i18n("composer.slow_mode.restricted_tooltip_certain_groups");
    }

    if (this.isSlowModeCooldown) {
      const canPostAt = canPostAgainAt(
        this.userLastPostedAt,
        this.slowModeSeconds
      );
      return i18n("composer.slow_mode.cooldown_tooltip", {
        time: formatCooldownTime(canPostAt, {
          timezone: this.currentUser?.user_option?.timezone,
        }),
      });
    }

    if (!this.capabilities.hasKeyboard) {
      return;
    }

    return i18n("composer.submit_shortcut_title", {
      shortcut: this.shortcut.label,
    });
  }

  get label() {
    return applyValueTransformer("composer-save-button-label", this.args.label);
  }

  <template>
    <DButton
      aria-keyshortcuts={{if this.capabilities.hasKeyboard this.shortcut.aria}}
      class={{dConcatClass
        "btn-primary create"
        (if @disableSubmit "disabled")
        (if this.isSlowModeCooldown "--slow-mode-wait")
      }}
      ...attributes
      @action={{@action}}
      @disabled={{this.isDisabled}}
      @forwardEvent={{@forwardEvent}}
      @icon={{this.icon}}
      @label={{unless this.slowModeCountdownLabel this.label}}
      @translatedLabel={{this.slowModeCountdownLabel}}
      @translatedTitle={{this.translatedTitle}}
      {{this.syncCooldownTimer this.isSlowModeCooldown}}
    />
  </template>
}
