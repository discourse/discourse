import {
  click,
  fillIn,
  findAll,
  triggerKeyEvent,
  visit,
} from "@ember/test-helpers";
import { test } from "qunit";
import dSelect from "discourse/tests/helpers/d-select-helper";
import {
  acceptance,
  fakeTime,
  loggedInUser,
} from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import { i18n } from "discourse-i18n";

acceptance("User notification schedule", function (needs) {
  needs.user();

  test("the schedule interface is hidden until enabled", async function (assert) {
    await visit("/u/eviltrout/preferences/notifications");

    assert
      .dom(".notification-schedule-table")
      .doesNotExist("notification schedule is hidden");
    await click(".control-group.notification-schedule input");
    assert
      .dom(".notification-schedule-table")
      .exists("notification schedule is visible");
  });

  test("By default every day is selected 8:00am - 5:00pm", async function (assert) {
    await visit("/u/eviltrout/preferences/notifications");
    await click(".control-group.notification-schedule input");

    [
      "Monday",
      "Tuesday",
      "Wednesday",
      "Thursday",
      "Friday",
      "Saturday",
      "Sunday",
    ].forEach((day) => {
      assert.strictEqual(
        selectKit(`.day.${day} .starts-at .combobox`).header().label(),
        "8:00 AM",
        "8am is selected"
      );
      assert.strictEqual(
        selectKit(`.day.${day} .starts-at .combobox`).header().value(),
        "480",
        "8am is 480"
      );
      assert.strictEqual(
        selectKit(`.day.${day} .ends-at .combobox`).header().label(),
        "5:00 PM",
        "5am is selected"
      );
      assert.strictEqual(
        selectKit(`.day.${day} .ends-at .combobox`).header().value(),
        "1020",
        "5pm is 1020"
      );
    });
  });

  test("If 'none' is selected for the start time, end time dropdown is removed", async function (assert) {
    await visit("/u/eviltrout/preferences/notifications");
    await click(".control-group.notification-schedule input");

    await selectKit(".day.Monday .combobox").expand();
    await selectKit(".day.Monday .combobox").selectRowByValue(-1);

    assert.strictEqual(
      selectKit(".day.Monday .starts-at .combobox").header().value(),
      "-1",
      "set monday input to none"
    );
    assert.strictEqual(
      selectKit(".day.Monday .starts-at .combobox").header().label(),
      "None",
      "set monday label to none"
    );
    assert
      .dom(".day.Monday .select-kit.single-select")
      .exists({ count: 1 }, "the end time input is hidden");
  });

  test("If start time is after end time, end time gets bumped 30 minutes past start time", async function (assert) {
    await visit("/u/eviltrout/preferences/notifications");
    await click(".control-group.notification-schedule input");

    await selectKit(".day.Tuesday .starts-at .combobox").expand();
    await selectKit(".day.Tuesday .starts-at .combobox").selectRowByValue(
      "1350"
    );

    assert.strictEqual(
      selectKit(".day.Tuesday .ends-at .combobox").header().value(),
      "1380",
      "End time is 30 past start time"
    );

    await selectKit(".day.Tuesday .ends-at .combobox").expand();
    assert.false(
      selectKit(".day.Tuesday .ends-at .combobox").rowByValue(1350).exists(),
      "End time options are limited to + 30 past start time"
    );
  });
});

acceptance(
  "User notification schedule with the new select controls",
  function (needs) {
    const MONDAY_START = ".day.Monday .starts-at .d-select";
    const MONDAY_END = ".day.Monday .ends-at .d-select";

    needs.user();
    needs.settings({ enable_new_select_controls: true });

    test("each time is named by its day and shows the held time", async function (assert) {
      await visit("/u/eviltrout/preferences/notifications");
      await click(".control-group.notification-schedule input");

      assert
        .dom(`${MONDAY_START} [role='combobox']`)
        .hasAria("label", "Monday start time");
      assert
        .dom(`${MONDAY_END} [role='combobox']`)
        .hasAria("label", "Monday end time");
      assert
        .dom(".day.Sunday .ends-at [role='combobox']")
        .hasAria("label", "Sunday end time");

      assert.dSelect(MONDAY_START).hasValue(480);
      assert.dSelect(MONDAY_START).hasLabel("8:00 AM");
      assert.dSelect(MONDAY_END).hasValue(1020);
      assert.dSelect(MONDAY_END).hasLabel("5:00 PM");
    });

    test("picking no start time removes the end time", async function (assert) {
      await visit("/u/eviltrout/preferences/notifications");
      await click(".control-group.notification-schedule input");

      await dSelect(MONDAY_START).select(-1);

      assert.dSelect(MONDAY_START).hasValue(-1);
      assert
        .dSelect(MONDAY_START)
        .hasLabel(i18n("user.notification_schedule.none"));
      assert.dom(MONDAY_END).doesNotExist();
    });

    test("a start time past the end time moves the end time after it", async function (assert) {
      await visit("/u/eviltrout/preferences/notifications");
      await click(".control-group.notification-schedule input");

      await dSelect(MONDAY_START).select(1350);
      assert.dSelect(MONDAY_END).hasValue(1380);

      await dSelect(MONDAY_END).open();
      assert.dSelect(MONDAY_END).hasOptions([1380, 1410, 1440]);

      await dSelect(MONDAY_END).select(1440);
      assert
        .dSelect(MONDAY_END)
        .hasLabel(i18n("user.notification_schedule.midnight"));
    });

    test("a time can't be emptied", async function (assert) {
      const input = `${MONDAY_START} .d-select__input`;

      await visit("/u/eviltrout/preferences/notifications");
      await click(".control-group.notification-schedule input");

      await dSelect(MONDAY_START).open();
      assert.dom("[role='option'].--none").doesNotExist();

      await fillIn(input, "");
      await triggerKeyEvent(input, "keydown", "Backspace");
      assert.dSelect(MONDAY_START).hasValue(480);
    });
  }
);

acceptance("User Notifications - Users - Ignore User", function (needs) {
  let clock = null;
  needs.user();

  needs.hooks.beforeEach(() => {
    const timezone = loggedInUser().user_option.timezone;
    clock = fakeTime("2100-05-03T08:00:00", timezone, true); // Monday morning
  });

  needs.hooks.afterEach(() => {
    clock.restore();
  });

  test("Shows correct timeframe options", async function (assert) {
    this.siteSettings.suggest_weekends_in_date_pickers = true;
    await visit("/u/eviltrout/preferences/users");

    await click("div.user-notifications div div button");
    await click(".future-date-input-selector-header");

    const options = findAll(`ul.select-kit-collection li span.name`).map((x) =>
      x.innerText.trim()
    );

    const expected = [
      i18n("time_shortcut.later_today"),
      i18n("time_shortcut.tomorrow"),
      i18n("time_shortcut.later_this_week"),
      i18n("time_shortcut.this_weekend"),
      i18n("time_shortcut.start_of_next_business_week_alt"),
      i18n("time_shortcut.two_weeks"),
      i18n("time_shortcut.next_month"),
      i18n("time_shortcut.two_months"),
      i18n("time_shortcut.three_months"),
      i18n("time_shortcut.four_months"),
      i18n("time_shortcut.six_months"),
      i18n("time_shortcut.one_year"),
      i18n("time_shortcut.forever"),
    ];

    assert.deepEqual(options, expected, "options are correct");
  });
});

acceptance("User Notifications - Upcoming Changes - Admin", function (needs) {
  needs.user({ admin: true });

  test("Shows the upcoming changes preference", async function (assert) {
    await visit("/u/eviltrout/preferences/notifications");

    assert.dom(".control-group.upcoming-changes").exists();
  });
});

acceptance(
  "User Notifications - Upcoming Changes - Regular User",
  function (needs) {
    needs.user();

    test("Does not show the upcoming changes preference", async function (assert) {
      await visit("/u/charlie/preferences/notifications");

      assert.dom(".control-group.upcoming-changes").doesNotExist();
    });
  }
);

acceptance(
  "User Preferences - Notifications | new select controls",
  function (needs) {
    needs.user();
    needs.settings({ enable_new_select_controls: true });

    let putRequestData;

    needs.pretender((server, helper) => {
      server.put("/u/eviltrout.json", (request) => {
        putRequestData = helper.parsePostData(request.requestBody);
        return helper.response({ user: {} });
      });
    });

    needs.hooks.afterEach(() => {
      putRequestData = null;
    });

    test("names the like frequency with its caption and saves the pick", async function (assert) {
      const select =
        "[data-setting-name='user-like-notification-frequency'] .d-select";
      const combobox =
        "[data-setting-name='user-like-notification-frequency'] [role='combobox']";

      await visit("/u/eviltrout/preferences/notifications");

      assert
        .dom(combobox)
        .hasAria("labelledby", "user-like-notification-frequency-label");
      assert
        .dom("#user-like-notification-frequency-label")
        .hasText(i18n("user.like_notification_frequency.title"));

      await dSelect(select).select(2);
      await click(".save-changes");

      assert
        .dom(combobox)
        .hasText(i18n("user.like_notification_frequency.first_time"));
      assert.strictEqual(putRequestData.like_notification_frequency, "2");
    });
  }
);
