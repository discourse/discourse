import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action, get, setProperties } from "@ember/object";
import {
  durationTextFromSeconds,
  formatSlowModeEndDate,
  formatSlowModeGroups,
  intervalTextFromSeconds,
  isRestrictedBySlowMode,
  remainingCooldownSeconds,
} from "discourse/helpers/slow-mode";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { isTesting } from "discourse/lib/environment";
import Topic from "discourse/models/topic";
import DButton from "discourse/ui-kit/d-button";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

const REFRESH_INTERVAL_MS = 30_000;

export default class SlowModeInfo extends Component {
  @tracked nowMs = Date.now();

  #refreshTimer = null;

  constructor() {
    super(...arguments);
    if (!isTesting()) {
      this.#refreshTimer = setInterval(() => {
        this.nowMs = Date.now();
      }, REFRESH_INTERVAL_MS);
    }
  }

  willDestroy() {
    super.willDestroy(...arguments);
    if (this.#refreshTimer) {
      clearInterval(this.#refreshTimer);
      this.#refreshTimer = null;
    }
  }

  // `slow_mode_seconds` and `closed` are plain fields on the topic model, so they are
  // only tracked when read through `get`.
  get slowModeSeconds() {
    return this.args.topic ? get(this.args.topic, "slow_mode_seconds") : 0;
  }

  get closed() {
    return this.args.topic ? get(this.args.topic, "closed") : false;
  }

  get enabledUntil() {
    return this.args.topic
      ? get(this.args.topic, "slow_mode_enabled_until")
      : null;
  }

  get allowedGroups() {
    return (
      (this.args.topic && get(this.args.topic, "slow_mode_allowed_groups")) ||
      []
    );
  }

  get userLastPostedAt() {
    return this.args.topic ? get(this.args.topic, "user_last_posted_at") : null;
  }

  get showSlowModeNotice() {
    return this.slowModeSeconds > 0 && !this.closed;
  }

  get isStaff() {
    return Boolean(this.args.user?.staff);
  }

  get canManageTopic() {
    return Boolean(this.args.user?.canManageTopic);
  }

  get isRestricted() {
    if (!this.args.topic) {
      return false;
    }
    // Touch tracked plain fields via get so updates recompute this getter.
    get(this.args.topic, "slow_mode_restricted");
    get(this.args.topic, "slow_mode_allowed_groups");
    return isRestrictedBySlowMode(this.args.topic, this.args.user);
  }

  get cooldownSeconds() {
    void this.nowMs;
    return remainingCooldownSeconds(
      this.args.user,
      this.slowModeSeconds,
      this.userLastPostedAt,
      Date.now()
    );
  }

  get iconName() {
    return this.isRestricted ? "comment-slash" : "hourglass-start";
  }

  get intervalText() {
    return intervalTextFromSeconds(this.slowModeSeconds);
  }

  get mainText() {
    if (this.isStaff) {
      return i18n("topic.slow_mode_notice.heading", {
        duration: this.intervalText,
      });
    }

    if (this.isRestricted) {
      const groups = formatSlowModeGroups(this.allowedGroups);
      if (groups) {
        return i18n("topic.slow_mode_notice.restricted_heading", { groups });
      }
      return i18n("topic.slow_mode_notice.restricted_heading_certain_groups");
    }

    if (this.cooldownSeconds > 0) {
      return i18n("topic.slow_mode_notice.cooldown_heading", {
        time: durationTextFromSeconds(this.cooldownSeconds),
      });
    }

    return i18n("topic.slow_mode_notice.heading", {
      duration: this.intervalText,
    });
  }

  get detailText() {
    if (this.isStaff) {
      return this.#staffDetailText();
    }

    if (this.isRestricted) {
      return i18n("topic.slow_mode_notice.restricted_detail");
    }

    if (this.cooldownSeconds > 0) {
      return i18n("topic.slow_mode_notice.cooldown_detail", {
        duration: this.intervalText,
      });
    }

    if (this.args.user) {
      return i18n("topic.slow_mode_notice.member_can_post_detail");
    }

    return "";
  }

  @action
  editSlowMode() {
    this.args.showTopicSlowModeUpdate?.();
  }

  @action
  async disableSlowMode() {
    try {
      const response = await Topic.setSlowMode(this.args.topic.id, 0);
      setProperties(this.args.topic, {
        slow_mode_seconds: 0,
        slow_mode_enabled_until: null,
        slow_mode_allowed_groups: [],
        slow_mode_notice: null,
        slow_mode_notice_raw: null,
        slow_mode_restricted: false,
      });

      if (response?.can_create_post !== undefined && this.args.topic.details) {
        this.args.topic.details.set(
          "can_create_post",
          response.can_create_post
        );
      }
    } catch (error) {
      popupAjaxError(error);
    }
  }

  #staffDetailText() {
    const groups = formatSlowModeGroups(this.allowedGroups);
    const hasRestrictedGroups =
      this.allowedGroups.length > 0 ||
      Boolean(get(this.args.topic, "slow_mode_restricted"));
    const endsDate = this.enabledUntil
      ? formatSlowModeEndDate(this.enabledUntil, {
          includeTime: true,
          timezone: this.args.user?.user_option?.timezone,
        })
      : null;

    if (groups) {
      return endsDate
        ? i18n("topic.slow_mode_notice.staff_detail_restricted_until", {
            groups,
            date: endsDate,
          })
        : i18n("topic.slow_mode_notice.staff_detail_restricted_forever", {
            groups,
          });
    }

    if (hasRestrictedGroups) {
      return endsDate
        ? i18n("topic.slow_mode_notice.staff_detail_certain_groups_until", {
            date: endsDate,
          })
        : i18n("topic.slow_mode_notice.staff_detail_certain_groups_forever");
    }

    return endsDate
      ? i18n("topic.slow_mode_notice.staff_detail_unrestricted_until", {
          date: endsDate,
        })
      : i18n("topic.slow_mode_notice.staff_detail_unrestricted_forever");
  }

  <template>
    {{#if this.showSlowModeNotice}}
      <div class="topic-status-info">
        <h3 class="slow-mode-heading">
          <span>
            {{dIcon this.iconName}}
            {{this.mainText}}
            {{#if this.detailText}}
              <span class="slow-mode-heading__detail">{{this.detailText}}</span>
            {{/if}}
          </span>

          {{#if this.canManageTopic}}
            <span class="slow-mode-heading__actions">
              <DButton
                class="btn-default slow-mode-edit"
                @action={{this.editSlowMode}}
                @icon="pencil"
                @title="topic.slow_mode_notice.edit_title"
              />
              <DButton
                class="btn-default slow-mode-remove"
                @action={{this.disableSlowMode}}
                @icon="trash-can"
                @title="topic.slow_mode_notice.remove_title"
              />
            </span>
          {{/if}}
        </h3>
      </div>
    {{/if}}
  </template>
}
