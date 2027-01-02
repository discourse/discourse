import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import EmberObject, { action } from "@ember/object";
import { service } from "@ember/service";
import AdvancedModeToggle from "discourse/components/advanced-mode-toggle";
import Form from "discourse/components/form";
import GroupSelector from "discourse/components/group-selector";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import { extractError } from "discourse/lib/ajax-error";
import { adjustedRangeEnd } from "discourse/lib/time-utils";
import Group from "discourse/models/group";
import TimezoneInput from "discourse/select-kit/components/timezone-input";
import UserChooser from "discourse/select-kit/components/user-chooser";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSection from "discourse/ui-kit/d-conditional-loading-section";
import DDateInput from "discourse/ui-kit/d-date-input";
import DDateTimeInput from "discourse/ui-kit/d-date-time-input";
import DModal from "discourse/ui-kit/d-modal";
import DSelectGroup from "discourse/ui-kit/select/recipes/groups/d-select-group";
import DSelectTimezone from "discourse/ui-kit/select/recipes/timezones/d-select-timezone";
import DSelectUser from "discourse/ui-kit/select/recipes/users/d-select-user";
import { i18n } from "discourse-i18n";
import { MAX_HOSTS, MAX_REMINDERS } from "../../lib/constants.js";
import { recurrenceContext } from "../../lib/event-recurrence.js";
import {
  allDayTransition,
  attendanceTransition,
  buildEventBlock,
  buildParams,
  customFieldFormName,
  defaultEventState,
  defaultReminderFor,
  eventDateInTimezone,
  getCustomFieldNames,
  isLivestreamUrl,
  livestreamSource,
  reconcileDefaultReminder,
  showRecordingField,
} from "../../lib/raw-event-helper.js";
import CompactEventEditor from "../compact-event-editor.gjs";

export default class PostEventBuilder extends Component {
  @service dialog;
  @service siteSettings;
  @service currentUser;

  @tracked flash = null;
  @tracked isSaving = false;
  @tracked screen = this.args.model.initialScreen || "compact";

  @tracked allDay = this.event.allDay || false;
  @tracked startsAt = this.#initStartsAt();
  @tracked endsAt = this.#initEndsAt();
  @tracked
  previousRsvpStatus =
    this.event.status === "standalone" ? "public" : this.event.status;
  @tracked previousMaxAttendees = this.event.maxAttendees || null;
  @tracked attendanceMode = this.#initAttendanceMode();
  @tracked urlRevealed = !!this.event.url;
  // FormKit clones @data once on mount and treats it as immutable. Reading
  // tracked event properties from a getter would invalidate this on every
  // mirror-write and reinitialize the form (losing focus mid-keystroke).
  // Snapshot once at construction; refresh only when toggleAdvanced enters
  // the advanced screen.
  @tracked formData = this.#snapshotFormData();

  initialRecurringTopicMode = this.event.recurringTopicMode;

  get showTime() {
    return !this.allDay;
  }

  get isEditing() {
    return this.args.model.event.id || this.args.model.onUpdate;
  }

  get recurrenceUntil() {
    return eventDateInTimezone(this.event.recurrenceUntil, this.event.timezone);
  }

  get event() {
    return this.args.model.event;
  }

  get reminderTypes() {
    const types = [
      {
        value: "notification",
        name: i18n(
          "discourse_post_event.builder_modal.reminders.types.notification"
        ),
      },
      {
        value: "bumpTopic",
        name: i18n(
          "discourse_post_event.builder_modal.reminders.types.bump_topic"
        ),
      },
    ];
    return this.allowsRsvps
      ? types
      : types.filter((t) => t.value !== "notification");
  }

  get reminderUnits() {
    return [
      {
        value: "minutes",
        name: i18n(
          "discourse_post_event.builder_modal.reminders.units.minutes"
        ),
      },
      {
        value: "hours",
        name: i18n("discourse_post_event.builder_modal.reminders.units.hours"),
      },
      {
        value: "days",
        name: i18n("discourse_post_event.builder_modal.reminders.units.days"),
      },
      {
        value: "weeks",
        name: i18n("discourse_post_event.builder_modal.reminders.units.weeks"),
      },
    ];
  }

  get locationLabel() {
    return this.urlRevealed
      ? "discourse_post_event.builder_modal.location.label"
      : "discourse_post_event.builder_modal.location.label_or_url";
  }

  get showLivestream() {
    return (
      isLivestreamUrl(this.#livestreamSource(), this.siteSettings) &&
      this.siteSettings.chat_enabled
    );
  }

  get showRecording() {
    return showRecordingField({
      recording: this.event.recordingUrl,
      livestream: this.event.livestream,
      startsAt: this.startsAt,
      endsAt: this.endsAt,
      recurrence: this.event.recurrence,
      recurrenceUntil: this.event.recurrenceUntil,
      timezone: this.event.timezone,
    });
  }

  get availableRecurrences() {
    const { weekday, ordinal } = recurrenceContext(this.startsAt || moment());

    return [
      {
        id: "every_day",
        name: i18n("discourse_post_event.builder_modal.recurrence.every_day"),
      },
      {
        id: "every_weekday",
        name: i18n(
          "discourse_post_event.builder_modal.recurrence.every_weekday"
        ),
      },
      {
        id: "every_week",
        name: i18n("discourse_post_event.builder_modal.recurrence.every_week", {
          weekday,
        }),
      },
      {
        id: "every_two_weeks",
        name: i18n(
          "discourse_post_event.builder_modal.recurrence.every_two_weeks",
          { weekday }
        ),
      },
      {
        id: "every_four_weeks",
        name: i18n(
          "discourse_post_event.builder_modal.recurrence.every_four_weeks",
          { weekday }
        ),
      },
      {
        id: "every_month",
        name: i18n(
          "discourse_post_event.builder_modal.recurrence.every_month",
          { ordinal, weekday }
        ),
      },
    ];
  }

  @cached
  get allowedCustomFields() {
    return getCustomFieldNames(this.siteSettings).map((field) => ({
      field,
      name: customFieldFormName(field),
    }));
  }

  get addReminderDisabled() {
    return this.event.reminders?.length >= MAX_REMINDERS;
  }

  get recurringTopicModeOptions() {
    return [
      {
        id: "reuse_topic",
        name: i18n(
          "discourse_post_event.builder_modal.recurring_topic_mode.reuse_topic"
        ),
      },
      {
        id: "create_next_topic",
        name: i18n(
          "discourse_post_event.builder_modal.recurring_topic_mode.create_next_topic"
        ),
      },
    ];
  }

  get siteDefaultRecurringTopicMode() {
    return (
      this.siteSettings.discourse_post_event_recurring_topic_mode ||
      "reuse_topic"
    );
  }

  get effectiveRecurringTopicMode() {
    return this.event.recurringTopicMode || this.siteDefaultRecurringTopicMode;
  }

  get effectiveRecurringTopicModeLabel() {
    return i18n(
      `discourse_post_event.builder_modal.recurring_topic_mode.${this.effectiveRecurringTopicMode}`
    );
  }

  get siteDefaultRecurringTopicModeLabel() {
    return i18n(
      "discourse_post_event.builder_modal.recurring_topic_mode.use_site_default",
      {
        mode: i18n(
          `discourse_post_event.builder_modal.recurring_topic_mode.${this.siteDefaultRecurringTopicMode}`
        ),
      }
    );
  }

  get canOverrideRecurringTopicMode() {
    return !!this.currentUser
      ?.can_override_discourse_post_event_recurring_topic_mode;
  }

  get canResetRecurringTopicModeOnSuccessor() {
    return !!this.currentUser
      ?.can_reset_discourse_post_event_recurring_topic_mode_on_successor;
  }

  get showRecurringTopicModeResetOnSuccessor() {
    return (
      this.canResetRecurringTopicModeOnSuccessor &&
      this.event.recurrence &&
      this.event.recurringTopicMode === "create_next_topic"
    );
  }

  get showRecurringTopicModeNotificationPreference() {
    return !!this.event.recurrence && !!this.event.recurringTopicMode;
  }

  get canChangeRecurringTopicModeNotificationPreference() {
    return (
      !!this.event.recurringTopicModeResetOnSuccessor &&
      (this.event.recurringTopicMode !== this.initialRecurringTopicMode ||
        this.event.recurringTopicModeOverriddenById === this.currentUser?.id)
    );
  }

  get showChat() {
    // As of June 2025, chat channel creation is only available to admins and moderators
    return (
      this.siteSettings.chat_enabled &&
      (this.currentUser.admin || this.currentUser.moderator)
    );
  }

  get isAdvancedScreen() {
    return this.screen === "advanced";
  }

  get showScreenToggle() {
    return this.args.model.initialScreen !== "advanced";
  }

  get namePlaceholder() {
    return this.args.model.event?.post?.topic?.title;
  }

  get compactInitialState() {
    return {
      ...defaultEventState(),
      name: this.event.name ?? null,
      location: this.event.location ?? null,
      description: this.event.description ?? "",
      timezone: this.event.timezone ?? "UTC",
      status: this.event.status ?? "public",
      maxAttendees: this.event.maxAttendees ?? null,
      allDay: !!this.allDay,
      startsAt: this.startsAt,
      endsAt: this.endsAt,
      reminders: this.event.reminders ?? [],
      recurrence: this.event.recurrence ?? null,
      recurringTopicMode: this.event.recurringTopicMode ?? null,
      recurringTopicModeResetOnSuccessor:
        !!this.event.recurringTopicModeResetOnSuccessor,
      recurringTopicModeNotifyOnSiteDefaultChange:
        this.event.recurringTopicModeNotifyOnSiteDefaultChange !== false,
      recurrenceUntil: this.event.recurrenceUntil ?? null,
      showLocalTime: !!this.event.showLocalTime,
      chatEnabled: !!this.event.chatEnabled,
      livestream: !!this.event.livestream,
      allowAnonymousLivestream: !!this.event.allowAnonymousLivestream,
      minimal: !!this.event.minimal,
      url: this.event.url ?? null,
      recording: this.event.recordingUrl ?? null,
      image:
        this.event.imageUpload?.short_url ??
        this.event.imageUpload?.url ??
        null,
      allowedGroups: (this.event.rawInvitees || []).join(",") || null,
      hosts:
        (this.event.hosts || []).map((host) => host.username).join(",") || null,
      closed: !!this.event.isClosed,
      customFields: { ...(this.event.customFields || {}) },
    };
  }

  get allowsRsvps() {
    return this.event.status !== "standalone";
  }

  @action
  registerForm(api) {
    this.formApi = api;
  }

  // mirror and change back to event model to keep compact view synced
  @action
  syncFieldToEvent(field, value, { set }) {
    set(field, value);
    this.event[field] = value;
  }

  @action
  syncLivestream(value, { set }) {
    this.syncFieldToEvent("livestream", value, { set });
    if (!value) {
      this.syncFieldToEvent("allowAnonymousLivestream", false, { set });
    }
  }

  @action
  syncLinkToEvent(field, value, { set }) {
    set(field, value);
    this.event[field] = value;
    this.#resetInvalidLivestream(set);
  }

  @action
  handleAllDayChange(value, { set }) {
    set("allDay", value);
    this.updateAllDay(value);
  }

  @action
  handleAttendanceModeChange(value, { set }) {
    set("attendanceMode", value);
    // setAttendanceMode mirrors the resulting state back to the form
    this.setAttendanceMode(value);
  }

  @action
  handleMaxAttendeesChange(value, { set }) {
    set("maxAttendees", value);
    if (value === 0) {
      this.setAttendanceMode("none");
      return;
    }
    if (value > 0) {
      this.setAttendanceMode("upTo", value);
      return;
    }
    // just clear the data
    this.event.maxAttendees = null;
  }

  @action
  handleEventTypeChange(value, { set }) {
    set("eventType", value);
    this.onChangeStatus(value);
  }

  // GroupSelector uses (_, newGroups). Adapt to the form's field setter and
  // mirror onto event so the BBCode build picks it up.
  @action
  handleInviteesChange(_, newInvitees) {
    this.formApi?.set("rawInvitees", newInvitees);
    this.event.rawInvitees = newInvitees;
  }

  @action
  handleHostsChange(usernames, { set }) {
    set("hosts", usernames);
    this.event.hosts = usernames.map((username) => ({ username }));
  }

  @action
  handleRecurrenceChange(value, { set }) {
    set("recurrence", value);
    this.setRecurrence(value);
  }

  @action
  handleRecurringTopicModeChange(value, { set }) {
    const recurringTopicMode = value || null;
    set("recurringTopicMode", recurringTopicMode);
    this.event.recurringTopicMode = recurringTopicMode;

    if (recurringTopicMode !== "create_next_topic") {
      set("recurringTopicModeResetOnSuccessor", false);
      this.event.recurringTopicModeResetOnSuccessor = false;

      set("recurringTopicModeNotifyOnSiteDefaultChange", true);
      this.event.recurringTopicModeNotifyOnSiteDefaultChange = true;
    }
  }

  @action
  handleRecurringTopicModeResetOnSuccessorChange(value, { set }) {
    this.syncFieldToEvent("recurringTopicModeResetOnSuccessor", value, { set });

    if (!value) {
      this.syncFieldToEvent(
        "recurringTopicModeNotifyOnSiteDefaultChange",
        true,
        { set }
      );
    }
  }

  @action
  handleImageChange(value, { set }) {
    set("imageUpload", value?.url ?? null);
    this.event.imageUpload = value ?? null;
  }

  @action
  handleTimezoneChange(value, { set }) {
    set("timezone", value);
    // setNewTimezone re-anchors the dates in the new zone.
    this.setNewTimezone(value);
  }

  @action
  handleReminderFieldChange(field, index, value, { set, name }) {
    set(name, value);
    if (!this.event.reminders?.[index]) {
      return;
    }
    this.event.reminders = this.event.reminders.map((r, i) =>
      i === index ? { ...r, [field]: value } : r
    );
  }

  @action
  handleAddReminder(addItemToCollection) {
    const def = defaultReminderFor({
      startsAt: this.startsAt,
      endsAt: this.endsAt,
      allDay: this.allDay,
    });
    const reminder = {
      type: this.allowsRsvps ? def.type : "bumpTopic",
      value: def.value,
      unit: def.unit,
      period: def.period,
    };
    this.event.addReminder(reminder);
    addItemToCollection("reminders", { ...reminder });
  }

  @action
  handleRemoveReminder(index, collectionRemove) {
    this.event.reminders.splice(index, 1);
    collectionRemove(index);
  }

  @action
  revealUrl() {
    this.urlRevealed = true;
  }

  @action
  onCompactChange(state) {
    this.event.name = state.name;
    this.event.location = state.location || "";
    this.event.description = state.description;
    this.event.timezone = state.timezone;
    this.event.status = state.status;
    this.event.maxAttendees = state.maxAttendees;
    this.event.showLocalTime = state.showLocalTime;
    this.event.chatEnabled = state.chatEnabled;
    this.event.livestream = state.livestream;
    this.event.allowAnonymousLivestream = state.allowAnonymousLivestream;
    this.event.minimal = state.minimal;
    this.event.url = state.url;
    this.event.recordingUrl = state.recording;
    this.event.recurrence = state.recurrence;
    this.event.recurringTopicMode = state.recurringTopicMode;
    this.event.recurringTopicModeResetOnSuccessor =
      state.recurringTopicModeResetOnSuccessor;
    this.event.recurringTopicModeNotifyOnSiteDefaultChange =
      state.recurringTopicModeNotifyOnSiteDefaultChange;
    this.event.recurrenceUntil = state.recurrenceUntil;
    this.event.reminders = state.reminders;
    this.event.rawInvitees = state.allowedGroups
      ? state.allowedGroups.split(",")
      : [];
    this.event.hosts = state.hosts
      ? state.hosts.split(",").map((username) => ({ username }))
      : [];
    this.event.allDay = state.allDay;
    this.event.startsAt = state.startsAt;
    this.event.endsAt = state.endsAt;
    this.event.isClosed = state.closed;
    this.event.imageUpload = state.image ? { url: state.image } : null;
    this.event.customFields = EmberObject.create({
      ...(state.customFields || {}),
    });
    this.allDay = state.allDay;
    this.startsAt = state.startsAt;
    this.endsAt = state.endsAt;

    if (state.status === "standalone") {
      this.attendanceMode = "none";
    } else if (state.maxAttendees) {
      this.attendanceMode = "upTo";
      this.previousMaxAttendees = state.maxAttendees;
    } else {
      this.attendanceMode = "unlimited";
    }
    if (state.status && state.status !== "standalone") {
      this.previousRsvpStatus = state.status;
    }
  }

  @action
  toggleAdvanced() {
    if (this.isAdvancedScreen) {
      // Leaving advanced — drop the stale form API reference.
      this.formApi = null;
      this.screen = "compact";
    } else {
      // Entering advanced — re-snapshot from the (possibly compact-edited)
      // event before the form mounts.
      this.formData = this.#snapshotFormData();
      this.urlRevealed ||= !!this.event.url;
      this.screen = "advanced";
    }
  }

  @action
  updateAllDay(allDay) {
    const prev = this.#captureConfig();
    this.allDay = allDay;
    this.event.allDay = allDay;

    const { startsAt, endsAt } = allDayTransition({
      startsAt: this.startsAt,
      endsAt: this.endsAt,
      timezone: this.event.timezone || "UTC",
      allDay,
    });
    this.startsAt = startsAt;
    this.event.startsAt = startsAt;
    this.endsAt = endsAt;
    this.event.endsAt = endsAt;

    this.#reconcileReminder(prev);
  }

  @action
  groupFinder(term) {
    return Group.findAll({ term, ignore_automatic: true });
  }

  @action
  setCustomField(field, value, { set, name }) {
    set(name, value);
    this.event.customFields = EmberObject.create({
      ...this.event.customFields,
      [field]: value,
    });
  }

  @action
  onChangeDates(dates) {
    const prev = this.#captureConfig();
    this.event.startsAt = dates.from;
    this.event.endsAt = dates.to;
    this.startsAt = dates.from;
    this.endsAt = dates.to;
    this.#reconcileReminder(prev);
  }

  @action
  onChangeStartsAt(set, value) {
    const to = adjustedRangeEnd(value, this.endsAt, { dateOnly: this.allDay });
    this.onChangeDates({ from: value, to });
    set(value);
  }

  @action
  onChangeEndsAt(set, value) {
    const to = adjustedRangeEnd(this.startsAt, value, {
      dateOnly: this.allDay,
    });
    this.onChangeDates({ from: this.startsAt, to });
    set(to);
  }

  @action
  setAttendanceMode(mode, value) {
    this.attendanceMode = mode;
    const next = attendanceTransition({
      mode,
      status: this.event.status,
      maxAttendees: this.event.maxAttendees,
      reminders: this.event.reminders,
      previousRsvpStatus: this.previousRsvpStatus,
      previousMaxAttendees: this.previousMaxAttendees,
      value,
    });
    this.event.status = next.status;
    this.event.maxAttendees = next.maxAttendees;
    this.event.reminders = next.reminders;
    this.previousRsvpStatus = next.previousRsvpStatus;
    this.previousMaxAttendees = next.previousMaxAttendees;
    this.formApi?.setProperties({
      attendanceMode: mode,
      maxAttendees: next.maxAttendees,
      eventType:
        next.status === "standalone"
          ? this.previousRsvpStatus || "public"
          : next.status,
    });
    this.#syncRemindersToForm();
  }

  @action
  onChangeStatus(newStatus) {
    this.event.rawInvitees = [];
    this.event.status = newStatus;
    this.formApi?.set("rawInvitees", []);
  }

  @action
  setRecurrence(newRecurrence) {
    if (!newRecurrence) {
      this.event.recurrence = null;
      this.event.recurrenceUntil = null;
      return;
    }

    this.event.recurrence = newRecurrence;
  }

  @action
  setRecurrenceUntil(until) {
    if (!until) {
      this.event.recurrenceUntil = null;
    } else {
      // The picked day is read back in the event's timezone.
      this.event.recurrenceUntil = eventDateInTimezone(
        until.format("YYYY-MM-DD"),
        this.event.timezone
      )
        .endOf("day")
        .toDate();
    }
  }

  @action
  setNewTimezone(newTz) {
    const until = this.recurrenceUntil;
    // Without a timezone the event is read as UTC.
    const tz = newTz || "UTC";
    this.event.timezone = newTz;
    this.event.startsAt = moment.tz(
      this.startsAt.format("YYYY-MM-DDTHH:mm"),
      tz
    );
    this.event.endsAt = this.endsAt
      ? moment.tz(this.endsAt.format("YYYY-MM-DDTHH:mm"), tz)
      : null;
    this.startsAt = moment(this.event.startsAt).tz(tz);
    this.endsAt = this.event.endsAt ? moment(this.event.endsAt).tz(tz) : null;
    this.setRecurrenceUntil(until);
  }

  @action
  async destroyPostEvent() {
    try {
      const confirmResult = await this.dialog.yesNoConfirm({
        message: i18n(
          "discourse_post_event.builder_modal.delete_confirmation_message"
        ),
      });

      if (confirmResult) {
        const result = await this.args.model.onDelete(this.event);
        if (result) {
          this.args.closeModal();
        }
      }
    } catch (e) {
      this.flash = extractError(e);
    }
  }

  @action
  createEvent() {
    if (!this.startsAt) {
      this.args.closeModal();
      return;
    }

    const eventParams = buildParams(
      this.startsAt,
      this.endsAt,
      this.event,
      this.siteSettings
    );

    this.args.model.toolbarEvent.addText(
      buildEventBlock(eventParams, eventParams.description)
    );
    this.args.closeModal();
  }

  @action
  async updateEvent() {
    try {
      this.isSaving = true;

      await this.args.model.onUpdate(
        this.startsAt,
        this.endsAt,
        this.event,
        this.siteSettings
      );

      this.args.closeModal();
    } catch (e) {
      this.flash = extractError(e);
    } finally {
      this.isSaving = false;
    }
  }

  #initAttendanceMode() {
    if (this.event.status === "standalone") {
      return "none";
    }
    return this.event.maxAttendees ? "upTo" : "unlimited";
  }

  #initStartsAt() {
    if (this.event.allDay) {
      return moment(this.event.startsAt, "YYYY-MM-DD");
    }
    return eventDateInTimezone(this.event.startsAt, this.event.timezone);
  }

  #initEndsAt() {
    if (!this.event.endsAt) {
      return null;
    }
    if (this.event.allDay) {
      return moment(this.event.endsAt, "YYYY-MM-DD");
    }
    return eventDateInTimezone(this.event.endsAt, this.event.timezone);
  }

  #snapshotFormData() {
    return {
      name: this.event.name ?? "",
      location: this.event.location ?? "",
      url: this.event.url ?? "",
      description: this.event.description ?? "",
      startsAt: this.startsAt ?? null,
      endsAt: this.endsAt ?? null,
      allDay: !!this.event.allDay,
      showLocalTime: !!this.event.showLocalTime,
      chatEnabled: !!this.event.chatEnabled,
      livestream: !!this.event.livestream,
      allowAnonymousLivestream: !!this.event.allowAnonymousLivestream,
      recordingUrl: this.event.recordingUrl ?? "",
      attendanceMode: this.attendanceMode,
      maxAttendees: this.event.maxAttendees ?? null,
      eventType:
        this.event.status === "standalone"
          ? this.previousRsvpStatus || "public"
          : this.event.status || "public",
      rawInvitees: this.event.rawInvitees ?? [],
      hosts: (this.event.hosts ?? []).map((host) => host.username),
      recurrence: this.event.recurrence ?? null,
      recurringTopicMode: this.event.recurringTopicMode ?? null,
      recurringTopicModeResetOnSuccessor:
        !!this.event.recurringTopicModeResetOnSuccessor,
      recurringTopicModeNotifyOnSiteDefaultChange:
        this.event.recurringTopicModeNotifyOnSiteDefaultChange !== false,
      imageUpload: this.event.imageUpload?.url ?? null,
      timezone: this.event.timezone ?? null,
      reminders: (this.event.reminders ?? []).map((r) => ({ ...r })),
      customFields: this.#formCustomFields(),
    };
  }

  #formCustomFields() {
    const fields = {};
    for (const [key, value] of Object.entries(this.event.customFields ?? {})) {
      fields[customFieldFormName(key)] = value;
    }
    return fields;
  }

  #livestreamSource() {
    return livestreamSource(this.event.location, this.event.url);
  }

  #resetInvalidLivestream(set) {
    if (!isLivestreamUrl(this.#livestreamSource(), this.siteSettings)) {
      this.syncLivestream(false, { set });
    }
  }

  #syncRemindersToForm() {
    if (!this.formApi) {
      return;
    }
    this.formApi.set(
      "reminders",
      (this.event.reminders ?? []).map((r) => ({ ...r }))
    );
  }

  #captureConfig() {
    return {
      startsAt: this.startsAt,
      endsAt: this.endsAt,
      allDay: this.allDay,
    };
  }

  #reconcileReminder(prevConfig) {
    const next = reconcileDefaultReminder(
      this.event.reminders,
      prevConfig,
      this.#captureConfig()
    );
    if (next !== this.event.reminders) {
      this.event.reminders = next;
    }
  }

  <template>
    <DModal
      class="post-event-builder-modal
        {{if this.isAdvancedScreen 'is-advanced' 'is-compact'}}"
      @closeModal={{@closeModal}}
      @flash={{this.flash}}
      @inline={{@inline}}
      @title={{i18n
        (concat
          "discourse_post_event.builder_modal."
          (if
            this.isAdvancedScreen
            "advanced_settings_title"
            (if this.isEditing "update_event_title" "create_event_title")
          )
        )
      }}
    >
      <:body>
        <DConditionalLoadingSection @isLoading={{this.isSaving}}>
          {{#if this.isAdvancedScreen}}
            <Form
              @data={{this.formData}}
              @onRegisterApi={{this.registerForm}}
              as |form|
            >
              <PluginOutlet
                @name="post-event-builder-form"
                @outletArgs={{lazyHash event=@model.event form=form}}
              >
                <form.Field
                  @format="full"
                  @name="startsAt"
                  @title={{i18n
                    "discourse_post_event.builder_modal.starts_at.label"
                  }}
                  @type="custom"
                  @validation="required"
                  as |field|
                >
                  <field.Control>
                    <DDateTimeInput
                      class="from"
                      @date={{this.startsAt}}
                      @onChange={{fn this.onChangeStartsAt field.set}}
                      @placeholder={{i18n "dates.from_placeholder"}}
                      @showTime={{this.showTime}}
                      @timezone={{@model.event.timezone}}
                    />
                  </field.Control>
                </form.Field>

                <form.Field
                  @format="full"
                  @name="endsAt"
                  @title={{i18n
                    "discourse_post_event.builder_modal.ends_at.label"
                  }}
                  @type="custom"
                  @validation="required"
                  as |field|
                >
                  <field.Control>
                    <DDateTimeInput
                      class="to"
                      @date={{this.endsAt}}
                      @onChange={{fn this.onChangeEndsAt field.set}}
                      @placeholder={{i18n "dates.to_placeholder"}}
                      @relativeDate={{this.startsAt}}
                      @showTime={{this.showTime}}
                      @timezone={{@model.event.timezone}}
                    />
                  </field.Control>
                </form.Field>

                <form.Field
                  @format="full"
                  @name="allDay"
                  @onSet={{this.handleAllDayChange}}
                  @title={{i18n
                    "discourse_post_event.builder_modal.all_day.label"
                  }}
                  @type="checkbox"
                  as |field|
                >
                  <field.Control>
                    {{i18n
                      "discourse_post_event.builder_modal.all_day.description"
                    }}
                  </field.Control>
                </form.Field>

                <form.Field
                  @format="full"
                  @name="name"
                  @onSet={{fn this.syncFieldToEvent "name"}}
                  @title={{i18n
                    "discourse_post_event.builder_modal.name.label"
                  }}
                  @type="input"
                  as |field|
                >
                  <field.Control
                    placeholder={{i18n
                      "discourse_post_event.builder_modal.name.placeholder"
                    }}
                  />
                </form.Field>

                <form.Field
                  @format="full"
                  @name="location"
                  @onSet={{fn this.syncLinkToEvent "location"}}
                  @title={{i18n this.locationLabel}}
                  @type="input"
                  as |field|
                >
                  <field.Control
                    placeholder={{i18n
                      "discourse_post_event.builder_modal.location.placeholder"
                    }}
                  />
                </form.Field>

                {{#if this.urlRevealed}}
                  <form.Field
                    @format="full"
                    @name="url"
                    @onSet={{fn this.syncLinkToEvent "url"}}
                    @title={{i18n
                      "discourse_post_event.builder_modal.url.label"
                    }}
                    @type="input"
                    as |field|
                  >
                    <field.Control
                      placeholder={{i18n
                        "discourse_post_event.builder_modal.url.placeholder"
                      }}
                    />
                  </form.Field>
                {{else}}
                  <form.Container @format="full">
                    <DButton
                      class="btn-default add-event-url"
                      @action={{this.revealUrl}}
                      @icon="plus"
                      @label="discourse_post_event.builder_modal.url.add"
                    />
                  </form.Container>
                {{/if}}

                {{#if this.showLivestream}}
                  <form.Field
                    @format="full"
                    @name="livestream"
                    @onSet={{this.syncLivestream}}
                    @title={{i18n
                      "discourse_post_event.builder_modal.livestream.label"
                    }}
                    @type="checkbox"
                    as |field|
                  >
                    <field.Control>
                      {{i18n
                        "discourse_post_event.builder_modal.livestream.checkbox_label"
                      }}
                    </field.Control>
                  </form.Field>

                  {{#if this.event.livestream}}
                    <form.Field
                      @format="full"
                      @name="allowAnonymousLivestream"
                      @onSet={{fn
                        this.syncFieldToEvent
                        "allowAnonymousLivestream"
                      }}
                      @title={{i18n
                        "discourse_post_event.allow_anonymous_livestream"
                      }}
                      @type="checkbox"
                      as |field|
                    >
                      <field.Control />
                    </form.Field>
                  {{/if}}
                {{/if}}

                {{#if this.showRecording}}
                  <form.Field
                    @format="full"
                    @name="recordingUrl"
                    @onSet={{fn this.syncFieldToEvent "recordingUrl"}}
                    @title={{i18n
                      "discourse_post_event.builder_modal.recording.label"
                    }}
                    @type="input-url"
                    as |field|
                  >
                    <field.Control
                      placeholder={{i18n
                        "discourse_post_event.builder_modal.recording.placeholder"
                      }}
                    />
                  </form.Field>
                {{/if}}

                <form.Field
                  @format="full"
                  @name="description"
                  @onSet={{fn this.syncFieldToEvent "description"}}
                  @title={{i18n
                    "discourse_post_event.builder_modal.description.label"
                  }}
                  @type="textarea"
                  as |field|
                >
                  <field.Control
                    placeholder={{i18n
                      "discourse_post_event.builder_modal.description.placeholder"
                    }}
                    @autoResize={{true}}
                  />
                </form.Field>

                <form.Field
                  @format="full"
                  @name="attendanceMode"
                  @onSet={{this.handleAttendanceModeChange}}
                  @title={{i18n
                    "discourse_post_event.builder_modal.attendance.label"
                  }}
                  @type="radio-group"
                  @validation="required"
                  as |field|
                >
                  <field.Control as |radioGroup|>
                    <radioGroup.Radio @value="unlimited" as |radio|>
                      <radio.Title>
                        {{i18n
                          "discourse_post_event.builder_modal.attendance.unlimited"
                        }}
                      </radio.Title>
                    </radioGroup.Radio>
                    <radioGroup.Radio @value="upTo" as |radio|>
                      <radio.Title>
                        {{i18n
                          "discourse_post_event.builder_modal.attendance.up_to"
                        }}
                      </radio.Title>
                      <radio.Description>
                        <form.Field
                          @disabled={{not (eq field.value "upTo")}}
                          @name="maxAttendees"
                          @onSet={{this.handleMaxAttendeesChange}}
                          @showTitle={{false}}
                          @title={{i18n
                            "discourse_post_event.builder_modal.max_attendees.label"
                          }}
                          @type="input-number"
                          as |maxField|
                        >
                          <maxField.Control min="0" />
                        </form.Field>
                      </radio.Description>
                    </radioGroup.Radio>
                    <radioGroup.Radio @value="none" as |radio|>
                      <radio.Title>
                        {{i18n
                          "discourse_post_event.builder_modal.attendance.none"
                        }}
                      </radio.Title>
                    </radioGroup.Radio>
                  </field.Control>
                </form.Field>

                {{#if this.allowsRsvps}}
                  <form.Field
                    @format="full"
                    @name="eventType"
                    @onSet={{this.handleEventTypeChange}}
                    @title={{i18n
                      "discourse_post_event.builder_modal.event_type.label"
                    }}
                    @type="radio-group"
                    @validation="required"
                    as |field|
                  >
                    <field.Control as |radioGroup|>
                      <radioGroup.Radio @value="public" as |radio|>
                        <radio.Title>
                          {{i18n
                            "discourse_post_event.builder_modal.event_type.public.title"
                          }}
                        </radio.Title>
                        <radio.Description>
                          {{i18n
                            "discourse_post_event.builder_modal.event_type.public.description"
                          }}
                        </radio.Description>
                      </radioGroup.Radio>
                      <radioGroup.Radio @value="private" as |radio|>
                        <radio.Title>
                          {{i18n
                            "discourse_post_event.builder_modal.event_type.private.title"
                          }}
                        </radio.Title>
                        <radio.Description>
                          {{i18n
                            "discourse_post_event.builder_modal.event_type.private.description"
                          }}
                        </radio.Description>
                      </radioGroup.Radio>
                    </field.Control>
                  </form.Field>

                  {{#if (eq @model.event.status "private")}}
                    <form.Field
                      @format="full"
                      @name="rawInvitees"
                      @title={{i18n
                        "discourse_post_event.builder_modal.invitees.label"
                      }}
                      @type="custom"
                      as |field|
                    >
                      <field.Control>
                        {{! TODO (select-kit-replacement-cleanup) }}
                        {{#if this.siteSettings.enable_new_select_controls}}
                          <DSelectGroup
                            @automatic={{false}}
                            @describedBy={{field.describedBy}}
                            @emit="names"
                            @id={{field.id}}
                            @multiple={{true}}
                            @onChange={{fn this.handleInviteesChange null}}
                            @texts={{hash
                              ariaLabel=field.title
                              placeholder=(i18n
                                "topic.invite_private.group_name"
                              )
                            }}
                            @value={{field.value}}
                          />
                        {{else}}
                          {{! TODO (select-kit-replacement-cleanup) }}
                          <GroupSelector
                            @groupFinder={{this.groupFinder}}
                            @groupNames={{field.value}}
                            @onChangeCallback={{this.handleInviteesChange}}
                            @placeholderKey="topic.invite_private.group_name"
                          />
                        {{/if}}
                      </field.Control>
                    </form.Field>
                  {{/if}}
                {{/if}}

                <form.Field
                  @description={{i18n
                    "discourse_post_event.builder_modal.hosts.description"
                  }}
                  @format="full"
                  @name="hosts"
                  @onSet={{this.handleHostsChange}}
                  @title={{i18n
                    "discourse_post_event.builder_modal.hosts.label"
                  }}
                  @type="custom"
                  as |field|
                >
                  <field.Control>
                    {{! TODO (select-kit-replacement-cleanup) }}
                    {{#if this.siteSettings.enable_new_select_controls}}
                      <DSelectUser
                        @describedBy={{field.describedBy}}
                        @disabled={{field.disabled}}
                        @id={{field.id}}
                        @invalid={{if field.error true false}}
                        @maximum={{MAX_HOSTS}}
                        @multiple={{true}}
                        @onChange={{field.set}}
                        @texts={{hash ariaLabel=field.title}}
                        @value={{field.value}}
                      />
                    {{else}}
                      {{! TODO (select-kit-replacement-cleanup) }}
                      <UserChooser
                        @onChange={{field.set}}
                        @options={{hash maximum=MAX_HOSTS}}
                        @value={{field.value}}
                      />
                    {{/if}}
                  </field.Control>
                </form.Field>

                <form.Field
                  @format="full"
                  @name="timezone"
                  @onSet={{this.handleTimezoneChange}}
                  @title={{i18n
                    "discourse_post_event.builder_modal.timezone.label"
                  }}
                  @type="custom"
                  @validation="required"
                  as |field|
                >
                  <field.Control>
                    {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
                    {{#if this.siteSettings.enable_new_select_controls}}
                      <DSelectTimezone
                        @clearMode="button"
                        @describedBy={{field.describedBy}}
                        @id={{field.id}}
                        @identifier="post-event-timezone"
                        @invalid={{if field.error true false}}
                        @onChange={{field.set}}
                        @showCurrentTime={{false}}
                        @value={{field.value}}
                      />
                    {{else}}
                      <TimezoneInput
                        @none="discourse_post_event.builder_modal.timezone.remove_timezone"
                        @onChange={{field.set}}
                        @value={{field.value}}
                      />
                    {{/if}}
                  </field.Control>
                </form.Field>

                <form.Field
                  @format="full"
                  @name="showLocalTime"
                  @onSet={{fn this.syncFieldToEvent "showLocalTime"}}
                  @title={{i18n
                    "discourse_post_event.builder_modal.show_local_time.label"
                  }}
                  @type="checkbox"
                  as |field|
                >
                  <field.Control>
                    {{i18n
                      "discourse_post_event.builder_modal.show_local_time.description"
                      timezone=@model.event.timezone
                    }}
                  </field.Control>
                </form.Field>

                <form.Container
                  class="reminders"
                  @format="full"
                  @optional={{true}}
                  @title={{i18n
                    "discourse_post_event.builder_modal.reminders.label"
                  }}
                >
                  <form.Collection
                    class="reminders-list"
                    @name="reminders"
                    as |collection index|
                  >
                    <div class="reminder-item">
                      <collection.Field
                        class="reminder-type"
                        @name="type"
                        @onSet={{fn
                          this.handleReminderFieldChange
                          "type"
                          index
                        }}
                        @showTitle={{false}}
                        @title={{i18n
                          "discourse_post_event.builder_modal.reminders.types.notification"
                        }}
                        @type="select"
                        @validation="required"
                        as |field|
                      >
                        <field.Control
                          @options={{this.reminderTypes}}
                          @valueField="value"
                          @variant="static"
                        />
                      </collection.Field>

                      <collection.Field
                        class="reminder-value"
                        @name="value"
                        @onSet={{fn
                          this.handleReminderFieldChange
                          "value"
                          index
                        }}
                        @showTitle={{false}}
                        @title={{i18n
                          "discourse_post_event.builder_modal.reminders.label"
                        }}
                        @type="input-number"
                        as |field|
                      >
                        <field.Control min="0" />
                      </collection.Field>

                      <collection.Field
                        class="reminder-unit"
                        @name="unit"
                        @onSet={{fn
                          this.handleReminderFieldChange
                          "unit"
                          index
                        }}
                        @showTitle={{false}}
                        @title={{i18n
                          "discourse_post_event.builder_modal.reminders.units.minutes"
                        }}
                        @type="select"
                        @validation="required"
                        as |field|
                      >
                        <field.Control
                          @options={{this.reminderUnits}}
                          @valueField="value"
                          @variant="static"
                        />
                      </collection.Field>

                      <div class="reminder-period">
                        {{i18n
                          "discourse_post_event.builder_modal.reminders.periods.before"
                        }}

                        <DButton
                          class="btn-default remove-reminder"
                          @action={{fn
                            this.handleRemoveReminder
                            index
                            collection.remove
                          }}
                          @icon="xmark"
                        />
                      </div>
                    </div>
                  </form.Collection>

                  <DButton
                    class="btn-default add-reminder"
                    @action={{fn
                      this.handleAddReminder
                      form.addItemToCollection
                    }}
                    @disabled={{this.addReminderDisabled}}
                    @icon="plus"
                    @label="discourse_post_event.builder_modal.add_reminder"
                  />
                </form.Container>

                <form.Field
                  @format="full"
                  @name="recurrence"
                  @onSet={{this.handleRecurrenceChange}}
                  @title={{i18n
                    "discourse_post_event.builder_modal.recurrence.label"
                  }}
                  @type="select"
                  as |field|
                >
                  <field.Control
                    @nonePlaceholder={{if
                      this.siteSettings.enable_new_select_controls
                      (i18n
                        "discourse_post_event.builder_modal.recurrence.none"
                      )
                    }}
                    @options={{this.availableRecurrences}}
                    @variant="static"
                  />
                </form.Field>

                {{#if @model.event.recurrence}}
                  <form.Container
                    class="recurrence-until"
                    @format="full"
                    @title={{i18n
                      "discourse_post_event.builder_modal.recurrence_until.label"
                    }}
                  >
                    <DDateInput
                      @date={{this.recurrenceUntil}}
                      @onChange={{this.setRecurrenceUntil}}
                    />
                  </form.Container>

                  {{#if this.canOverrideRecurringTopicMode}}
                    <form.Field
                      @description={{i18n
                        "discourse_post_event.builder_modal.recurring_topic_mode.description"
                      }}
                      @format="full"
                      @name="recurringTopicMode"
                      @onSet={{this.handleRecurringTopicModeChange}}
                      @title={{i18n
                        "discourse_post_event.builder_modal.recurring_topic_mode.label"
                      }}
                      @type="select"
                      as |field|
                    >
                      <field.Control
                        @nonePlaceholder={{this.siteDefaultRecurringTopicModeLabel}}
                        @options={{this.recurringTopicModeOptions}}
                        @variant="static"
                      />
                    </form.Field>
                  {{else}}
                    <form.Container
                      class="recurring-topic-mode-readonly"
                      @format="full"
                      @title={{i18n
                        "discourse_post_event.builder_modal.recurring_topic_mode.label"
                      }}
                    >
                      {{i18n
                        "discourse_post_event.builder_modal.recurring_topic_mode.readonly"
                        mode=this.effectiveRecurringTopicModeLabel
                      }}
                    </form.Container>
                  {{/if}}

                  {{#if this.showRecurringTopicModeResetOnSuccessor}}
                    <form.Field
                      @description={{i18n
                        "discourse_post_event.builder_modal.recurring_topic_mode_reset_on_successor.description"
                      }}
                      @format="full"
                      @name="recurringTopicModeResetOnSuccessor"
                      @onSet={{this.handleRecurringTopicModeResetOnSuccessorChange}}
                      @title={{i18n
                        "discourse_post_event.builder_modal.recurring_topic_mode_reset_on_successor.label"
                      }}
                      @type="checkbox"
                      as |field|
                    >
                      <field.Control />
                    </form.Field>
                  {{/if}}

                  {{#if this.showRecurringTopicModeNotificationPreference}}
                    <form.Field
                      @description={{i18n
                        "discourse_post_event.builder_modal.recurring_topic_mode_notify_on_site_default_change.description"
                      }}
                      @disabled={{not
                        this.canChangeRecurringTopicModeNotificationPreference
                      }}
                      @format="full"
                      @name="recurringTopicModeNotifyOnSiteDefaultChange"
                      @onSet={{fn
                        this.syncFieldToEvent
                        "recurringTopicModeNotifyOnSiteDefaultChange"
                      }}
                      @title={{i18n
                        "discourse_post_event.builder_modal.recurring_topic_mode_notify_on_site_default_change.label"
                      }}
                      @type="checkbox"
                      as |field|
                    >
                      <field.Control />
                    </form.Field>
                  {{/if}}
                {{/if}}

                {{#if this.showChat}}
                  <form.Field
                    @format="full"
                    @name="chatEnabled"
                    @onSet={{fn this.syncFieldToEvent "chatEnabled"}}
                    @title={{i18n
                      "discourse_post_event.builder_modal.allow_chat.label"
                    }}
                    @type="checkbox"
                    as |field|
                  >
                    <field.Control>
                      {{i18n
                        "discourse_post_event.builder_modal.allow_chat.checkbox_label"
                      }}
                    </field.Control>
                  </form.Field>
                {{/if}}

                {{#if this.allowedCustomFields.length}}
                  <PluginOutlet
                    @name="discourse-post-event-builder-custom-fields"
                    @outletArgs={{lazyHash event=@model.event form=form}}
                  >
                    <form.Container
                      class="form-kit__container-custom-fields"
                      @format="full"
                      @subtitle={{i18n
                        "discourse_post_event.builder_modal.custom_fields.description"
                      }}
                      @title={{i18n
                        "discourse_post_event.builder_modal.custom_fields.label"
                      }}
                    >
                      <form.Object @name="customFields" as |customFields|>
                        {{#each this.allowedCustomFields as |customField|}}
                          <customFields.Field
                            @format="full"
                            @name={{customField.name}}
                            @onSet={{fn this.setCustomField customField.field}}
                            @title={{customField.field}}
                            @type="input"
                            as |field|
                          >
                            <field.Control
                              placeholder={{i18n
                                "discourse_post_event.builder_modal.custom_fields.placeholder"
                              }}
                            />
                          </customFields.Field>
                        {{/each}}
                      </form.Object>
                    </form.Container>
                  </PluginOutlet>
                {{/if}}

                <form.Field
                  @format="full"
                  @name="imageUpload"
                  @onSet={{this.handleImageChange}}
                  @title={{i18n
                    "discourse_post_event.builder_modal.image.label"
                  }}
                  @type="image"
                  as |field|
                >
                  <field.Control @type="event_image" />
                </form.Field>
              </PluginOutlet>
            </Form>
          {{else}}
            <div class="composer-event-node">
              <CompactEventEditor
                @hideAdvanced={{true}}
                @initialState={{this.compactInitialState}}
                @namePlaceholder={{this.namePlaceholder}}
                @onChange={{this.onCompactChange}}
              />
            </div>
          {{/if}}
        </DConditionalLoadingSection>
      </:body>
      <:footer>
        {{#if @model.onUpdate}}
          <DButton
            class="btn-primary"
            @action={{this.updateEvent}}
            @icon="calendar-day"
            @label="discourse_post_event.builder_modal.update"
          />

          <DButton
            class="btn-danger"
            @action={{this.destroyPostEvent}}
            @icon="trash-can"
          />
        {{else}}
          <DButton
            class="btn-primary"
            @action={{this.createEvent}}
            @icon="calendar-day"
            @label="discourse_post_event.builder_modal.create"
          />
        {{/if}}

        {{#if this.showScreenToggle}}
          <AdvancedModeToggle
            @active={{this.isAdvancedScreen}}
            @onToggle={{this.toggleAdvanced}}
          />
        {{/if}}
      </:footer>
    </DModal>
  </template>
}
