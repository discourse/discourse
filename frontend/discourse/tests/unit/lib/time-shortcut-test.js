import { module, test } from "qunit";
import sinon from "sinon";
import {
  defaultTimeShortcuts,
  hideDynamicTimeShortcuts,
  timeShortcuts,
} from "discourse/lib/time-shortcut";
import { withFrozenTime } from "discourse/tests/helpers/qunit-helpers";

const timezone = moment.tz.guess();

function visibleShortcutIds(siteSettings = {}) {
  return hideDynamicTimeShortcuts(
    defaultTimeShortcuts(timezone),
    timezone,
    siteSettings
  ).map((item) => item.id);
}

module("Unit | Lib | time-shortcut | hideDynamicTimeShortcuts", function () {
  test("hides 'Later Today' at the end of the day", function (assert) {
    withFrozenTime("2100-04-19 08:00:00", timezone, () => {
      assert.true(
        visibleShortcutIds().includes("later_today"),
        "shows later_today in the morning"
      );
    });

    withFrozenTime("2100-04-19 18:00:00", timezone, () => {
      assert.false(
        visibleShortcutIds().includes("later_today"),
        "doesn't show later_today in the evening"
      );
    });
  });

  test("hides week-based shortcuts based on the weekend of the browser's region", function (assert) {
    let language;
    sinon.stub(window.navigator, "language").get(() => language);
    const siteSettings = { suggest_weekends_in_date_pickers: true };

    [
      ["en-US", "2100-04-21", true, true],
      ["en-US", "2100-04-22", false, true],
      ["en-US", "2100-04-23", false, false],
      ["en-US", "2100-04-24", false, false],
      ["en-US", "2100-04-25", false, false],
      ["he-IL", "2100-04-25", true, true],
      ["he-IL", "2100-04-21", false, true],
      ["he-IL", "2100-04-22", false, false],
    ].forEach(([lang, date, laterThisWeek, thisWeekend]) => {
      language = lang;

      withFrozenTime(`${date} 08:00:00`, timezone, () => {
        const ids = visibleShortcutIds(siteSettings);
        const day = `${moment(date).format("dddd")} in ${lang}`;

        assert.strictEqual(
          ids.includes("later_this_week"),
          laterThisWeek,
          `later_this_week on ${day}`
        );
        assert.strictEqual(
          ids.includes("this_weekend"),
          thisWeekend,
          `this_weekend on ${day}`
        );
      });
    });
  });

  test("hides 'This Weekend' when disabled in site settings", function (assert) {
    withFrozenTime("2100-04-19 08:00:00", timezone, () => {
      assert.false(
        visibleShortcutIds({
          suggest_weekends_in_date_pickers: false,
        }).includes("this_weekend"),
        "doesn't show this_weekend"
      );
    });
  });
});

module("Unit | Lib | time-shortcut | timeShortcuts", function () {
  test("names the first workday of the browser's region", function (assert) {
    let language;
    sinon.stub(window.navigator, "language").get(() => language);

    [
      ["en-US", "2100-04-21", "start_of_next_business_week"],
      ["en-US", "2100-04-25", "start_of_next_business_week_alt"],
      ["en-US", "2100-04-26", "start_of_next_business_week_alt"],
      ["he-IL", "2100-04-19", "start_of_next_business_week_sunday"],
      ["he-IL", "2100-04-25", "start_of_next_business_week_sunday_alt"],
      ["fa-IR", "2100-04-19", "start_of_next_business_week_saturday"],
    ].forEach(([lang, date, label]) => {
      language = lang;

      withFrozenTime(`${date} 08:00:00`, timezone, () => {
        assert.strictEqual(
          timeShortcuts(timezone).monday().label,
          `time_shortcut.${label}`,
          `on ${date} in ${lang}`
        );
      });
    });
  });

  test("falls back to 'Next week' for any other first workday", function (assert) {
    sinon
      .stub(Intl, "Locale")
      .returns({ getWeekInfo: () => ({ weekend: [1, 2] }) });

    assert.strictEqual(
      timeShortcuts(timezone).monday().label,
      "time_shortcut.next_week",
      "uses the generic label"
    );
  });
});
