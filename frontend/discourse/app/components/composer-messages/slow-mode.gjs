import Component from "@glimmer/component";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import ComposerTipCloseButton from "discourse/components/composer-tip-close-button";
import {
  canPostAgainAt,
  durationTextFromSeconds,
  formatCooldownTime,
  formatSlowModeEndDate,
  formatSlowModeGroups,
  intervalTextFromSeconds,
} from "discourse/helpers/slow-mode";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

export default class SlowModeComposerMessage extends Component {
  @service currentUser;

  get timezone() {
    return this.currentUser?.user_option?.timezone;
  }

  get kind() {
    return this.args.message.kind;
  }

  get statusModifierClass() {
    if (this.kind === "wait") {
      return "--wait";
    }
    if (this.kind === "blocked") {
      return "--blocked";
    }
    return "--ok";
  }

  get statusIcon() {
    if (this.kind === "wait") {
      return "far-clock";
    }
    if (this.kind === "blocked") {
      return "comment-slash";
    }
    return "check";
  }

  get formattedGroups() {
    return formatSlowModeGroups(this.args.message.allowedGroups);
  }

  get statusText() {
    if (this.kind === "wait") {
      const canPostAt = canPostAgainAt(
        this.args.message.lastPostedAt,
        this.args.message.slowModeSeconds
      );
      return i18n("composer.slow_mode.cooldown_status", {
        time: formatCooldownTime(canPostAt, { timezone: this.timezone }),
      });
    }

    if (this.kind === "blocked") {
      if (this.formattedGroups) {
        return i18n("composer.slow_mode.restricted_status", {
          groups: this.formattedGroups,
        });
      }
      return i18n("composer.slow_mode.restricted_status_certain_groups");
    }

    return i18n("composer.slow_mode.can_post_status");
  }

  get statusDetail() {
    if (this.kind === "wait") {
      return i18n("composer.slow_mode.cooldown_detail");
    }

    if (this.kind === "blocked") {
      return i18n("composer.slow_mode.restricted_detail");
    }

    return i18n("composer.slow_mode.can_post_detail", {
      duration: durationTextFromSeconds(this.args.message.slowModeSeconds),
    });
  }

  get intervalRule() {
    return i18n("topic.slow_mode_notice.one_post_every", {
      duration: intervalTextFromSeconds(this.args.message.slowModeSeconds),
    });
  }

  get groupsRule() {
    if (this.formattedGroups) {
      return i18n("topic.slow_mode_notice.members_can_reply", {
        groups: this.formattedGroups,
      });
    }

    if (this.args.message.isRestricted) {
      return i18n("topic.slow_mode_notice.certain_groups_can_reply");
    }

    return null;
  }

  get endsRule() {
    if (!this.args.message.enabledUntil) {
      return null;
    }

    return i18n("topic.slow_mode_notice.ends_on", {
      date: formatSlowModeEndDate(this.args.message.enabledUntil, {
        timezone: this.timezone,
      }),
    });
  }

  <template>
    <ComposerTipCloseButton @action={{fn @closeMessage @message}} />

    <div class="composer-popup__content">
      <h3>
        {{dIcon "hourglass-start"}}
        {{i18n "composer.slow_mode.title"}}
      </h3>

      <p
        class={{dConcatClass
          "slow-mode-composer-message__status"
          this.statusModifierClass
        }}
      >
        {{dIcon this.statusIcon}}
        {{this.statusText}}
        <span class="slow-mode-composer-message__status-detail">
          {{this.statusDetail}}
        </span>
      </p>

      <p class="slow-mode-composer-message__rules">
        <span class="slow-mode-composer-message__rule">
          {{this.intervalRule}}
        </span>
        {{#if this.groupsRule}}
          <span class="slow-mode-composer-message__rule">
            {{this.groupsRule}}
          </span>
        {{/if}}
        {{#if this.endsRule}}
          <span class="slow-mode-composer-message__rule">
            {{this.endsRule}}
          </span>
        {{/if}}
      </p>

      {{#if @message.cookedNotice}}
        <div class="slow-mode-composer-message__notice cooked">
          {{trustHTML @message.cookedNotice}}
        </div>
      {{/if}}
    </div>
  </template>
}
