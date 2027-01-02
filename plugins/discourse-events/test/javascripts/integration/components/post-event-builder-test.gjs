import { getOwner } from "@ember/owner";
import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { NO_VALUE_OPTION } from "discourse/ui-kit/d-native-select";
import PostEventBuilder from "discourse/plugins/discourse-events/discourse/components/modal/post-event-builder";
import DiscoursePostEventEvent from "discourse/plugins/discourse-events/discourse/models/discourse-post-event-event";

function eventWith(attrs = {}) {
  return DiscoursePostEventEvent.create({
    name: "My event",
    starts_at: "2022-07-01T10:00:00Z",
    ends_at: "2022-07-01T11:00:00Z",
    timezone: "UTC",
    status: "public",
    reminders: [],
    raw_invitees: [],
    custom_fields: {},
    ...attrs,
  });
}

async function renderAdvanced(event, modelOverrides = {}) {
  const model = {
    event,
    initialScreen: "advanced",
    onUpdate: () => {},
    toolbarEvent: {},
    ...modelOverrides,
  };
  const closeModal = () => {};

  await render(
    <template>
      <PostEventBuilder
        @closeModal={{closeModal}}
        @inline={{true}}
        @model={{model}}
      />
    </template>
  );
}

module("Integration | Component | Modal | PostEventBuilder", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    const store = getOwner(this).lookup("service:store");
    this.user = store.createRecord("user", {
      username: "tom",
      id: 1,
      admin: true,
    });

    getOwner(this).unregister("service:current-user");
    getOwner(this).register("service:current-user", this.user, {
      instantiate: false,
    });
  });

  test("reminder edits persist in advanced settings and the saved event", async function (assert) {
    const event = eventWith({
      reminders: [
        { type: "notification", value: 15, unit: "minutes", period: "before" },
        { type: "notification", value: 30, unit: "minutes", period: "before" },
      ],
    });
    let savedEvent;
    await renderAdvanced(event, {
      onUpdate: (startsAt, endsAt, updatedEvent) => {
        savedEvent = updatedEvent;
      },
    });

    await fillIn('[data-name="reminders.1.value"] input', "2");
    assert
      .dom('[data-name="reminders.1.value"] input')
      .hasValue("2", "the number does not reset");

    await formKit().field("reminders.1.unit").select("hours");
    assert
      .dom('[data-name="reminders.1.unit"] select')
      .hasValue("hours", "the unit does not reset");

    await fillIn('[data-name="location"] input', "Sydney");
    assert
      .dom('[data-name="reminders.1.value"] input')
      .hasValue("2", "the number survives another field edit");
    assert
      .dom('[data-name="reminders.1.unit"] select')
      .hasValue("hours", "the unit survives another field edit");

    await click(".btn-primary");
    assert.strictEqual(
      Number(savedEvent.reminders[1].value),
      2,
      "saves the edited number"
    );
    assert.strictEqual(
      savedEvent.reminders[1].unit,
      "hours",
      "saves the edited unit"
    );
    assert.strictEqual(
      Number(savedEvent.reminders[0].value),
      15,
      "leaves the other reminder unchanged"
    );
    assert.strictEqual(
      savedEvent.reminders[0].unit,
      "minutes",
      "leaves the other unit unchanged"
    );
  });

  test("deleting passes the event to onDelete", async function (assert) {
    sinon
      .stub(getOwner(this).lookup("service:dialog"), "yesNoConfirm")
      .resolves(true);
    const event = eventWith({ id: 42 });
    let deletedEvent;
    await renderAdvanced(event, {
      onDelete: (value) => {
        deletedEvent = value;
      },
    });

    await click(".btn-danger");

    assert.strictEqual(deletedEvent?.id, 42);
  });

  test("advanced screen renders an existing image upload as its URL", async function (assert) {
    const event = eventWith({
      image_upload: {
        url: "/uploads/default/original/1X/test-event-image.png",
        short_url: "upload://test-event-image",
      },
    });

    await renderAdvanced(event);

    assert
      .dom(`[data-name="imageUpload"] .file-uploader`)
      .hasClass("has-image", "the image control shows the uploaded image");
    assert
      .dom(`[data-name="imageUpload"] .file-uploader__preview`)
      .hasAttribute(
        "style",
        /url\(\/uploads\/default\/original\/1X\/test-event-image\.png\)/,
        "renders the upload url, not the raw object"
      );
  });

  test("advanced screen renders a custom field whose name contains a dash", async function (assert) {
    this.siteSettings.discourse_post_event_allowed_custom_fields = "field-aa";

    const event = eventWith();

    await renderAdvanced(event);

    assert
      .dom(`[data-name="customFields.field_aa"] input`)
      .exists("renders the dashed custom field without crashing");
  });

  test("clears livestream when the location stops being a URL", async function (assert) {
    this.siteSettings.chat_enabled = true;

    const event = eventWith({
      location: "https://zoom.us/j/123456789",
      livestream: true,
    });

    await renderAdvanced(event);

    assert
      .dom(`[data-name="livestream"]`)
      .exists("the livestream field shows while the location is a URL");

    await fillIn(`[data-name="location"] input`, "Room 5");

    assert
      .dom(`[data-name="livestream"]`)
      .doesNotExist("the livestream field is hidden for a non-URL location");
    assert.false(
      event.livestream,
      "livestream is reset so it is not submitted for a non-URL location"
    );
  });

  test("typed custom field keeps its value when the location is edited", async function (assert) {
    this.siteSettings.discourse_post_event_allowed_custom_fields = "test1";

    const event = eventWith();

    let updatedEvent = null;
    await renderAdvanced(event, {
      onUpdate: (startsAt, endsAt, savedEvent) => {
        updatedEvent = savedEvent;
      },
    });

    await fillIn(`[data-name="customFields.test1"] input`, "hello");
    await fillIn(`[data-name="location"] input`, "Sydney");

    assert
      .dom(`[data-name="customFields.test1"] input`)
      .hasValue("hello", "the custom field is not visually cleared");

    await click(".btn-primary");
    assert.strictEqual(
      updatedEvent.customFields.test1,
      "hello",
      "the custom field value is part of the saved event"
    );
  });

  test("editing a local-time event preserves its wall-clock time", async function (assert) {
    const event = eventWith({
      starts_at: "2026-09-30T20:15:00",
      ends_at: "2026-09-30T22:15:00",
      timezone: "Europe/Madrid",
      show_local_time: true,
    });

    let savedDates;
    await renderAdvanced(event, {
      onUpdate: (startsAt, endsAt) => {
        savedDates = { startsAt, endsAt };
      },
    });

    await fillIn(`[data-name="description"] textarea`, "Updated description");
    await click(".btn-primary");

    assert.strictEqual(
      savedDates.startsAt.format("YYYY-MM-DD HH:mm Z"),
      "2026-09-30 20:15 +02:00",
      "the start remains anchored to the event timezone"
    );
    assert.strictEqual(
      savedDates.endsAt.format("YYYY-MM-DD HH:mm Z"),
      "2026-09-30 22:15 +02:00",
      "the end remains anchored to the event timezone"
    );
  });

  test("inherited recurring topic behavior displays the site default as the selected option", async function (assert) {
    this.siteSettings.discourse_post_event_recurring_topic_mode = "reuse_topic";
    this.user.set(
      "can_override_discourse_post_event_recurring_topic_mode",
      true
    );

    await renderAdvanced(eventWith({ recurrence: "every_week" }));

    assert
      .dom('[data-name="recurringTopicMode"] select option:checked')
      .hasText("Use site default (Reuse this topic)");
  });

  test("recurring topic overrides work with the new select controls enabled", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    this.siteSettings.discourse_post_event_recurring_topic_mode = "reuse_topic";
    this.user.set(
      "can_override_discourse_post_event_recurring_topic_mode",
      true
    );

    const event = eventWith({ recurrence: "every_week" });

    await renderAdvanced(event);

    const field = formKit().field("recurringTopicMode");
    const control = dSelect('[data-name="recurringTopicMode"] .d-select');

    assert
      .dom(control.labelElement())
      .hasText("Use site default (Reuse this topic)");

    await field.select("create_next_topic");
    assert.strictEqual(event.recurringTopicMode, "create_next_topic");

    await field.selectNone();
    assert.strictEqual(event.recurringTopicMode, null);

    assert
      .dom(control.labelElement())
      .hasText("Use site default (Reuse this topic)");
  });

  test("authorized users can override recurring topic behavior and return to the site default", async function (assert) {
    this.siteSettings.discourse_post_event_recurring_topic_mode =
      "create_next_topic";
    this.user.set(
      "can_override_discourse_post_event_recurring_topic_mode",
      true
    );

    const event = eventWith({
      recurrence: "every_week",
      recurring_topic_mode: "reuse_topic",
    });

    await renderAdvanced(event);

    assert
      .dom('[data-name="recurringTopicMode"] select')
      .hasValue("reuse_topic");
    assert
      .dom('[data-name="recurringTopicMode"] select')
      .includesText(
        "Use site default (Create a new topic for each occurrence)",
        "the inherited option explains the current site default"
      );

    await formKit().field("recurringTopicMode").select("create_next_topic");

    assert.strictEqual(
      event.recurringTopicMode,
      "create_next_topic",
      "an explicit override is stored on the Event"
    );

    await formKit().field("recurringTopicMode").select(NO_VALUE_OPTION);

    assert.strictEqual(
      event.recurringTopicMode,
      null,
      "returning to the site default removes the explicit override"
    );
  });

  test("authorized users can return an explicit create-next override to the site default after the next occurrence", async function (assert) {
    this.user.set(
      "can_override_discourse_post_event_recurring_topic_mode",
      true
    );
    this.user.set(
      "can_reset_discourse_post_event_recurring_topic_mode_on_successor",
      true
    );

    const event = eventWith({
      recurrence: "every_week",
      recurring_topic_mode: "create_next_topic",
      recurring_topic_mode_reset_on_successor: false,
    });

    await renderAdvanced(event);

    assert
      .dom(
        '[data-name="recurringTopicModeResetOnSuccessor"] input[type="checkbox"]'
      )
      .isNotChecked("the override carries forward by default");

    await click(
      '[data-name="recurringTopicModeResetOnSuccessor"] input[type="checkbox"]'
    );

    assert.true(
      event.recurringTopicModeResetOnSuccessor,
      "checking the option requests inheritance on the successor"
    );
  });

  test("persistent overrides always show notification enabled and locked on", async function (assert) {
    this.user.set(
      "can_override_discourse_post_event_recurring_topic_mode",
      true
    );

    const event = eventWith({
      recurrence: "every_week",
      recurring_topic_mode: "reuse_topic",
      recurring_topic_mode_notify_on_site_default_change: true,
      recurring_topic_mode_overridden_by_id: this.user.id,
    });

    await renderAdvanced(event);

    assert
      .dom(
        '[data-name="recurringTopicModeNotifyOnSiteDefaultChange"] input[type="checkbox"]'
      )
      .isChecked("persistent overrides always notify their owner");

    assert
      .dom(
        '[data-name="recurringTopicModeNotifyOnSiteDefaultChange"] input[type="checkbox"]'
      )
      .isDisabled("persistent override notifications cannot be disabled");
  });

  test("the override owner can opt out for a temporary override", async function (assert) {
    this.user.set(
      "can_override_discourse_post_event_recurring_topic_mode",
      true
    );
    this.user.set(
      "can_reset_discourse_post_event_recurring_topic_mode_on_successor",
      true
    );

    const event = eventWith({
      recurrence: "every_week",
      recurring_topic_mode: "create_next_topic",
      recurring_topic_mode_reset_on_successor: true,
      recurring_topic_mode_notify_on_site_default_change: true,
      recurring_topic_mode_overridden_by_id: this.user.id,
    });

    await renderAdvanced(event);

    assert
      .dom(
        '[data-name="recurringTopicModeNotifyOnSiteDefaultChange"] input[type="checkbox"]'
      )
      .isChecked();

    assert
      .dom(
        '[data-name="recurringTopicModeNotifyOnSiteDefaultChange"] input[type="checkbox"]'
      )
      .isNotDisabled("the recorded override owner may change the preference");

    await click(
      '[data-name="recurringTopicModeNotifyOnSiteDefaultChange"] input[type="checkbox"]'
    );

    assert.false(
      event.recurringTopicModeNotifyOnSiteDefaultChange,
      "the owner's opt-out is stored on the Event"
    );
  });

  test("another editor cannot change a temporary override notification preference", async function (assert) {
    this.user.set(
      "can_override_discourse_post_event_recurring_topic_mode",
      true
    );
    this.user.set(
      "can_reset_discourse_post_event_recurring_topic_mode_on_successor",
      true
    );

    const event = eventWith({
      recurrence: "every_week",
      recurring_topic_mode: "create_next_topic",
      recurring_topic_mode_reset_on_successor: true,
      recurring_topic_mode_notify_on_site_default_change: true,
      recurring_topic_mode_overridden_by_id: 999,
    });

    await renderAdvanced(event);

    assert
      .dom(
        '[data-name="recurringTopicModeNotifyOnSiteDefaultChange"] input[type="checkbox"]'
      )
      .isChecked();

    assert
      .dom(
        '[data-name="recurringTopicModeNotifyOnSiteDefaultChange"] input[type="checkbox"]'
      )
      .isDisabled("only the recorded override owner may opt out");
  });

  test("making a temporary override persistent forces notifications back on", async function (assert) {
    this.user.set(
      "can_override_discourse_post_event_recurring_topic_mode",
      true
    );
    this.user.set(
      "can_reset_discourse_post_event_recurring_topic_mode_on_successor",
      true
    );

    const event = eventWith({
      recurrence: "every_week",
      recurring_topic_mode: "create_next_topic",
      recurring_topic_mode_reset_on_successor: true,
      recurring_topic_mode_notify_on_site_default_change: false,
      recurring_topic_mode_overridden_by_id: this.user.id,
    });

    await renderAdvanced(event);

    assert
      .dom(
        '[data-name="recurringTopicModeNotifyOnSiteDefaultChange"] input[type="checkbox"]'
      )
      .isNotChecked();

    await click(
      '[data-name="recurringTopicModeResetOnSuccessor"] input[type="checkbox"]'
    );

    assert.false(event.recurringTopicModeResetOnSuccessor);
    assert.true(
      event.recurringTopicModeNotifyOnSiteDefaultChange,
      "persistent overrides are forced back to notifying"
    );
  });

  test("users outside the reset groups cannot change reset-on-successor", async function (assert) {
    this.user.set(
      "can_override_discourse_post_event_recurring_topic_mode",
      true
    );
    this.user.set(
      "can_reset_discourse_post_event_recurring_topic_mode_on_successor",
      false
    );

    await renderAdvanced(
      eventWith({
        recurrence: "every_week",
        recurring_topic_mode: "create_next_topic",
      })
    );

    assert
      .dom('[data-name="recurringTopicModeResetOnSuccessor"]')
      .doesNotExist("the reset control is not editable");
  });

  test("users without override permission see the effective inherited recurring topic behavior", async function (assert) {
    this.siteSettings.discourse_post_event_recurring_topic_mode =
      "create_next_topic";
    this.user.set(
      "can_override_discourse_post_event_recurring_topic_mode",
      false
    );

    await renderAdvanced(
      eventWith({
        recurrence: "every_week",
      })
    );

    assert
      .dom('[data-name="recurringTopicMode"]')
      .doesNotExist("there is no editable selector");
    assert
      .dom(".recurring-topic-mode-readonly")
      .includesText(
        "Create a new topic for each occurrence",
        "the effective site-default behavior is still visible"
      );
  });

  test("users without override permission see an existing explicit recurring topic override", async function (assert) {
    this.siteSettings.discourse_post_event_recurring_topic_mode =
      "create_next_topic";
    this.user.set(
      "can_override_discourse_post_event_recurring_topic_mode",
      false
    );

    await renderAdvanced(
      eventWith({
        recurrence: "every_week",
        recurring_topic_mode: "reuse_topic",
      })
    );

    assert
      .dom(".recurring-topic-mode-readonly")
      .includesText(
        "Reuse this topic",
        "the displayed behavior comes from the Event override, not the site default"
      );
  });

  test("recurrence end keeps the picked day in the event timezone", async function (assert) {
    await renderAdvanced(
      eventWith({
        recurrence: "every_day",
        recurrence_until: "2026-06-14 23:59",
        timezone: "Pacific/Kiritimati",
      })
    );
    assert
      .dom(".recurrence-until .date-picker")
      .hasValue("2026-06-14", "reads an offset-less end in the event timezone");

    await fillIn(".recurrence-until .date-picker", "2026-06-15");

    assert.dom(".recurrence-until .date-picker").hasValue("2026-06-15");

    const timezoneInput = selectKit('[data-name="timezone"] .timezone-input');
    await timezoneInput.expand();
    await timezoneInput.selectRowByValue("Pacific/Honolulu");

    assert
      .dom(".recurrence-until .date-picker")
      .hasValue("2026-06-15", "a timezone change keeps the day");
  });

  test("a timezone picked after removing one keeps the start time", async function (assert) {
    let savedStartsAt;
    await renderAdvanced(
      eventWith({
        starts_at: "2026-09-30T20:15:00",
        ends_at: "2026-09-30T22:15:00",
        timezone: "Europe/Madrid",
      }),
      { onUpdate: (startsAt) => (savedStartsAt = startsAt) }
    );

    const timezoneInput = selectKit('[data-name="timezone"] .timezone-input');
    await timezoneInput.expand();
    await timezoneInput.selectNoneRow();
    await timezoneInput.expand();
    await timezoneInput.selectRowByValue("Europe/London");
    await click(".btn-primary");

    assert.strictEqual(
      savedStartsAt.format("YYYY-MM-DD HH:mm Z"),
      "2026-09-30 20:15 +01:00"
    );
  });

  test("typed custom field survives a compact-screen edit in between", async function (assert) {
    this.siteSettings.discourse_post_event_allowed_custom_fields = "test1";

    const event = eventWith({ custom_fields: { test1: "seeded" } });

    let updatedEvent = null;
    await renderAdvanced(event, {
      initialScreen: "compact",
      onUpdate: (startsAt, endsAt, savedEvent) => {
        updatedEvent = savedEvent;
      },
    });

    await click(".advanced-mode-btn");
    await fillIn(`[data-name="customFields.test1"] input`, "typed");

    await click(".advanced-mode-btn");
    await fillIn(".composer-event__location-input", "Sydney");

    await click(".advanced-mode-btn");
    assert
      .dom(`[data-name="customFields.test1"] input`)
      .hasValue("typed", "the advanced screen shows the latest value");

    await click(".btn-primary");
    assert.strictEqual(
      updatedEvent.customFields.test1,
      "typed",
      "the compact edit does not revive the stale value"
    );
  });

  test("advanced screen exposes an existing url so it can be edited", async function (assert) {
    const event = eventWith({ url: "https://meet.example.com/legacy" });
    await renderAdvanced(event);

    assert
      .dom(`[data-name="url"] input`)
      .hasValue(
        "https://meet.example.com/legacy",
        "a defined url is always reachable, never a hidden field"
      );
    assert
      .dom(".add-event-url")
      .doesNotExist("no add affordance while the field is already shown");

    await fillIn(`[data-name="url"] input`, "");

    assert.strictEqual(
      event.url,
      null,
      "clearing the field clears the event url, so buildParams drops it"
    );
  });

  test("advanced screen offers a recording field once a livestream has ended", async function (assert) {
    const event = eventWith({ livestream: true });
    await renderAdvanced(event);

    await fillIn(`[data-name="recordingUrl"] input`, "https://youtu.be/abc");

    assert.strictEqual(event.recordingUrl, "https://youtu.be/abc");
  });

  test("advanced screen hides the recording field before a livestream ends", async function (assert) {
    const event = eventWith({
      livestream: true,
      starts_at: "2099-07-01T10:00:00Z",
      ends_at: "2099-07-01T11:00:00Z",
    });
    await renderAdvanced(event);

    assert.dom(`[data-name="recordingUrl"]`).doesNotExist();
  });

  test("offers livestream when the url field carries the livestream link", async function (assert) {
    this.siteSettings.chat_enabled = true;

    const event = eventWith({ url: "https://zoom.us/j/123456789" });
    await renderAdvanced(event);

    assert
      .dom(`[data-name="livestream"]`)
      .exists("a livestream link is recognized in either field");

    await fillIn(`[data-name="url"] input`, "https://example.com/tickets");

    assert
      .dom(`[data-name="livestream"]`)
      .doesNotExist("a plain link offers nothing to embed");
    assert.false(
      event.livestream,
      "livestream is reset so it is not submitted for a non-livestream url"
    );
  });

  test("keeps the livestream flag when only the companion url changes", async function (assert) {
    this.siteSettings.chat_enabled = true;

    const event = eventWith({
      location: "https://zoom.us/j/123456789",
      url: "https://example.com/tickets",
      livestream: true,
    });
    await renderAdvanced(event);

    await fillIn(`[data-name="url"] input`, "https://example.com/register");

    assert
      .dom(`[data-name="livestream"]`)
      .exists("the location still carries the stream");
    assert.true(event.livestream, "the flag survives a companion url edit");
  });

  test("ignores a whitespace-only location when the url carries the stream", async function (assert) {
    this.siteSettings.chat_enabled = true;

    const event = eventWith({
      url: "https://zoom.us/j/123456789",
      livestream: true,
    });
    await renderAdvanced(event);

    await fillIn(`[data-name="location"] input`, " ");

    assert
      .dom(`[data-name="livestream"]`)
      .exists("a blank location does not shadow the url");
    assert.true(
      event.livestream,
      "the flag matches what the save path would keep"
    );
  });

  test("the location takes precedence over the url as the livestream source", async function (assert) {
    this.siteSettings.chat_enabled = true;

    const event = eventWith({
      location: "Discourse HQ, Denver",
      url: "https://zoom.us/j/123456789",
    });
    await renderAdvanced(event);

    assert
      .dom(`[data-name="livestream"]`)
      .doesNotExist("a venue event is not streamed from its companion link");
  });

  test("advanced screen hides the url field behind an add button when unset", async function (assert) {
    const event = eventWith();
    await renderAdvanced(event);

    assert.dom(`[data-name="url"] input`).doesNotExist("starts collapsed");
    assert
      .dom(`[data-name="location"] label`)
      .includesText(
        "Location or URL",
        "location covers both meanings while it is the only link field"
      );

    await click(".add-event-url");

    assert.dom(`[data-name="url"] input`).exists("the add button reveals it");
    assert
      .dom(`[data-name="location"] label`)
      .doesNotIncludeText(
        "or URL",
        "the label narrows once url has its own field"
      );
  });

  test("coerces end an hour after start when the picked end time is not after start", async function (assert) {
    const event = eventWith({ ends_at: "2022-07-01T12:00:00Z" });
    await renderAdvanced(event);

    await fillIn(".to .time-input", "10:00");

    assert.strictEqual(
      moment(event.endsAt).toISOString(),
      "2022-07-01T11:00:00.000Z",
      "an end time at or before start is pushed an hour past start"
    );
  });

  test("with the new select controls, picked hosts become the event's hosts", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    pretender.get("/u/search/users", () =>
      response({
        users: [{ username: "bob", name: "Bob", avatar_template: "/a/{size}" }],
      })
    );
    const event = eventWith();

    await renderAdvanced(event);
    const hosts = dSelect("[data-name='hosts'] .d-select");
    await hosts.search("bo");
    await hosts.selectByName("bob");

    assert.deepEqual(
      event.hosts.map((host) => host.username),
      ["bob"]
    );
  });
});
