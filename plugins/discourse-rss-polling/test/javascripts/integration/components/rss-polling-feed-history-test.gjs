import { click, findAll, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { publishToMessageBus } from "discourse/tests/helpers/qunit-helpers";
import RssPollingFeedHistory from "discourse/plugins/discourse-rss-polling/discourse/components/rss-polling-feed-history";

function attempt(id, attrs = {}) {
  return {
    id,
    created_at: "2026-12-01T10:00:00Z",
    status: "success",
    imported_count: 0,
    updated_count: 0,
    skipped_count: 0,
    failed_count: 0,
    items: [],
    ...attrs,
  };
}

module("Integration | Component | RssPollingFeedHistory", function (hooks) {
  setupRenderingTest(hooks);

  // parity: plugin-rss-polling.feeds.history.details
  test("opens one poll at a time, with what happened to each item", async function (assert) {
    const model = {
      id: 1,
      poll_attempts: [
        attempt(2, {
          imported_count: 1,
          failed_count: 2,
          items: [
            {
              title: "New post",
              url: "https://example.com/1",
              status: "imported",
              topic_url: "/t/new-post/9",
            },
            {
              title: "Bad post",
              url: "ftp://example.com/2",
              status: "failed",
              reason: "Title is too short",
            },
          ],
        }),
        attempt(1, { status: "error", error: "not_found" }),
      ],
    };

    await render(
      <template><RssPollingFeedHistory @model={{model}} /></template>
    );
    const [latest, oldest] = findAll(".rss-polling-feed-history__summary");
    await click(latest);

    assert
      .dom(".rss-polling-feed-test__item:nth-child(1) a")
      .hasAttribute("href", "https://example.com/1");
    assert
      .dom(
        ".rss-polling-feed-test__item:nth-child(1) .rss-polling-feed-test__item-reason a"
      )
      .hasAttribute("href", "/t/new-post/9");
    assert
      .dom(".rss-polling-feed-test__item:nth-child(2)")
      .includesText("Title is too short");
    assert
      .dom(".rss-polling-feed-test__item:nth-child(2) a")
      .doesNotExist("only web addresses are links");
    assert.dom(".rss-polling-feed-test__more").includesText("2");

    await click(oldest);

    assert.dom(".rss-polling-feed-history__detail").exists({ count: 1 });
    assert.dom(".rss-polling-feed-history__detail .alert-error").exists();
    assert.dom(".rss-polling-feed-history__attempt.--danger").exists();

    await click(oldest);

    assert.dom(".rss-polling-feed-history__detail").doesNotExist();
  });

  // parity: plugin-rss-polling.feeds.history.show-older
  test("shows the last 10 polls, then the older ones", async function (assert) {
    const model = {
      id: 1,
      poll_attempts: Array.from({ length: 13 }, (_, i) => attempt(13 - i)),
    };

    await render(
      <template><RssPollingFeedHistory @model={{model}} /></template>
    );
    assert.dom(".rss-polling-feed-history__attempt").exists({ count: 10 });
    assert.dom(".rss-polling-feed-history__more").includesText("3");

    await click(".rss-polling-feed-history__more");

    assert.dom(".rss-polling-feed-history__attempt").exists({ count: 13 });
    assert.dom(".rss-polling-feed-history__more").doesNotExist();
  });

  // parity: plugin-rss-polling.feeds.history.live
  test("adds a new poll on top without reloading", async function (assert) {
    const model = { id: 1, poll_attempts: [], last_message_id: 0 };

    await render(
      <template><RssPollingFeedHistory @model={{model}} /></template>
    );
    assert.dom(".rss-polling-feed-history__attempt").doesNotExist();

    const poll = attempt(5, { imported_count: 4 });
    await publishToMessageBus("/rss-polling/feeds/1", poll);
    await publishToMessageBus("/rss-polling/feeds/1", poll);

    assert.dom(".rss-polling-feed-history__attempt").exists({ count: 1 });
    assert.dom(".rss-polling-feed-history__counts").includesText("4");
  });
});
