import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import Form from "discourse/components/form";
import {
  formatSlowModeEndDate,
  fromSeconds,
  toSeconds,
} from "discourse/helpers/slow-mode";
import { extractError } from "discourse/lib/ajax-error";
import { AUTO_GROUPS } from "discourse/lib/constants";
import {
  hideDynamicTimeShortcuts,
  TIME_SHORTCUT_TYPES,
  timeShortcuts,
} from "discourse/lib/time-shortcut";
import { tomorrow } from "discourse/lib/time-utils";
import { escapeExpression } from "discourse/lib/utilities";
import Topic from "discourse/models/topic";
import GroupChooser from "discourse/select-kit/components/group-chooser";
import DButton from "discourse/ui-kit/d-button";
import DModal from "discourse/ui-kit/d-modal";
import DToggleSwitch from "discourse/ui-kit/d-toggle-switch";
import DSelectGroup from "discourse/ui-kit/select/recipes/groups/d-select-group";
import { i18n } from "discourse-i18n";

const DEFAULT_DURATION_SECONDS = "3600";

const DURATION_OPTIONS = [
  { id: "600", labelKey: "topic.slow_mode_update.durations.10_minutes" },
  { id: "900", labelKey: "topic.slow_mode_update.durations.15_minutes" },
  { id: "1800", labelKey: "topic.slow_mode_update.durations.30_minutes" },
  { id: "3600", labelKey: "topic.slow_mode_update.durations.1_hour" },
  { id: "7200", labelKey: "topic.slow_mode_update.durations.2_hours" },
  { id: "14400", labelKey: "topic.slow_mode_update.durations.4_hours" },
  { id: "28800", labelKey: "topic.slow_mode_update.durations.8_hours" },
  { id: "43200", labelKey: "topic.slow_mode_update.durations.12_hours" },
  { id: "86400", labelKey: "topic.slow_mode_update.durations.24_hours" },
  { id: "custom", labelKey: "topic.slow_mode_update.durations.custom" },
];

const EXCLUDED_GROUP_IDS = new Set([
  AUTO_GROUPS.everyone.id,
  AUTO_GROUPS.anonymous_users.id,
  AUTO_GROUPS.logged_in_users.id,
]);

export default class EditSlowMode extends Component {
  @service currentUser;
  @service site;
  @service siteSettings;

  @tracked flash;
  @tracked saveDisabled = false;

  formData;
  #formApi = null;

  constructor() {
    super(...arguments);
    this.formData = this.#buildInitialFormData();
  }

  get topic() {
    return this.args.model.topic;
  }

  get isEditing() {
    return (this.topic.slow_mode_seconds || 0) > 0;
  }

  get timezone() {
    return this.currentUser?.user_option?.timezone;
  }

  get saveButtonLabel() {
    return this.isEditing
      ? "topic.slow_mode_update.update"
      : "topic.slow_mode_update.enable";
  }

  get durationOptions() {
    return DURATION_OPTIONS.map((option) => ({
      id: option.id,
      name: i18n(option.labelKey),
    }));
  }

  get endOptions() {
    const shortcuts = timeShortcuts(this.timezone);
    const dynamicShortcuts = hideDynamicTimeShortcuts(
      [
        {
          ...shortcuts.laterToday(),
          labelKey: "topic.slow_mode_update.ends_options.later_today",
        },
        {
          ...shortcuts.tomorrow(),
          labelKey: "topic.slow_mode_update.ends_options.tomorrow",
        },
        {
          ...shortcuts.twoDays(),
          labelKey: "topic.slow_mode_update.ends_options.two_days",
        },
        {
          ...shortcuts.monday(),
          labelKey: "topic.slow_mode_update.ends_options.next_week",
        },
        {
          ...shortcuts.twoWeeks(),
          labelKey: "topic.slow_mode_update.ends_options.two_weeks",
        },
        {
          ...shortcuts.nextMonth(),
          labelKey: "topic.slow_mode_update.ends_options.next_month",
        },
      ],
      this.timezone,
      this.siteSettings
    );

    return [
      {
        id: "never",
        name: i18n("topic.slow_mode_update.ends_options.never"),
        time: null,
      },
      ...dynamicShortcuts.map((shortcut) => ({
        id: shortcut.id,
        name: i18n(shortcut.labelKey),
        time: shortcut.time,
      })),
      {
        id: TIME_SHORTCUT_TYPES.CUSTOM,
        name: i18n("topic.slow_mode_update.ends_options.custom"),
        time: null,
      },
    ];
  }

  get availableGroups() {
    return (this.site.groups || []).filter(
      (group) => !EXCLUDED_GROUP_IDS.has(group.id)
    );
  }

  @action
  onRegisterFormApi(api) {
    this.#formApi = api;
  }

  @action
  submitForm() {
    this.#formApi?.submit();
  }

  @action
  toggleField(form, fieldName, currentValue) {
    form.set(fieldName, !currentValue);
  }

  @action
  onNumberInput(form, fieldName, event) {
    form.set(fieldName, event.target.value);
  }

  @action
  onTextInput(form, fieldName, event) {
    form.set(fieldName, event.target.value);
  }

  @action
  endsHelpHtml(endsValue) {
    if (endsValue === "never") {
      return i18n("topic.slow_mode_update.ends_never_help");
    }

    const option = this.endOptions.find((entry) => entry.id === endsValue);
    if (!option?.time) {
      return "";
    }

    const formatted = formatSlowModeEndDate(option.time, {
      includeTime: true,
      timezone: this.timezone,
    });
    return trustHTML(
      i18n("topic.slow_mode_update.ends_at_help", {
        date: escapeExpression(formatted),
      })
    );
  }

  @action
  validateForm(data, { addError }) {
    const seconds = this.#resolveSeconds(data);
    if (seconds <= 0) {
      addError("duration", {
        title: i18n("topic.slow_mode_update.post_once_every"),
        message: i18n("topic.slow_mode_update.invalid_duration"),
      });
    }

    if (data.ends === TIME_SHORTCUT_TYPES.CUSTOM) {
      const endMoment = this.#parseCustomEndTime(
        data.customDate,
        data.customTime
      );
      if (!endMoment || !endMoment.isValid() || !endMoment.isAfter(moment())) {
        addError("ends", {
          title: i18n("topic.slow_mode_update.ends"),
          message: i18n("topic.slow_mode_update.invalid_end_time"),
        });
      }
    }

    if (
      data.limitGroups &&
      (!data.allowedGroupIds || !data.allowedGroupIds.length)
    ) {
      addError("allowedGroupIds", {
        title: i18n("topic.slow_mode_update.limit_groups_title"),
        message: i18n("topic.slow_mode_update.limit_groups_required"),
      });
    }
  }

  @action
  async saveSlowMode(data) {
    this.saveDisabled = true;
    this.flash = null;

    const seconds = this.#resolveSeconds(data);
    const enabledUntil = this.#resolveEnabledUntil(data);
    const allowedGroupIds = data.limitGroups ? data.allowedGroupIds || [] : [];
    const notice = data.showNotice ? (data.notice || "").trim() : "";

    try {
      const response = await Topic.setSlowMode(
        this.topic.id,
        seconds,
        enabledUntil,
        {
          allowedGroupIds,
          notice,
        }
      );

      this.#applyTopicUpdate(response, {
        seconds,
        enabledUntil,
        allowedGroupIds,
        notice,
      });
      this.args.closeModal();
    } catch (error) {
      this.flash = extractError(error);
    } finally {
      this.saveDisabled = false;
    }
  }

  @action
  async disableSlowMode() {
    this.saveDisabled = true;
    this.flash = null;

    try {
      const response = await Topic.setSlowMode(this.topic.id, 0);
      this.#applyTopicUpdate(response, {
        seconds: 0,
        enabledUntil: null,
        allowedGroupIds: [],
        notice: null,
      });
      this.args.closeModal();
    } catch (error) {
      this.flash = extractError(error);
    } finally {
      this.saveDisabled = false;
    }
  }

  #buildInitialFormData() {
    const currentSeconds = parseInt(this.topic.slow_mode_seconds, 10) || 0;
    let duration = DEFAULT_DURATION_SECONDS;
    let customHours = 1;
    let customMinutes = 30;

    if (currentSeconds > 0) {
      const matchingPreset = DURATION_OPTIONS.find(
        (option) =>
          option.id !== "custom" && option.id === String(currentSeconds)
      );

      if (matchingPreset) {
        duration = matchingPreset.id;
      } else {
        duration = "custom";
        const parsed = fromSeconds(currentSeconds);
        customHours = parsed.hours;
        customMinutes = parsed.minutes + (parsed.seconds > 0 ? 1 : 0);
      }
    }

    const existingUntil = this.topic.slow_mode_enabled_until;
    const defaultCustom = existingUntil
      ? this.#inTimezone(existingUntil)
      : tomorrow(this.timezone);

    const existingGroups = this.topic.slow_mode_allowed_groups || [];
    const existingNoticeRaw = this.topic.slow_mode_notice_raw || "";

    return {
      duration,
      customHours: String(customHours),
      customMinutes: String(customMinutes),
      ends: existingUntil ? TIME_SHORTCUT_TYPES.CUSTOM : "never",
      customDate: defaultCustom.format("YYYY-MM-DD"),
      customTime: defaultCustom.format("HH:mm"),
      limitGroups: existingGroups.length > 0,
      allowedGroupIds: existingGroups.map((group) => group.id),
      showNotice: existingNoticeRaw.length > 0,
      notice: existingNoticeRaw,
    };
  }

  #inTimezone(isoString) {
    return this.timezone
      ? moment.tz(isoString, this.timezone)
      : moment(isoString);
  }

  #resolveSeconds(data) {
    if (data.duration !== "custom") {
      return parseInt(data.duration, 10) || 0;
    }

    const hours = Math.max(0, parseInt(data.customHours, 10) || 0);
    const minutes = Math.max(0, parseInt(data.customMinutes, 10) || 0);
    return toSeconds(hours, minutes, 0);
  }

  #parseCustomEndTime(dateStr, timeStr) {
    if (!dateStr) {
      return null;
    }

    const combined = `${dateStr} ${timeStr || "00:00"}`;
    return this.timezone
      ? moment.tz(combined, "YYYY-MM-DD HH:mm", this.timezone)
      : moment(combined, "YYYY-MM-DD HH:mm");
  }

  #resolveEnabledUntil(data) {
    if (data.ends === "never") {
      return null;
    }

    if (data.ends === TIME_SHORTCUT_TYPES.CUSTOM) {
      const parsed = this.#parseCustomEndTime(data.customDate, data.customTime);
      return parsed?.isValid() ? parsed.toISOString() : null;
    }

    const shortcut = this.endOptions.find((entry) => entry.id === data.ends);
    return shortcut?.time ? shortcut.time.toISOString() : null;
  }

  #applyTopicUpdate(response, fallback) {
    const allowedGroups =
      response?.slow_mode_allowed_groups ??
      this.availableGroups
        .filter((group) => fallback.allowedGroupIds.includes(group.id))
        .map((group) => ({ id: group.id, name: group.name }));

    this.topic.setProperties({
      slow_mode_seconds: response?.slow_mode_seconds ?? fallback.seconds,
      slow_mode_enabled_until:
        response?.slow_mode_enabled_until !== undefined
          ? response.slow_mode_enabled_until
          : fallback.enabledUntil,
      slow_mode_allowed_groups: allowedGroups,
      slow_mode_notice:
        response?.slow_mode_notice !== undefined
          ? response.slow_mode_notice
          : null,
      slow_mode_notice_raw:
        response?.slow_mode_notice_raw !== undefined
          ? response.slow_mode_notice_raw
          : fallback.notice || null,
      slow_mode_restricted: response?.slow_mode_restricted ?? false,
    });

    if (response?.can_create_post !== undefined && this.topic.details) {
      this.topic.details.set("can_create_post", response.can_create_post);
    }
  }

  <template>
    <DModal
      class="slow-mode-modal edit-slow-mode-modal"
      @closeModal={{@closeModal}}
      @flash={{this.flash}}
      @subtitle={{i18n "topic.slow_mode_update.subtitle"}}
      @title={{i18n "topic.slow_mode_update.title"}}
    >
      <:body>
        <Form
          @data={{this.formData}}
          @onRegisterApi={{this.onRegisterFormApi}}
          @onSubmit={{this.saveSlowMode}}
          @validate={{this.validateForm}}
          as |form transientData|
        >
          <form.Row as |row|>
            <row.Col @size={{6}}>
              <form.Field
                @format="full"
                @name="duration"
                @showOptional={{false}}
                @title={{i18n "topic.slow_mode_update.post_once_every"}}
                @type="select"
                as |field|
              >
                <field.Control
                  @includeNone={{false}}
                  @options={{this.durationOptions}}
                />
              </form.Field>

              {{#if (eq transientData.duration "custom")}}
                <div class="slow-mode-modal__custom">
                  <input
                    aria-label={{i18n "topic.slow_mode_update.hours"}}
                    class="form-kit__control-input slow-mode-modal__custom-number"
                    min="0"
                    name="customHours"
                    type="number"
                    value={{transientData.customHours}}
                    {{on "input" (fn this.onNumberInput form "customHours")}}
                  />
                  <span>{{i18n "topic.slow_mode_update.hours"}}</span>
                  <input
                    aria-label={{i18n "topic.slow_mode_update.minutes"}}
                    class="form-kit__control-input slow-mode-modal__custom-number"
                    max="59"
                    min="0"
                    name="customMinutes"
                    type="number"
                    value={{transientData.customMinutes}}
                    {{on "input" (fn this.onNumberInput form "customMinutes")}}
                  />
                  <span>{{i18n "topic.slow_mode_update.minutes"}}</span>
                </div>
              {{/if}}
            </row.Col>

            <row.Col @size={{6}}>
              <form.Field
                @format="full"
                @name="ends"
                @showOptional={{false}}
                @title={{i18n "topic.slow_mode_update.ends"}}
                @type="select"
                as |field|
              >
                <field.Control
                  @includeNone={{false}}
                  @options={{this.endOptions}}
                />
              </form.Field>

              {{#if (eq transientData.ends "custom")}}
                <div class="slow-mode-modal__custom">
                  <input
                    class="form-kit__control-input slow-mode-modal__custom-date"
                    name="customDate"
                    type="date"
                    value={{transientData.customDate}}
                    {{on "input" (fn this.onTextInput form "customDate")}}
                  />
                  <input
                    class="form-kit__control-input slow-mode-modal__custom-time"
                    name="customTime"
                    type="time"
                    value={{transientData.customTime}}
                    {{on "input" (fn this.onTextInput form "customTime")}}
                  />
                </div>
              {{else}}
                <p class="slow-mode-modal__hint">
                  {{this.endsHelpHtml transientData.ends}}
                </p>
              {{/if}}
            </row.Col>
          </form.Row>

          <div class="slow-mode-modal__toggle-row">
            <div class="slow-mode-modal__toggle-text">
              <span
                class="slow-mode-modal__toggle-title"
                id="slow-mode-limit-groups-label"
              >
                {{i18n "topic.slow_mode_update.limit_groups_title"}}
              </span>
              <span class="slow-mode-modal__toggle-description">
                {{i18n "topic.slow_mode_update.limit_groups_description"}}
              </span>
            </div>
            <DToggleSwitch
              aria-labelledby="slow-mode-limit-groups-label"
              class="slow-mode-modal__limit-groups-toggle"
              @state={{transientData.limitGroups}}
              {{on
                "click"
                (fn
                  this.toggleField form "limitGroups" transientData.limitGroups
                )
              }}
            />
          </div>

          {{#if transientData.limitGroups}}
            <div class="slow-mode-modal__reveal">
              <form.Field
                @format="full"
                @name="allowedGroupIds"
                @showTitle={{false}}
                @title={{i18n "topic.slow_mode_update.limit_groups_title"}}
                @type="custom"
                as |field|
              >
                <field.Control>
                  {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
                  {{#if this.siteSettings.enable_new_select_controls}}
                    <DSelectGroup
                      @describedBy={{field.describedBy}}
                      @disabled={{field.disabled}}
                      @everyone={{false}}
                      @id={{field.id}}
                      @invalid={{if field.error true false}}
                      @multiple={{true}}
                      @onChange={{field.set}}
                      @pseudogroups={{false}}
                      @texts={{hash
                        ariaLabel=field.title
                        placeholder=(i18n
                          "topic.slow_mode_update.limit_groups_placeholder"
                        )
                      }}
                      @value={{field.value}}
                    />
                  {{else}}
                    <GroupChooser
                      @content={{this.availableGroups}}
                      @labelProperty="name"
                      @onChange={{field.set}}
                      @options={{hash
                        filterPlaceholder="topic.slow_mode_update.limit_groups_placeholder"
                      }}
                      @value={{field.value}}
                    />
                  {{/if}}
                </field.Control>
              </form.Field>
            </div>
          {{/if}}

          <div class="slow-mode-modal__toggle-row">
            <div class="slow-mode-modal__toggle-text">
              <span
                class="slow-mode-modal__toggle-title"
                id="slow-mode-show-notice-label"
              >
                {{i18n "topic.slow_mode_update.show_notice_title"}}
              </span>
              <span class="slow-mode-modal__toggle-description">
                {{i18n "topic.slow_mode_update.show_notice_description"}}
              </span>
            </div>
            <DToggleSwitch
              aria-labelledby="slow-mode-show-notice-label"
              class="slow-mode-modal__show-notice-toggle"
              @state={{transientData.showNotice}}
              {{on
                "click"
                (fn this.toggleField form "showNotice" transientData.showNotice)
              }}
            />
          </div>

          {{#if transientData.showNotice}}
            <div class="slow-mode-modal__reveal">
              <form.Field
                @format="full"
                @name="notice"
                @showTitle={{false}}
                @title={{i18n "topic.slow_mode_update.show_notice_title"}}
                @type="composer"
                as |field|
              >
                <field.Control />
              </form.Field>
            </div>
          {{/if}}
        </Form>
      </:body>

      <:footer>
        <DButton
          class="btn-primary slow-mode-modal__submit"
          @action={{this.submitForm}}
          @disabled={{this.saveDisabled}}
          @icon="hourglass-start"
          @label={{this.saveButtonLabel}}
        />
        <DButton
          class="btn-transparent"
          @action={{@closeModal}}
          @label="cancel"
        />
        {{#if this.isEditing}}
          <DButton
            class="btn-danger slow-mode-modal__disable"
            @action={{this.disableSlowMode}}
            @disabled={{this.saveDisabled}}
            @icon="trash-can"
            @label="topic.slow_mode_update.turn_off"
          />
        {{/if}}
      </:footer>
    </DModal>
  </template>
}
