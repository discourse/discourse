import { find, render, settled, waitFor } from "@ember/test-helpers";
import { module, skip, test } from "qunit";
import { bbcodeAttributeDecode } from "discourse/lib/bbcode-attributes";
import { getAbsoluteURL } from "discourse/lib/get-url";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { fakeTime } from "discourse/tests/helpers/qunit-helpers";
import Dates from "discourse/plugins/discourse-events/discourse/components/discourse-post-event/dates";

module("Integration | Component | Dates", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    moment.tz.guess = () => "UTC";
    this.clock = fakeTime("2025-11-01T00:00:00Z", "UTC", true);
  });

  hooks.afterEach(function () {
    this.clock?.restore();
  });

  const starts = {
    id: 123,
    startsAt: "2025-10-06T00:00:00Z",
  };
  const events = {
    currentYear: {
      starts,
      today: {
        ...starts,
        startsAt: "2025-11-01T08:00:00Z",
        endsAt: "2025-11-01T09:00:00Z",
      },
      yesterdayTomorrow: {
        ...starts,
        startsAt: "2025-10-31T08:00:00Z",
        endsAt: "2025-11-02T08:00:00Z",
      },
      weekdays: {
        ...starts,
        startsAt: "2025-11-01T14:00:00Z",
        endsAt: "2025-11-02T14:00:00Z",
      },
      endsSameDay: {
        ...starts,
        endsAt: "2025-10-06T01:00:00Z",
      },
      endsSameWeek: {
        ...starts,
        endsAt: "2025-10-10T00:00:00Z",
      },
      endsSameMonth: {
        ...starts,
        endsAt: "2025-10-20T00:00:00Z",
      },
      endsDiffMonth: {
        ...starts,
        endsAt: "2025-11-06T00:00:00Z",
      },
    },
    endsDiffYear: {
      ...starts,
      endsAt: "2026-01-06T00:00:00Z",
    },
  };

  async function waitForDates() {
    await waitFor(".discourse-local-date");
    await settled();
  }

  test("embedded ICS includes the topic URL without a description", async function (assert) {
    const event = {
      ...events.currentYear.today,
      description: null,
      post: { url: "/t/workshop/123" },
    };

    await render(<template><Dates @event={{event}} /></template>);
    await waitForDates();

    const ics = bbcodeAttributeDecode(
      find(".discourse-local-date").dataset.ics
    ).replace(/\r\n[ \t]/g, "");
    const postUrl = getAbsoluteURL(event.post.url);
    assert.true(
      ics.includes(`DESCRIPTION:${postUrl}\r\n`),
      "the date popover's ICS links to the topic"
    );
  });

  test("embedded ICS includes the topic URL with a description", async function (assert) {
    const event = {
      ...events.currentYear.today,
      description: "Bring your laptop",
      post: { url: "/t/workshop/123" },
    };

    await render(<template><Dates @event={{event}} /></template>);
    await waitForDates();

    const ics = bbcodeAttributeDecode(
      find(".discourse-local-date").dataset.ics
    ).replace(/\r\n[ \t]/g, "");
    const postUrl = getAbsoluteURL(event.post.url);
    assert.true(
      ics.includes(`DESCRIPTION:Bring your laptop\\n${postUrl}\r\n`),
      "the date popover's ICS preserves the description and links to the topic"
    );
  });

  test("a selected occurrence shows its hours and zone, retaining the end date across midnight", async function (assert) {
    const event = { id: 123, timezone: "UTC", showLocalTime: true };
    const occurrence = {
      starts_at: "2025-11-01T23:00:00Z",
      ends_at: "2025-11-02T01:00:00Z",
    };
    await render(
      <template><Dates @event={{event}} @occurrence={{occurrence}} /></template>
    );
    assert.dom(".event-dates").hasText("11:00 PM → Nov 2, 2025 1:00 AM (UTC)");
  });

  test("labels a one-day all-day occurrence without repeating its date", async function (assert) {
    const event = { allDay: true, timezone: "UTC" };
    const occurrence = { starts_at: "2025-11-01T00:00:00Z", ends_at: null };
    await render(
      <template><Dates @event={{event}} @occurrence={{occurrence}} /></template>
    );
    assert.dom(".event-dates").hasText("All day");
  });

  module("dates without time", function () {
    test("formats weekdays within range 1 day before and 2 days after the specified day", async function (assert) {
      await render(
        <template>
          <div data-post-id="123">
            <Dates @event={{events.currentYear.weekdays}} />
          </div>
        </template>
      );
      await waitForDates();

      assert
        .dom(".event-dates")
        .hasText(
          "Sunday → Monday",
          "`startsAt` should show full weekday names"
        );
    });

    test("formats start date", async function (assert) {
      await render(
        <template><Dates @event={{events.currentYear.starts}} /></template>
      );
      await waitForDates();

      assert
        .dom(".event-dates")
        .hasText(
          "Mon, Oct 6",
          "`startsAt` should not show current year and time"
        );
    });

    test("formats same week range", async function (assert) {
      await render(
        <template>
          <Dates @event={{events.currentYear.endsSameWeek}} />
        </template>
      );
      await waitForDates();

      assert
        .dom(".event-dates")
        .hasText(
          "Mon, Oct 6 → Fri, Oct 10",
          "`endAt` should be formatted with weekday, month and date"
        );
    });

    test("formats same month range", async function (assert) {
      await render(
        <template>
          <Dates @event={{events.currentYear.endsSameMonth}} />
        </template>
      );
      await waitForDates();

      assert
        .dom(".event-dates")
        .hasText(
          "Mon, Oct 6 → Mon, Oct 20",
          "`endAt` should be formatted with weekday, month and date"
        );
    });

    test("formats different months range", async function (assert) {
      await render(
        <template>
          <Dates @event={{events.currentYear.endsDiffMonth}} />
        </template>
      );
      await waitForDates();

      assert
        .dom(".event-dates")
        .hasText(
          "Mon, Oct 6 → Thu, Nov 6",
          "`endAt` should be formatted with weekday, month and date"
        );
    });

    test("formats different years range", async function (assert) {
      await render(
        <template><Dates @event={{events.endsDiffYear}} /></template>
      );
      await waitForDates();

      assert
        .dom(".event-dates")
        .hasText(
          "Mon, Oct 6 → Tue, Jan 6, 2026",
          "`endAt` should be formatted with year"
        );
    });
  });

  module("dates and time", function () {
    test("formats yesterday/tomorrow", async function (assert) {
      await render(
        <template>
          <div data-post-id="123">
            <Dates @event={{events.currentYear.yesterdayTomorrow}} />
          </div>
        </template>
      );
      await waitForDates();

      assert
        .dom(".event-dates")
        .hasText(
          "Yesterday 6:00 PM → Tomorrow 6:00 PM",
          "`startsAt` should not show current year and time"
        );
    });

    test("formats today range", async function (assert) {
      await render(
        <template>
          <div data-post-id="123">
            <Dates @event={{events.currentYear.today}} />
          </div>
        </template>
      );
      await waitForDates();

      assert
        .dom(".event-dates")
        .hasText(
          "Today 6:00 PM → 7:00 PM (Brisbane)",
          "`endsAt` should show from today time to time only"
        );
    });

    // this test goes against the current implementation in local-dates
    skip("formats same day range", async function (assert) {
      await render(
        <template><Dates @event={{events.currentYear.endsSameDay}} /></template>
      );

      assert
        .dom(".event-dates")
        .hasText(
          "Mon, Oct 6 10:00 AM → 11:00 AM (Brisbane)",
          "`endsAt` should show time only"
        );
    });
  });
});
