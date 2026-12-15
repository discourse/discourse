import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { next } from "@ember/runloop";
import { service } from "@ember/service";
import PluginOutlet from "discourse/components/plugin-outlet";
import DTooltip from "discourse/float-kit/components/d-tooltip";
import lazyHash from "discourse/helpers/lazy-hash";
import { generateLinkifyFunction } from "discourse/lib/text";
import {
  adjustedRangeEnd,
  parseCustomDatetime,
} from "discourse/lib/time-utils";
import DButton from "discourse/ui-kit/d-button";
import DExpandingTextArea from "discourse/ui-kit/d-expanding-text-area";
import DToggleSwitch from "discourse/ui-kit/d-toggle-switch";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import PostEventBuilder from "discourse/plugins/discourse-events/discourse/components/modal/post-event-builder";
import {
  allDayTransition,
  attendanceTransition,
  defaultEventState,
  isLivestreamUrl,
  livestreamSource,
  reconcileDefaultReminder,
  showRecordingField,
  zoomRequiresRegistration,
} from "discourse/plugins/discourse-events/discourse/lib/raw-event-helper";
import DiscoursePostEventEvent from "discourse/plugins/discourse-events/discourse/models/discourse-post-event-event";
import EventRegistrationPicker from "./event-registration-picker.gjs";

export default class CompactEventEditor extends Component {
  @service capabilities;
  @service composer;
  @service currentUser;
  @service modal;
  @service siteSettings;

  @tracked name;
  @tracked location;
  @tracked description;
  @tracked startsAt;
  @tracked endsAt;
  @tracked allDay;
  @tracked maxAttendees;
  @tracked status;
  @tracked timezone;
  @tracked reminders;
  @tracked recurrence;
  @tracked recurrenceUntil;
  @tracked showLocalTime;
  @tracked chatEnabled;
  @tracked livestream;
  @tracked allowAnonymousLivestream;
  @tracked minimal;
  @tracked url;
  @tracked recording;
  @tracked image;
  @tracked allowedGroups;
  @tracked hosts;
  @tracked registrationForm;
  @tracked registrationFormId;
  @tracked registrationNotify = true;
  @tracked closed;
  @tracked customFields;
  @tracked linkify;
  #startedWithUrl = false;
  #previousRsvpStatus = "public";
  #lastInitialStateRef;
  @tracked _maxAttendeesOverride;

  constructor() {
    super(...arguments);
    this.#syncFromInitialState();
    generateLinkifyFunction({ siteSettings: this.siteSettings }).then(
      (linkify) => (this.linkify = linkify)
    );
  }

  get currentState() {
    return {
      name: this.name,
      location: this.location,
      description: this.description,
      startsAt: this.startsAt,
      endsAt: this.endsAt,
      allDay: this.allDay,
      maxAttendees: this.maxAttendees,
      status: this.status,
      timezone: this.timezone,
      reminders: this.reminders,
      recurrence: this.recurrence,
      recurrenceUntil: this.recurrenceUntil,
      showLocalTime: this.showLocalTime,
      chatEnabled: this.chatEnabled,
      livestream: this.livestream,
      allowAnonymousLivestream: this.allowAnonymousLivestream,
      minimal: this.minimal,
      url: this.url,
      recording: this.recording,
      image: this.image,
      allowedGroups: this.allowedGroups,
      registrationForm: this.registrationForm,
      registrationFormId: this.registrationFormId,
      registrationNotify: this.registrationNotify,
      hosts: this.hosts,
      closed: this.closed,
      customFields: this.customFields,
    };
  }

  get displayTime() {
    if (!this.startsAt) {
      return null;
    }
    return this.showLocalTime
      ? this.startsAt.clone()
      : this.startsAt.clone().tz(this.userTimezone);
  }

  get displayEndTime() {
    if (!this.endsAt) {
      return null;
    }
    return this.showLocalTime
      ? this.endsAt.clone()
      : this.endsAt.clone().tz(this.userTimezone);
  }

  get hasEndDate() {
    return !!this.endsAt;
  }

  get isMultiDay() {
    const start = this.formattedStartDate;
    const end = this.formattedEndDate;
    return !!start && !!end && start !== end;
  }

  get showInlineEndTime() {
    return !this.allDay && !this.isMultiDay;
  }

  get showEndDateRow() {
    return this.allDay || this.isMultiDay;
  }

  get formattedStartDisplay() {
    return this.displayTime
      ? this.displayTime.format(i18n("dates.long_no_year_no_time"))
      : "";
  }

  get formattedEndDisplay() {
    return this.displayEndTime
      ? this.displayEndTime.format(i18n("dates.long_no_year_no_time"))
      : i18n("discourse_post_event.composer.end_date_placeholder");
  }

  get startsAtMonth() {
    const m = this.displayTime || moment.tz(this.userTimezone);
    return m.format("MMM");
  }

  get startsAtDay() {
    const m = this.displayTime || moment.tz(this.userTimezone);
    return m.format("D");
  }

  get hasLocation() {
    return this.location && this.location.trim();
  }

  get isLocationUrl() {
    return !!(this.hasLocation && this.linkify?.test(this.location));
  }

  get isLivestreamUrl() {
    return isLivestreamUrl(
      livestreamSource(this.location, this.url),
      this.siteSettings
    );
  }

  get locationIcon() {
    return this.isLocationUrl ? "link" : "location-pin";
  }

  get showUrlRow() {
    return !!this.url || this.#startedWithUrl;
  }

  get locationPlaceholder() {
    return this.showUrlRow
      ? i18n("discourse_post_event.composer.location_placeholder")
      : i18n("discourse_post_event.composer.location_or_url_placeholder");
  }

  get displayLocation() {
    if (!this.hasLocation) {
      return null;
    }
    return this.linkify?.match(this.location)?.[0]?.url ?? this.location;
  }

  get statusText() {
    const status =
      this.status === "standalone" ? "public" : this.status || "public";
    return i18n(`discourse_post_event.models.event.status.${status}.title`);
  }

  get eventNamePlaceholder() {
    return (
      this.args.namePlaceholder ||
      this.composer?.get("model.title") ||
      i18n("discourse_post_event.composer.name_placeholder")
    );
  }

  get userTimezone() {
    return this.currentUser?.user_option?.timezone || moment.tz.guess();
  }

  get formattedStartDate() {
    return this.#formatDate(this.startsAt);
  }

  get formattedEndDate() {
    return this.#formatDate(this.endsAt);
  }

  get formattedStartTime() {
    return this.#formatTime(this.startsAt);
  }

  get formattedEndTime() {
    return this.#formatTime(this.endsAt);
  }

  get showRecordingRow() {
    return showRecordingField({
      recording: this.recording,
      livestream: this.livestream,
      startsAt: this.startsAt,
      endsAt: this.endsAt,
      recurrence: this.recurrence,
      recurrenceUntil: this.recurrenceUntil,
    });
  }

  get livestreamDisabled() {
    return !this.siteSettings.chat_enabled;
  }

  get rsvpsDisabled() {
    return this.status === "standalone";
  }

  get maxAttendeesPlaceholder() {
    if (this.rsvpsDisabled) {
      return "";
    }
    return i18n("discourse_post_event.composer.max_attendees_placeholder");
  }

  get displayMaxAttendees() {
    if (this._maxAttendeesOverride !== undefined) {
      return this._maxAttendeesOverride;
    }
    return this.maxAttendees ?? "";
  }

  get visibleReminders() {
    return (this.reminders || []).map((reminder, index) => {
      const isBump = reminder.type === "bumpTopic";
      return {
        reminder,
        index,
        label: this.#unitLabel(reminder),
        icon: isBump ? "arrows-up-to-line" : "bell",
        iconTitle: isBump
          ? "discourse_post_event.composer.reminder.bump_topic_title"
          : "discourse_post_event.composer.reminder.notification_title",
      };
    });
  }

  @action
  syncIfStateChanged() {
    if (this.args.initialState !== this.#lastInitialStateRef) {
      this.#syncFromInitialState();
    }
  }

  @action
  onNameInput(event) {
    event.target.value = event.target.value.replace(/\n/g, "");
    this.name = event.target.value;
    this.#emitChange();
  }

  @action
  onLinkFieldInput(field, event) {
    const value = event.target.value;
    this[field] = value === "" ? null : value;
    if (!this.isLivestreamUrl) {
      this.livestream = false;
      this.allowAnonymousLivestream = false;
    }
    this.#emitChange();
  }

  @action
  onRecordingInput(event) {
    this.recording = event.target.value.trim() || null;
    this.#emitChange();
  }

  @action
  toggleLivestream() {
    if (this.livestreamDisabled) {
      return;
    }
    this.livestream = !this.livestream;
    if (!this.livestream) {
      this.allowAnonymousLivestream = false;
    }
    this.#emitChange();
  }

  @action
  onDescriptionInput(event) {
    this.description = event.target.value;
    this.#emitChange();
  }

  @action
  onStartDateChange(event) {
    const dateStr = event.target.value;
    const newStart = this.#combineDateTime(dateStr, this.#startTimeForDate());
    if (!newStart) {
      return;
    }
    const oldConfig = this.#configSnapshot();
    this.startsAt = newStart;

    if (this.showInlineEndTime) {
      this.endsAt = this.#combineDateTime(dateStr, this.#endTimeForDate());
    } else {
      const endDateStr = this.formattedEndDate;
      if (endDateStr && dateStr > endDateStr) {
        this.endsAt = this.#combineDateTime(dateStr, this.#endTimeForDate());
      }
    }

    this.#clampEndAfterStart();
    this.#reconcileReminders(oldConfig);
    this.#emitChange();
  }

  @action
  onStartTimeChange(event) {
    const newStart = this.#combineDateTime(
      this.formattedStartDate,
      event.target.value || "00:00"
    );
    if (!newStart) {
      return;
    }
    const oldConfig = this.#configSnapshot();
    this.startsAt = newStart;
    this.#clampEndAfterStart();
    this.#reconcileReminders(oldConfig);
    this.#emitChange();
  }

  @action
  onEndDateChange(event) {
    const oldConfig = this.#configSnapshot();

    if (!event.target.value) {
      this.endsAt = null;
    } else {
      this.endsAt = this.#combineDateTime(
        event.target.value,
        this.#endTimeForDate()
      );
      this.#clampEndAfterStart();
    }

    this.#reconcileReminders(oldConfig);
    this.#emitChange();
  }

  @action
  onEndTimeChange(event) {
    if (!this.formattedEndDate) {
      return;
    }
    const oldConfig = this.#configSnapshot();
    this.endsAt = this.#combineDateTime(
      this.formattedEndDate,
      event.target.value || "00:00"
    );
    // change can fire after the first hour digit, so clamp on blur instead
    this.#reconcileReminders(oldConfig);
    this.#emitChange();
  }

  @action
  onEndTimeBlur() {
    const oldConfig = this.#configSnapshot();
    this.#clampEndAfterStart();
    if (this.endsAt !== oldConfig.endsAt) {
      this.#reconcileReminders(oldConfig);
      this.#emitChange();
    }
  }

  @action
  toggleAllDay() {
    const newAllDay = !this.allDay;
    const oldConfig = this.#configSnapshot();

    const { startsAt, endsAt } = allDayTransition({
      startsAt: this.startsAt,
      endsAt: this.endsAt,
      timezone: this.timezone,
      allDay: newAllDay,
    });
    this.startsAt = startsAt;
    this.endsAt = endsAt;
    this.allDay = newAllDay;

    this.#reconcileReminders(oldConfig);
    this.#emitChange();
  }

  @action
  onMaxAttendeesInput(event) {
    const raw = event.target.value;
    this._maxAttendeesOverride = raw;

    if (raw === "") {
      this.#applyMaxAttendees(null);
      return;
    }
    const parsed = parseInt(raw, 10);
    if (!Number.isFinite(parsed) || parsed < 0) {
      this._maxAttendeesOverride = "";
      event.target.value = "";
      this.#applyMaxAttendees(null);
      return;
    }
    if (parsed === 0) {
      return;
    }
    this.#applyMaxAttendees(parsed);
  }

  @action
  onMaxAttendeesBlur(event) {
    const raw = event.target.value;
    this._maxAttendeesOverride = undefined;
    if (raw === "") {
      return;
    }
    const parsed = parseInt(raw, 10);
    if (parsed === 0) {
      this.#applyMaxAttendees(0);
    }
  }

  @action
  onReminderValueInput(index, event) {
    const parsed = parseInt(event.target.value, 10);
    if (!Number.isFinite(parsed) || parsed <= 0) {
      return;
    }
    if (!this.reminders[index]) {
      return;
    }
    this.reminders = this.reminders.map((r, i) =>
      i === index ? { ...r, value: parsed } : r
    );
    this.#emitChange();
  }

  @action
  removeReminder(index) {
    if (!this.reminders[index]) {
      return;
    }
    this.reminders = this.reminders.filter((_, i) => i !== index);
    this.#emitChange();
  }

  @action
  focusDateInput(event) {
    next(() => {
      try {
        event.target.showPicker?.();
      } catch {}
    });
  }

  @action
  focusEndDateInput(event) {
    if (!this.endsAt && this.startsAt) {
      const oldConfig = this.#configSnapshot();
      this.endsAt = this.startsAt.clone().add(1, "day");
      this.#reconcileReminders(oldConfig);
      this.#emitChange();
    }

    this.focusDateInput(event);
  }

  @action
  handleTextInputFocus(event) {
    if (this.capabilities.isIOS) {
      setTimeout(() => {
        event.target.scrollIntoView({ block: "center", behavior: "smooth" });
      }, 400);
    }
  }

  @action
  selectRegistration(id, definition) {
    this.registrationFormId = id;
    this.registrationForm = definition;
    this.#emitChange();
    this.args.onCommit?.();
  }

  @action
  openAdvanced() {
    const event = DiscoursePostEventEvent.create({
      name: this.name,
      location: this.location,
      description: this.description,
      timezone: this.timezone,
      status: this.status,
      max_attendees: this.maxAttendees,
      show_local_time: this.showLocalTime,
      chat_enabled: this.chatEnabled,
      livestream: this.livestream,
      allow_anonymous_livestream: this.allowAnonymousLivestream,
      minimal: this.minimal,
      all_day: this.allDay,
      reminders: this.reminders,
      raw_invitees: this.allowedGroups?.split(",") || [],
      registration_form: this.registrationForm,
      registration_form_id: this.registrationFormId,
      registration_notify: this.registrationNotify,
      hosts: this.hosts?.split(",").map((username) => ({ username })) || [],
      custom_fields: { ...this.customFields },
      starts_at: this.startsAt,
      ends_at: this.endsAt,
      url: this.url,
      recording_url: this.recording,
      recurrence: this.recurrence,
      recurrence_until: this.recurrenceUntil,
      image_upload: this.image ? { url: this.image } : null,
    });

    this.modal.show(PostEventBuilder, {
      model: {
        event,
        initialScreen: "advanced",
        onDelete: () => {
          this.args.onDelete?.();
          return true;
        },
        onUpdate: (startsAt, endsAt, updatedEvent) => {
          this.startsAt = startsAt;
          this.endsAt = endsAt;
          this.name = updatedEvent.name || null;
          this.location = updatedEvent.location || null;
          this.description = updatedEvent.description || "";
          this.timezone = updatedEvent.timezone || this.timezone;
          this.status = updatedEvent.status || "public";
          this.maxAttendees = updatedEvent.maxAttendees ?? null;
          this.showLocalTime = !!updatedEvent.showLocalTime;
          this.chatEnabled = !!updatedEvent.chatEnabled;
          this.livestream = !!updatedEvent.livestream;
          this.allowAnonymousLivestream =
            !!updatedEvent.allowAnonymousLivestream;
          this.minimal = !!updatedEvent.minimal;
          this.allDay = !!updatedEvent.allDay;
          this.reminders = updatedEvent.reminders || [];
          this.recurrence = updatedEvent.recurrence || null;
          this.recurrenceUntil = updatedEvent.recurrenceUntil || null;
          this.url = updatedEvent.url || null;
          this.recording = updatedEvent.recordingUrl || null;
          this.#startedWithUrl ||= !!this.url;
          this.allowedGroups =
            (updatedEvent.rawInvitees || []).join(",") || null;
          this.registrationForm = updatedEvent.registrationForm;
          this.registrationFormId = updatedEvent.registrationFormId;
          this.registrationNotify = updatedEvent.registrationNotify;
          this.hosts =
            (updatedEvent.hosts || []).map((host) => host.username).join(",") ||
            null;
          this.image = updatedEvent.imageUpload?.short_url
            ? updatedEvent.imageUpload.short_url
            : updatedEvent.imageUpload?.url || null;
          this.customFields = { ...(updatedEvent.customFields || {}) };

          if (this.status && this.status !== "standalone") {
            this.#previousRsvpStatus = this.status;
          }

          this.#emitChange();
          // Modal-driven updates are discrete commits, not interim keystrokes.
          // Tell the wrapper to flush immediately rather than wait for blur,
          // since focus returns to the gear button (inside the wrapper).
          this.args.onCommit?.();
        },
      },
    });
  }

  #syncFromInitialState() {
    const s = { ...defaultEventState(), ...(this.args.initialState || {}) };
    this.name = s.name;
    this.location = s.location;
    this.description = s.description;
    this.startsAt = s.startsAt;
    this.endsAt = s.endsAt;
    this.allDay = s.allDay;
    this.maxAttendees = s.maxAttendees;
    this.status = s.status;
    this.timezone = s.timezone;
    this.reminders = s.reminders;
    this.recurrence = s.recurrence;
    this.recurrenceUntil = s.recurrenceUntil;
    this.showLocalTime = s.showLocalTime;
    this.chatEnabled = s.chatEnabled;
    this.livestream = s.livestream;
    this.allowAnonymousLivestream =
      s.allowAnonymousLivestream &&
      !zoomRequiresRegistration(s, this.siteSettings);
    this.minimal = s.minimal;
    this.url = s.url;
    this.recording = s.recording;
    this.#startedWithUrl ||= !!s.url;
    this.image = s.image;
    this.allowedGroups = s.allowedGroups;
    this.registrationForm = s.registrationForm;
    this.registrationFormId = s.registrationFormId;
    this.registrationNotify = s.registrationNotify;
    this.hosts = s.hosts;
    this.closed = s.closed;
    this.customFields = { ...s.customFields };

    if (this.status && this.status !== "standalone") {
      this.#previousRsvpStatus = this.status;
    }
    this.#lastInitialStateRef = this.args.initialState;
  }

  #emitChange() {
    if (
      this.allowAnonymousLivestream &&
      zoomRequiresRegistration(this, this.siteSettings)
    ) {
      this.allowAnonymousLivestream = false;
    }
    this.args.onChange?.(this.currentState);
  }

  #configSnapshot() {
    return {
      startsAt: this.startsAt,
      endsAt: this.endsAt,
      allDay: this.allDay,
    };
  }

  #formatDate(m) {
    if (!m || typeof m.isValid !== "function" || !m.isValid()) {
      return "";
    }
    return m.format("YYYY-MM-DD");
  }

  #formatTime(m) {
    if (!m || typeof m.isValid !== "function" || !m.isValid()) {
      return "";
    }
    return m.format("HH:mm");
  }

  #combineDateTime(dateStr, timeStr) {
    const date = (dateStr || "").trim();
    if (!date) {
      return null;
    }
    return parseCustomDatetime(date, timeStr, this.timezone);
  }

  #startTimeForDate() {
    return this.allDay ? "" : this.formattedStartTime || "00:00";
  }

  #endTimeForDate() {
    return this.allDay ? "" : this.formattedEndTime || "00:00";
  }

  #reconcileReminders(oldConfig) {
    this.reminders = reconcileDefaultReminder(
      this.reminders,
      oldConfig,
      this.#configSnapshot()
    );
  }

  #clampEndAfterStart() {
    this.endsAt = adjustedRangeEnd(this.startsAt, this.endsAt, {
      dateOnly: this.allDay,
    });
  }

  #applyMaxAttendees(value) {
    if (value === null) {
      this.maxAttendees = null;
      this.#emitChange();
      return;
    }

    const transition = attendanceTransition({
      mode: value === 0 ? "none" : "upTo",
      status: this.status,
      maxAttendees: this.maxAttendees,
      reminders: this.reminders,
      previousRsvpStatus: this.#previousRsvpStatus,
      value,
    });
    this.status = transition.status;
    this.maxAttendees = transition.maxAttendees;
    this.reminders = transition.reminders;
    this.#previousRsvpStatus = transition.previousRsvpStatus;
    this.#emitChange();
  }

  #unitLabel(reminder) {
    const unit = reminder.unit || "minutes";
    const count = parseInt(reminder.value, 10) || 0;
    const unitLabel = i18n(
      `discourse_post_event.composer.reminder.units.${unit}`,
      { count }
    );
    return i18n(
      `discourse_post_event.composer.reminder.${reminder.period || "before"}`,
      { unit: unitLabel }
    );
  }

  <template>
    <header
      class="composer-event__header"
      {{didUpdate this.syncIfStateChanged @initialState}}
    >
      <div class="composer-event__date">
        <div class="composer-event__month">{{this.startsAtMonth}}</div>
        <div class="composer-event__day">{{this.startsAtDay}}</div>
      </div>

      <div class="composer-event__info">
        <DExpandingTextArea
          class="composer-event__name-input"
          placeholder={{this.eventNamePlaceholder}}
          rows="1"
          value={{this.name}}
          {{on "input" this.onNameInput}}
          {{on "focus" this.handleTextInputFocus}}
        />

        <div class="composer-event__status">
          {{this.statusText}}
        </div>
      </div>

      {{#unless @hideAdvanced}}
        <div class="composer-event__more-dropdown">
          <DButton
            class="btn-flat"
            @action={{this.openAdvanced}}
            @icon="gear"
            @title="discourse_post_event.edit_event"
          />
        </div>
      {{/unless}}
    </header>

    <section class="composer-event__dates">
      {{dIcon "clock"}}
      <div
        class={{dConcatClass
          "composer-event__date-range"
          (unless this.allDay "composer-event__date-range--has-time")
        }}
      >
        <div class="composer-event__all-day-toggle">
          <DToggleSwitch
            class="composer-event__all-day-switch"
            @label="discourse_post_event.composer.all_day"
            @state={{this.allDay}}
            {{on "click" this.toggleAllDay}}
          />
        </div>

        <div
          class={{dConcatClass
            "composer-event__date-row"
            (if this.showEndDateRow (unless this.allDay "--multi-day"))
          }}
        >
          <div class="composer-event__date-wrapper">
            <input
              class="composer-event__date-input"
              type="date"
              value={{this.formattedStartDate}}
              {{on "change" this.onStartDateChange}}
              {{on "focus" this.focusDateInput}}
            />
            <span class="composer-event__date-display">
              {{this.formattedStartDisplay}}
            </span>
          </div>
          {{#unless this.allDay}}
            <input
              class="composer-event__time-input"
              type="time"
              value={{this.formattedStartTime}}
              {{on "change" this.onStartTimeChange}}
            />
          {{/unless}}
          {{#if this.showInlineEndTime}}
            {{dIcon "arrow-right" class="composer-event__date-arrow"}}
            <input
              class="composer-event__time-input"
              type="time"
              value={{this.formattedEndTime}}
              {{on "change" this.onEndTimeChange}}
              {{on "blur" this.onEndTimeBlur}}
            />
          {{/if}}
        </div>

        {{#if this.showEndDateRow}}
          {{#if this.allDay}}
            {{dIcon "arrow-right" class="composer-event__date-arrow"}}
          {{/if}}
          <div
            class={{dConcatClass
              "composer-event__date-row"
              (unless this.allDay "--multi-day")
            }}
          >
            <div class="composer-event__date-wrapper">
              <input
                class="composer-event__date-input"
                min={{this.formattedStartDate}}
                type="date"
                value={{this.formattedEndDate}}
                {{on "change" this.onEndDateChange}}
                {{on "focus" this.focusEndDateInput}}
              />
              <span
                class={{dConcatClass
                  "composer-event__date-display"
                  (unless this.hasEndDate "--empty")
                }}
              >
                {{this.formattedEndDisplay}}
              </span>
            </div>
            {{#unless this.allDay}}
              <input
                class="composer-event__time-input"
                type="time"
                value={{this.formattedEndTime}}
                {{on "change" this.onEndTimeChange}}
                {{on "blur" this.onEndTimeBlur}}
              />
            {{/unless}}
          </div>
        {{/if}}
      </div>
    </section>

    <section class="composer-event__location">
      {{dIcon this.locationIcon}}
      <div class="composer-event__location-content">
        <input
          class="composer-event__location-input"
          placeholder={{this.locationPlaceholder}}
          type="text"
          value={{this.location}}
          {{on "input" (fn this.onLinkFieldInput "location")}}
          {{on "focus" this.handleTextInputFocus}}
        />
        {{#if this.isLocationUrl}}
          <a
            class="composer-event__location-external-link"
            href={{this.displayLocation}}
            rel="noopener noreferrer"
            target="_blank"
            title="Visit {{this.location}}"
          >
            {{dIcon "up-right-from-square"}}
          </a>
        {{/if}}
      </div>
    </section>

    {{#if this.showUrlRow}}
      <section class="composer-event__url">
        {{dIcon "link"}}
        <input
          class="composer-event__url-input"
          placeholder={{i18n "discourse_post_event.composer.url_placeholder"}}
          type="text"
          value={{this.url}}
          {{on "input" (fn this.onLinkFieldInput "url")}}
          {{on "focus" this.handleTextInputFocus}}
        />
      </section>
    {{/if}}

    {{#if this.isLivestreamUrl}}
      <section class="composer-event__livestream">
        {{#if this.livestreamDisabled}}
          <DTooltip
            class="composer-event__livestream-toggle"
            @placement="top-start"
          >
            <:trigger>
              <DToggleSwitch
                class="composer-event__livestream-switch"
                disabled
                @label="discourse_post_event.composer.livestream"
                @state={{this.livestream}}
              />
            </:trigger>
            <:content>
              {{i18n "discourse_post_event.composer.livestream_chat_disabled"}}
            </:content>
          </DTooltip>
        {{else}}
          <div class="composer-event__livestream-toggle">
            <DToggleSwitch
              class="composer-event__livestream-switch"
              @label="discourse_post_event.composer.livestream"
              @state={{this.livestream}}
              {{on "click" this.toggleLivestream}}
            />
          </div>
        {{/if}}
      </section>
    {{/if}}

    {{#if this.showRecordingRow}}
      <section class="composer-event__recording">
        {{dIcon "video"}}
        <input
          class="composer-event__recording-input"
          placeholder={{i18n
            "discourse_post_event.composer.recording_placeholder"
          }}
          type="url"
          value={{this.recording}}
          {{on "input" this.onRecordingInput}}
          {{on "focus" this.handleTextInputFocus}}
        />
      </section>
    {{/if}}

    <section class="composer-event__attendees">
      {{dIcon "users"}}
      <input
        class="composer-event__max-attendees-input"
        inputmode="numeric"
        min="0"
        placeholder={{this.maxAttendeesPlaceholder}}
        step="1"
        type="number"
        value={{this.displayMaxAttendees}}
        {{on "input" this.onMaxAttendeesInput}}
        {{on "blur" this.onMaxAttendeesBlur}}
      />
      {{#if this.rsvpsDisabled}}
        <span class="composer-event__max-attendees-display">
          {{i18n "discourse_post_event.composer.no_rsvps_label"}}
        </span>
      {{else if this.maxAttendees}}
        <span class="composer-event__max-attendees-display">
          {{i18n
            "discourse_post_event.composer.max_attendees_display"
            count=this.maxAttendees
          }}
        </span>
      {{/if}}
    </section>

    {{#unless this.rsvpsDisabled}}
      <EventRegistrationPicker
        @definition={{this.registrationForm}}
        @onPreview={{@onPreviewRegistration}}
        @onSelect={{this.selectRegistration}}
        @originalDefinition={{@initialState.registrationForm}}
        @originalId={{@initialState.registrationFormId}}
        @selectedId={{this.registrationFormId}}
      />
    {{/unless}}

    {{#each this.visibleReminders key="@index" as |entry|}}
      <section class="composer-event__reminder">
        <DTooltip class="composer-event__reminder-icon">
          <:trigger>{{dIcon entry.icon}}</:trigger>
          <:content>{{i18n entry.iconTitle}}</:content>
        </DTooltip>
        <input
          class="composer-event__reminder-value"
          inputmode="numeric"
          min="1"
          step="1"
          type="number"
          value={{entry.reminder.value}}
          {{on "input" (fn this.onReminderValueInput entry.index)}}
        />
        <span class="composer-event__reminder-unit">
          {{entry.label}}
        </span>
        <DButton
          class="btn-flat composer-event__reminder-remove"
          @action={{fn this.removeReminder entry.index}}
          @icon="xmark"
          @title="discourse_post_event.composer.reminder.remove"
        />
      </section>
    {{/each}}

    <section class="composer-event__description">
      <DExpandingTextArea
        class="composer-event__description-textarea"
        placeholder={{i18n
          "discourse_post_event.composer.description_placeholder"
        }}
        rows="1"
        value={{this.description}}
        {{on "input" this.onDescriptionInput}}
        {{on "focus" this.handleTextInputFocus}}
      />
    </section>

    <PluginOutlet
      @name="discourse-post-event-composer-editor"
      @outletArgs={{lazyHash editor=this}}
    />
  </template>
}
