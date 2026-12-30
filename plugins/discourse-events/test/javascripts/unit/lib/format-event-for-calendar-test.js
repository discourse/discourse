import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import formatEventForCalendar from "discourse/plugins/discourse-events/discourse/lib/format-event-for-calendar";

module("Unit | Lib | format-event-for-calendar", function (hooks) {
  setupTest(hooks);

  test("judges all-day events in the display timezone", function (assert) {
    const format = (startsAt) =>
      formatEventForCalendar(
        { startsAt, post: { topic: { id: 1 }, post_number: 1 } },
        "[]",
        "Australia/Brisbane"
      );

    const midnight = format("2026-12-15T00:00:00+10:00");
    assert.true(midnight.allDay, "a start at midnight there is all-day");
    assert.strictEqual(midnight.end, "2026-12-16", "it ends after that day");
    assert.false(
      format("2026-12-15T18:00:00+10:00").allDay,
      "a timed start there is not"
    );
  });
});
