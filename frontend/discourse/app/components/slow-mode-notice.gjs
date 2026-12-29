import Component from "@glimmer/component";
import { get } from "@ember/object";
import { trustHTML } from "@ember/template";
import {
  formatSlowModeEndDate,
  formatSlowModeGroups,
  intervalTextFromSeconds,
} from "discourse/helpers/slow-mode";
import DButton from "discourse/ui-kit/d-button";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

export default class SlowModeNotice extends Component {
  get slowModeSeconds() {
    return this.args.topic ? get(this.args.topic, "slow_mode_seconds") : 0;
  }

  get closed() {
    return this.args.topic ? get(this.args.topic, "closed") : false;
  }

  get cookedNotice() {
    return this.args.topic ? get(this.args.topic, "slow_mode_notice") : null;
  }

  get allowedGroups() {
    return (
      (this.args.topic && get(this.args.topic, "slow_mode_allowed_groups")) ||
      []
    );
  }

  get isRestricted() {
    return Boolean(
      this.args.topic && get(this.args.topic, "slow_mode_restricted")
    );
  }

  get enabledUntil() {
    return this.args.topic
      ? get(this.args.topic, "slow_mode_enabled_until")
      : null;
  }

  get hasGroupRestriction() {
    return this.allowedGroups.length > 0 || this.isRestricted;
  }

  get shouldShow() {
    return (
      this.slowModeSeconds > 0 &&
      !this.closed &&
      (Boolean(this.cookedNotice) || this.hasGroupRestriction)
    );
  }

  get canEdit() {
    return Boolean(this.args.user?.canManageTopic);
  }

  get intervalFact() {
    return i18n("topic.slow_mode_notice.one_post_every", {
      duration: intervalTextFromSeconds(this.slowModeSeconds),
    });
  }

  get groupsFact() {
    const groups = formatSlowModeGroups(this.allowedGroups);
    if (groups) {
      return i18n("topic.slow_mode_notice.members_can_reply", { groups });
    }

    return i18n("topic.slow_mode_notice.certain_groups_can_reply");
  }

  get endsFact() {
    if (!this.enabledUntil) {
      return i18n("topic.slow_mode_notice.until_turned_off");
    }

    return i18n("topic.slow_mode_notice.ends_on", {
      date: formatSlowModeEndDate(this.enabledUntil, {
        timezone: this.args.user?.user_option?.timezone,
      }),
    });
  }

  <template>
    {{#if this.shouldShow}}
      <div class="slow-mode-notice" role="note">
        <div class="slow-mode-notice__header">
          <span class="slow-mode-notice__title">
            {{dIcon "hourglass-start"}}
            {{i18n "topic.slow_mode_notice.title"}}
          </span>

          {{#if this.canEdit}}
            <div class="slow-mode-notice__actions">
              <DButton
                class="btn-flat btn-small slow-mode-notice__edit"
                @action={{@showTopicSlowModeUpdate}}
                @icon="pencil"
                @label="topic.slow_mode_notice.edit"
              />
            </div>
          {{/if}}
        </div>

        <ul class="slow-mode-notice__facts">
          <li class="slow-mode-notice__fact">
            {{dIcon "far-clock"}}
            {{this.intervalFact}}
          </li>

          {{#if this.hasGroupRestriction}}
            <li class="slow-mode-notice__fact --restricted">
              {{dIcon "users"}}
              {{this.groupsFact}}
            </li>
          {{/if}}

          <li class="slow-mode-notice__fact">
            {{dIcon "clock"}}
            {{this.endsFact}}
          </li>
        </ul>

        {{#if this.cookedNotice}}
          <div class="slow-mode-notice__message cooked">
            {{trustHTML this.cookedNotice}}
          </div>
        {{/if}}
      </div>
    {{/if}}
  </template>
}
