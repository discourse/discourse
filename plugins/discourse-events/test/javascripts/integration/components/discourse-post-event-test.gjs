import { getOwner } from "@ember/owner";
import { click, find, render, rerender, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import DiscoursePostEvent from "discourse/plugins/discourse-events/discourse/components/discourse-post-event";
import DiscoursePostEventEvent from "discourse/plugins/discourse-events/discourse/models/discourse-post-event-event";

function buildEvent(overrides = {}) {
  return DiscoursePostEventEvent.create({
    id: 1,
    // 2026-06-04 is a Thursday
    starts_at: "2026-06-04T14:00:00Z",
    ends_at: "2026-06-04T15:00:00Z",
    timezone: "UTC",
    status: "public",
    name: "Product team office hours",
    post: { id: 1, url: "/t/foo/1", topic: { id: 1 } },
    creator: { username: "bob", id: 5 },
    should_display_invitees: false,
    sample_invitees: [],
    ...overrides,
  });
}

module("Integration | Component | DiscoursePostEvent", function (hooks) {
  setupRenderingTest(hooks);

  function stubApi(event, methods = {}) {
    getOwner(this).unregister("service:discourse-post-event-api");
    getOwner(this).register(
      "service:discourse-post-event-api",
      {
        async occurrences() {
          return [];
        },
        ...methods,
        async event() {
          return event;
        },
      },
      { instantiate: false }
    );
  }

  test("large events show exact availability across dates with a single accessible status", async function (assert) {
    const event = buildEvent({
      recurrence: "every_week",
      max_attendees: 1000,
      timezone: "UTC",
      show_local_time: true,
    });
    const user = {
      id: 22,
      username: "lucas",
      avatar_template: "/letter_avatar_proxy/v4/letter/l/{size}.png",
    };
    const dates = [
      { starts_at: event.startsAt, going: 0, sample_users: [] },
      { starts_at: "2026-06-11T14:00:00Z", going: 995, sample_users: [user] },
      { starts_at: "2026-06-18T14:00:00Z", going: 1000, sample_users: [user] },
    ].map((date) => ({ ...date, interested: 2 }));
    stubApi.call(this, event, {
      async occurrences() {
        return dates;
      },
    });
    await render(<template><DiscoursePostEvent @event={{event}} /></template>);

    assert.dom(".event-seats__empty").doesNotExist();
    assert
      .dom(".event-seats__availability")
      .hasText("1,000 seats available out of 1,000");

    await click(".event-occurrences__date:nth-child(2)");
    assert.dom(".event-seats__places [data-user-card='lucas']").exists();
    assert.dom(".event-seats__additional").doesNotExist();
    assert.dom(".event-seats__empty").doesNotExist();
    assert
      .dom(".event-seats__availability")
      .hasText("5 seats available out of 1,000");
    assert
      .dom('.event-occurrences__attendance [role="status"]')
      .hasAttribute("aria-atomic", "true");
    assert
      .dom('.event-occurrences__attendance [role="status"]')
      .includesText("995 going · 2 interested");
    assert
      .dom(".event-occurrences__attendance button")
      .hasAttribute("aria-label", /View participants for June 11/);

    await click(".event-occurrences__date:nth-child(3)");
    assert
      .dom(".event-seats__availability")
      .hasText("No seats available (1,000 total)");
  });

  test("changing dates switches the displayed RSVP, attendance and capacity", async function (assert) {
    const dates = [
      {
        occurrence_key: "0:2026-06-04",
        starts_at: "2026-06-04T14:00:00Z",
        ends_at: "2026-06-04T15:00:00Z",
        status: "going",
        going: 2,
        interested: 0,
        current: true,
      },
      {
        occurrence_key: "0:2026-06-11",
        starts_at: "2026-06-11T14:00:00Z",
        ends_at: "2026-06-11T15:00:00Z",
        status: null,
        going: 4,
        interested: 2,
        at_capacity: true,
      },
    ];
    const event = buildEvent({
      recurrence: "every_week",
      show_local_time: true,
      timezone: "UTC",
      max_attendees: 4,
      image_upload: { url: "/uploads/event.png" },
      can_update_attendance: true,
    });
    stubApi.call(this, event, {
      async occurrences() {
        return dates;
      },
      async respondToOccurrence(_event, selected, status, windowStart) {
        assert.strictEqual(
          windowStart.occurrence_key,
          dates[0].occurrence_key,
          "saving retains the displayed date window"
        );
        assert.strictEqual(
          selected.occurrence_key,
          dates[1].occurrence_key,
          "the response is scoped to the selected date"
        );
        assert.strictEqual(
          status,
          "not_going",
          "the selected response is submitted"
        );
        return [dates[0], { ...dates[1], status }];
      },
    });
    this.siteSettings.event_participation_buttons =
      "going|interested|not going";
    await render(
      <template>
        <DiscoursePostEvent @event={{event}} @linkToPost={{true}} />
      </template>
    );
    assert
      .dom('.event-occurrences__date[aria-pressed="true"]')
      .includesText("Jun 4", "the current date is selected");
    assert
      .dom(".event-seats__empty")
      .exists({ count: 2 }, "two seats remain on the first date");
    assert
      .dom(".event-seats__availability")
      .hasText("2 seats available", "the available places are labelled");
    await click(".event-occurrences__date:nth-child(2)");
    const imageLink = find(".event-image a").href;
    assert.strictEqual(imageLink, find(".event-info .name a").href);
    assert.strictEqual(
      new URL(imageLink).searchParams.get("event_occurrence"),
      `${event.id}_0:2026-06-11`
    );
    assert
      .dom(".event-seats__empty")
      .doesNotExist("the full date has no open seats");
    assert
      .dom(".event-seats__availability")
      .hasText("No seats available", "the full state is labelled");
    assert
      .dom('.event-occurrences__date[aria-pressed="true"]')
      .includesText("Jun 11", "the newly selected date is marked");
    assert
      .dom(".event-occurrences__rsvp-label")
      .includesText("June 11", "the actions name their date");
    assert
      .dom(".going-button")
      .isDisabled("capacity applies to the selected date");
    assert
      .dom(".event-occurrences__attendance")
      .includesText("4 going", "the count follows the selection");
    const updates = [];
    this.owner
      .lookup("service:app-events")
      .on("calendar:update-invitee-status", (data) => updates.push(data));
    await click(".not-going-button");
    assert.deepEqual(
      updates,
      [],
      "a future RSVP does not change the topic's current attendance"
    );
    assert
      .dom(".not-going-button")
      .hasAttribute("aria-pressed", "true", "the response is reflected");
    await click(".event-occurrences__date");
    assert
      .dom(".going-button button")
      .hasAttribute(
        "aria-pressed",
        "true",
        "the first date kept its original response"
      );
  });

  test("restores the ordinary card when the organizer removes recurrence", async function (assert) {
    const event = buildEvent({ recurrence: "every_week" });
    stubApi.call(this, event, {
      async occurrences() {
        return [{ starts_at: event.startsAt }];
      },
    });
    await render(<template><DiscoursePostEvent @event={{event}} /></template>);
    assert
      .dom('.event-occurrences__date[aria-pressed="true"]')
      .exists("the series has a selected date");
    event.recurrence = null;
    await rerender();
    assert.dom(".event-date").exists("the ordinary date badge is restored");
    assert.dom(".event-dates").exists("the ordinary date details are restored");
    assert
      .dom(".event-occurrences__date")
      .doesNotExist("the removed series has no date selector");
  });

  test("a series member can leave when someone takes their seat on the current date", async function (assert) {
    const event = buildEvent({
      recurrence: "every_week",
      can_update_attendance: true,
      watching_invitee: { id: 1, recurring: true, status: "not_going" },
    });
    stubApi.call(this, event, {
      async occurrences() {
        return [
          {
            starts_at: event.startsAt,
            status: "not_going",
            current: true,
            at_capacity: true,
          },
        ];
      },
    });
    await render(<template><DiscoursePostEvent @event={{event}} /></template>);
    assert
      .dom(".going-button button[aria-pressed]")
      .isDisabled("a new seat cannot be reserved");
    await click(".discourse-post-event-going-menu-trigger");
    assert
      .dom(".going-once button")
      .isDisabled("the full date cannot be booked from the menu");
    assert
      .dom(".going-leave button")
      .isEnabled("the member can still leave the series");
  });

  test("clearing a current exception publishes the effective series response", async function (assert) {
    const event = buildEvent({
      recurrence: "every_week",
      can_update_attendance: true,
    });
    const date = {
      starts_at: event.startsAt,
      current: true,
      status: "not_going",
    };
    stubApi.call(this, event, {
      async occurrences() {
        return [date];
      },
      async respondToOccurrence(_event, _startsAt, status) {
        assert.strictEqual(status, null, "the date override is cleared");
        return [{ ...date, status: "going" }];
      },
    });
    const updates = [];
    this.owner
      .lookup("service:app-events")
      .on("calendar:update-invitee-status", (data) => updates.push(data));
    this.siteSettings.event_participation_buttons =
      "going|interested|not going";
    await render(<template><DiscoursePostEvent @event={{event}} /></template>);
    await click(".not-going-button");
    assert.deepEqual(
      updates,
      [{ postId: event.id, status: "going" }],
      "the topic receives the restored effective status"
    );
  });

  test("a missing calendar date offers the event link without RSVP controls", async function (assert) {
    const event = buildEvent({
      recurrence: "every_week",
      can_update_attendance: true,
    });
    stubApi.call(this, event, {
      async occurrences() {
        throw { jqXHR: { status: 404 } };
      },
    });
    const entry = { id: event.id, startsAt: "2026-06-11T14:00:00Z" };
    await render(<template><DiscoursePostEvent @event={{entry}} /></template>);
    assert.dom('[role="status"] a').hasAttribute("href", "/t/foo/1");
    assert.dom(".going-button").doesNotExist();
    assert.dom(".event-dates").doesNotExist();
  });

  test("the selected date shows its own start time across a daylight saving transition", async function (assert) {
    const event = buildEvent({
      recurrence: "every_week",
      timezone: "America/New_York",
      show_local_time: true,
    });
    const dates = ["2026-03-04", "2026-03-11"].map((date) => ({
      starts_at: date + "T19:00:00Z",
    }));
    stubApi.call(this, event, {
      async occurrences() {
        return dates;
      },
    });
    await render(<template><DiscoursePostEvent @event={{event}} /></template>);
    assert.dom(".event-occurrences__weekday").hasText("Wednesday");
    assert.dom(".event-dates").includesText("2:00 PM");
    await click(".event-occurrences__date:nth-child(2)");
    assert.dom(".event-dates").includesText("3:00 PM");
  });

  test("an all-day calendar entry opens on its civil date", async function (assert) {
    const dates = ["2026-06-04", "2026-06-11"].map((date) => ({
      starts_at: date + "T00:00:00Z",
    }));
    const event = buildEvent({
      recurrence: "every_week",
      all_day: true,
      starts_at: "2026-06-04",
      timezone: "America/Sao_Paulo",
    });
    stubApi.call(this, event, {
      async occurrences(_event, start) {
        assert.strictEqual(
          start,
          "2026-06-11T00:00:00.000Z",
          "the lookup uses the UTC civil date"
        );
        return dates;
      },
    });
    const calendarEntry = { id: event.id, startsAt: "2026-06-11" };
    await render(
      <template><DiscoursePostEvent @event={{calendarEntry}} /></template>
    );
    assert
      .dom('.event-occurrences__date[aria-pressed="true"]')
      .includesText("Jun 11", "the original calendar date is selected");
    assert.dom(".event-dates").hasText("All day");
  });

  test("read-only mode keeps the card but drops its controls", async function (assert) {
    const attrs = {
      can_update_attendance: true,
      stats: { going: 1, interested: 0, invited: 0, not_going: 0 },
      should_display_invitees: true,
    };

    const event = buildEvent(attrs);
    await render(<template><DiscoursePostEvent @event={{event}} /></template>);

    assert.dom(".going-button").exists("the interactive card offers an RSVP");
    assert.dom(".event-invitees").exists();
    assert
      .dom(
        '.event-header__controls [data-identifier="discourse-post-event-more-menu"]'
      )
      .exists();

    const readOnlyEvent = buildEvent(attrs);
    await render(
      <template>
        <DiscoursePostEvent @event={{readOnlyEvent}} @readOnly={{true}} />
      </template>
    );

    assert.dom(".event-date .day").exists("the date box is still shown");
    assert.dom(".event-dates").exists("the dates are still listed");
    assert.dom(".going-button").doesNotExist();
    assert.dom(".event-invitees").doesNotExist();
    assert
      .dom(
        '.event-header__controls [data-identifier="discourse-post-event-more-menu"]'
      )
      .doesNotExist();
  });

  test("read-only mode neither fetches details nor subscribes to updates", async function (assert) {
    let fetched = 0;
    getOwner(this).unregister("service:discourse-post-event-api");
    getOwner(this).register(
      "service:discourse-post-event-api",
      {
        async event() {
          fetched++;
          return buildEvent();
        },
      },
      { instantiate: false }
    );
    const messageBus = getOwner(this).lookup("service:message-bus");
    const subscribed = [];
    const originalSubscribe = messageBus.subscribe;
    messageBus.subscribe = (path) => subscribed.push(path);

    try {
      const event = buildEvent({ creator: null });
      await render(
        <template>
          <DiscoursePostEvent @event={{event}} @readOnly={{true}} />
        </template>
      );

      assert.dom(".event-date .day").exists("the card still renders");
      assert.strictEqual(fetched, 0, "a creator-less event is not refetched");
      assert.deepEqual(subscribed, [], "no message-bus subscription is made");
    } finally {
      messageBus.subscribe = originalSubscribe;
    }
  });

  test("interpolates the weekday into the recurrence label", async function (assert) {
    stubApi.call(this, buildEvent({ recurrence: "every_week" }));

    const event = { id: 1, startsAt: "2026-06-04T14:00:00Z" };
    await render(<template><DiscoursePostEvent @event={{event}} /></template>);
    await waitFor(".event-recurrence");

    assert
      .dom(".event-recurrence")
      .hasText(
        "Every Thursday",
        "renders the weekday instead of a missing placeholder"
      );
  });

  test("lists additional event hosts in a menu", async function (assert) {
    stubApi.call(
      this,
      buildEvent({
        hosts: [
          { id: 6, username: "alex" },
          { id: 7, username: "blake" },
          { id: 8, username: "casey" },
          { id: 9, username: "drew" },
        ],
      })
    );

    const event = { id: 1 };
    await render(<template><DiscoursePostEvent @event={{event}} /></template>);
    await waitFor(".event-hosts");

    assert
      .dom(".event-host")
      .exists({ count: 2 }, "shows the first two hosts initially");
    assert.dom(".event-hosts__toggle").hasText("and 2 others");

    await click(".event-hosts__toggle");

    assert
      .dom(".event-host")
      .exists({ count: 2 }, "keeps the row compact while the menu is open");
    assert.dom(".event-hosts-menu__title").hasText("4 hosts");
    assert
      .dom(".event-hosts-menu__host")
      .exists({ count: 4 }, "lists every host in the menu");
    assert
      .dom(".event-hosts-menu__host[data-user-card='drew']")
      .hasText("drew");
  });

  test("interpolates the ordinal and weekday into the monthly recurrence label", async function (assert) {
    stubApi.call(this, buildEvent({ recurrence: "every_month" }));

    const event = { id: 1, startsAt: "2026-06-04T14:00:00Z" };
    await render(<template><DiscoursePostEvent @event={{event}} /></template>);
    await waitFor(".event-recurrence");

    assert
      .dom(".event-recurrence")
      .hasText(
        "The first Thursday of every month",
        "renders both the ordinal and weekday placeholders"
      );
  });

  test("wires up the event image lightbox inside a topic", async function (assert) {
    stubApi.call(
      this,
      buildEvent({
        image_upload: { url: "/uploads/default/original/1X/event.png" },
      })
    );

    const event = { id: 1, startsAt: "2026-06-04T14:00:00Z" };
    await render(<template><DiscoursePostEvent @event={{event}} /></template>);
    await waitFor(".event-image a.lightbox");
    await click(".event-image a.lightbox");
    await waitFor(".pswp--open");

    assert.dom(".pswp--open").exists("opens the PhotoSwipe lightbox");

    await click(".pswp__button--close");
  });

  test("links the event image to the post when linkToPost is set", async function (assert) {
    stubApi.call(
      this,
      buildEvent({
        image_upload: { url: "/uploads/default/original/1X/event.png" },
      })
    );

    const event = { id: 1, startsAt: "2026-06-04T14:00:00Z" };
    await render(
      <template>
        <DiscoursePostEvent @event={{event}} @linkToPost={{true}} />
      </template>
    );
    await waitFor(".event-image");

    assert
      .dom(".event-image a.lightbox")
      .doesNotExist("does not wire up a lightbox in calendar contexts");
    assert
      .dom(".event-image a")
      .hasAttribute(
        "href",
        "/t/foo/1",
        "links the image to the event topic instead"
      );
  });

  test("derives the weekday from the date for all-day events, ignoring the timezone offset", async function (assert) {
    // Midnight UTC in a negative-offset timezone rolls back to the previous
    // day; an all-day event's weekday must come from the date, not the offset.
    stubApi.call(
      this,
      buildEvent({
        recurrence: "every_week",
        all_day: true,
        timezone: "America/New_York",
        starts_at: "2026-06-04T00:00:00Z",
      })
    );

    const event = { id: 1, startsAt: "2026-06-04T00:00:00Z" };
    await render(<template><DiscoursePostEvent @event={{event}} /></template>);
    await waitFor(".event-recurrence");

    assert
      .dom(".event-recurrence")
      .hasText("Every Thursday", "uses the date's weekday, not the prior day");
  });

  test("labels a fourth weekday as fourth even when the month has no fifth", async function (assert) {
    // 2026-02-26 is both the fourth and the final Thursday of February
    stubApi.call(
      this,
      buildEvent({
        recurrence: "every_month",
        starts_at: "2026-02-26T14:00:00Z",
        ends_at: "2026-02-26T15:00:00Z",
      })
    );

    const event = { id: 1, startsAt: "2026-02-26T14:00:00Z" };
    await render(<template><DiscoursePostEvent @event={{event}} /></template>);
    await waitFor(".event-recurrence");

    assert
      .dom(".event-recurrence")
      .hasText(
        "The fourth Thursday of every month",
        "matches the fourth-weekday rule the server generates"
      );
  });

  test("renders location and url side by side when they differ", async function (assert) {
    stubApi.call(
      this,
      buildEvent({
        location: "Discourse HQ, Denver",
        location_html: "Discourse HQ, Denver",
        url: "https://ti.to/discourse/meetup",
        url_restates_location: false,
      })
    );

    const event = { id: 1 };
    await render(<template><DiscoursePostEvent @event={{event}} /></template>);
    await waitFor(".event-location");

    assert.dom(".event-location").includesText("Discourse HQ, Denver");
    assert
      .dom(".event-url a")
      .hasAttribute(
        "href",
        "https://ti.to/discourse/meetup",
        "a venue plus a registration page is a legitimate pairing"
      );
  });

  test("shows a chat icon for events with a channel", async function (assert) {
    stubApi.call(
      this,
      buildEvent({
        channel: {
          id: 2,
          title: "Product team chat",
          slug: "product-team-chat",
          chatable_type: "Category",
          chatable: { color: "0088cc", read_restricted: false },
        },
      })
    );

    const event = { id: 1 };
    await render(<template><DiscoursePostEvent @event={{event}} /></template>);
    await waitFor(".event-chat-channel");

    assert
      .dom(".event-chat-channel > .d-icon-comment")
      .exists("shows the chat icon beside the channel link");
  });

  test("hides the url row when it carries the zoom livestream", async function (assert) {
    stubApi.call(
      this,
      buildEvent({
        url: "https://zoom.us/j/123",
        livestream: true,
        livestream_url: "https://zoom.us/j/123",
        is_zoom_livestream: true,
        url_restates_location: false,
      })
    );

    const event = { id: 1 };
    await render(<template><DiscoursePostEvent @event={{event}} /></template>);
    await waitFor(".event-header");

    assert
      .dom(".event-url")
      .doesNotExist(
        "the zoom join UI presents the link, like a location-carried livestream"
      );
  });

  test("renders the link once when url only restates location", async function (assert) {
    stubApi.call(
      this,
      buildEvent({
        location: "zoom.us/j/123",
        location_html:
          '<a href="http://zoom.us/j/123" rel="nofollow ugc">zoom.us/j/123</a>',
        url: "https://zoom.us/j/123/",
        url_restates_location: true,
      })
    );

    const event = { id: 1 };
    await render(<template><DiscoursePostEvent @event={{event}} /></template>);
    await waitFor(".event-location");

    assert
      .dom(".event-url")
      .doesNotExist("the same link is not worth two rows");
  });

  test("opens an external url in a new tab", async function (assert) {
    stubApi.call(this, buildEvent({ url: "https://ti.to/discourse/meetup" }));

    const event = { id: 1 };
    await render(<template><DiscoursePostEvent @event={{event}} /></template>);
    await waitFor(".event-url");

    assert.dom(".event-url a").hasAttribute("target", "_blank");
  });

  test("keeps a same-site url in the current tab", async function (assert) {
    stubApi.call(
      this,
      buildEvent({ url: `${window.location.origin}/live/r/kitchen` })
    );

    const event = { id: 1 };
    await render(<template><DiscoursePostEvent @event={{event}} /></template>);
    await waitFor(".event-url");

    assert
      .dom(".event-url a")
      .doesNotHaveAttribute(
        "target",
        "lets the app's click handling route the link in place"
      );
  });
});
