import { click, currentURL, settled, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Filter unified New", function (needs) {
  needs.user({ unified_new_enabled: true });
  needs.pretender((server, helper) => {
    server.get("/filter.json", () =>
      helper.response({
        topic_list: {
          can_create_topic: true,
          topics: [],
          filter_option_info: [],
          filter_new_topic_ids: [90001, 90002],
        },
      })
    );
  });

  test("navigates All, New and subsets while preserving the filter", async function (assert) {
    await visit("/filter?q=category%3Abug%20status%3Aopen");
    const tracking = this.container.lookup("service:topic-tracking-state");
    tracking.states.clear();
    tracking.loadStates([
      {
        topic_id: 90001,
        category_id: 1,
        highest_post_number: 1,
        last_read_post_number: null,
        created_in_new_period: true,
      },
      {
        topic_id: 90002,
        category_id: 1,
        last_read_post_number: 1,
        highest_post_number: 2,
        notification_level: 2,
      },
      {
        topic_id: 90003,
        category_id: 1,
        highest_post_number: 1,
        last_read_post_number: null,
        created_in_new_period: true,
      },
    ]);
    await settled();
    assert
      .dom('[data-filter-view="all"]')
      .hasClass("active", "All is initially active");
    assert
      .dom('[data-filter-view="new"]')
      .hasText(
        "New (2)",
        "counts matching states beyond the empty loaded page"
      );
    assert
      .dom(".topics-replies-toggle")
      .doesNotExist("subsets are hidden in All");

    await click('[data-filter-view="new"]');
    assert.strictEqual(
      new URL(currentURL(), "https://example.com").searchParams.get("subset"),
      "new",
      "New uses its own parameter"
    );
    assert.strictEqual(
      new URL(currentURL(), "https://example.com").searchParams.get("q"),
      "category:bug status:open",
      "New preserves the base query"
    );
    assert
      .dom(".topics-replies-toggle.--all")
      .hasAttribute("aria-pressed", "true", "New All is selected");
    assert
      .dom(".topics-replies-toggle.--topics")
      .hasText("Topics (1)", "shows scoped new count");
    assert
      .dom(".topics-replies-toggle.--replies")
      .hasText("Replies (1)", "shows scoped unread count");

    await click(".topics-replies-toggle.--replies");
    assert.strictEqual(
      new URL(currentURL(), "https://example.com").searchParams.get("subset"),
      "new-replies",
      "Replies updates the subset"
    );
    assert.strictEqual(
      new URL(currentURL(), "https://example.com").searchParams.get("q"),
      "category:bug status:open",
      "Replies preserves the query"
    );
    assert
      .dom(".topics-replies-toggle.--replies")
      .hasClass("active", "Replies is selected even for an empty list");
    await click('[data-filter-view="all"]');
    assert.false(
      new URL(currentURL(), "https://example.com").searchParams.has("subset"),
      "All removes the subset"
    );
    assert.strictEqual(
      new URL(currentURL(), "https://example.com").searchParams.get("q"),
      "category:bug status:open",
      "All preserves the query"
    );
  });

  test("treats manually entered New conditions as query text", async function (assert) {
    await visit("/filter?q=in%3Anew-replies");
    assert
      .dom('[data-filter-view="all"]')
      .hasClass("active", "query text does not select a tab");
    await click('[data-filter-view="new"]');
    assert.strictEqual(
      new URL(currentURL(), "https://example.com").searchParams.get("q"),
      "in:new-replies",
      "tabs preserve manually entered conditions"
    );
  });

  test("recognizes a direct subset URL", async function (assert) {
    await visit("/filter?q=status%3Aopen&subset=new-topics");
    assert.dom('[data-filter-view="new"]').hasClass("active", "New is active");
    assert
      .dom(".topics-replies-toggle.--topics")
      .hasClass("active", "Topics is active");
  });
});

acceptance("Filter unified New with personal messages", function (needs) {
  needs.user({ unified_new_enabled: true });
  needs.pretender((server, helper) => {
    server.get("/filter.json", () =>
      helper.response({
        topic_list: {
          can_create_topic: true,
          topics: [],
          filter_option_info: [],
          filter_new_topic_ids: [90001, 90002, 90004, 90005, 90006],
        },
      })
    );
  });

  test("does not register personal messages in regular topic tracking", async function (assert) {
    await visit("/filter?q=archetype%3Aregular%2Cprivate_message");

    const tracking = this.container.lookup("service:topic-tracking-state");
    tracking.states.clear();

    tracking.sync(
      {
        topics: [
          {
            id: 90001,
            archetype: "regular",
            isPrivateMessage: false,
            unseen: true,
            highest_post_number: 1,
            notification_level: 2,
            category: { id: 1 },
          },
          {
            id: 90004,
            archetype: "private_message",
            isPrivateMessage: true,
            unseen: true,
            highest_post_number: 1,
            notification_level: 2,
          },
          {
            id: 90006,
            archetype: "private_message",
            isPrivateMessage: true,
            unread_posts: 1,
            highest_post_number: 2,
            notification_level: 2,
          },
        ],
      },
      "filter",
      { q: "archetype:regular,private_message" }
    );

    await settled();

    assert.true(Boolean(tracking.findState(90001)), "regular topic is tracked");
    assert.false(
      Boolean(tracking.findState(90004)),
      "new PM is not tracked as regular"
    );
    assert.false(
      Boolean(tracking.findState(90006)),
      "unread PM is not tracked as regular"
    );
  });

  test("counts matching regular topics and personal messages", async function (assert) {
    await visit("/filter?q=archetype%3Aregular%2Cprivate_message");

    const tracking = this.container.lookup("service:topic-tracking-state");
    tracking.states.clear();
    tracking.loadStates([
      {
        topic_id: 90001,
        category_id: 1,
        highest_post_number: 1,
        last_read_post_number: null,
        created_in_new_period: true,
      },
      {
        topic_id: 90002,
        category_id: 1,
        last_read_post_number: 1,
        highest_post_number: 2,
        notification_level: 2,
      },
    ]);

    const pmTracking = this.container.lookup("service:pm-topic-tracking-state");
    pmTracking.states.clear();

    pmTracking.states.set(90004, {
      last_read_post_number: null,
      highest_post_number: 1,
      notification_level: 2,
      group_ids: [],
    });

    pmTracking.states.set(90005, {
      last_read_post_number: null,
      highest_post_number: 1,
      notification_level: 2,
      group_ids: [41, 42],
    });

    pmTracking.states.set(90006, {
      last_read_post_number: 1,
      highest_post_number: 2,
      notification_level: 2,
      group_ids: [41],
    });

    pmTracking.states.set(90007, {
      last_read_post_number: null,
      highest_post_number: 1,
      notification_level: 2,
      group_ids: [],
    });

    await settled();

    assert
      .dom('[data-filter-view="new"]')
      .hasText("New (5)", "counts matching topics across both trackers");

    await click('[data-filter-view="new"]');

    assert.dom(".topics-replies-toggle.--topics").hasText("Topics (3)");
    assert.dom(".topics-replies-toggle.--replies").hasText("Replies (2)");

    pmTracking.states.set(90004, {
      last_read_post_number: 1,
      highest_post_number: 1,
      notification_level: 2,
      group_ids: [],
    });

    await settled();

    assert.dom(".topics-replies-toggle.--topics").hasText("Topics (2)");
    assert.dom(".topics-replies-toggle.--replies").hasText("Replies (2)");
  });
});

acceptance("Filter unified New disabled", function (needs) {
  needs.user({ unified_new_enabled: false });
  needs.pretender((server, helper) => {
    server.get("/filter.json", () =>
      helper.response({ topic_list: { topics: [] } })
    );
  });

  test("keeps the existing filter UI", async function (assert) {
    await visit("/filter?q=in%3Anew");
    assert
      .dom(".filter-new-navigation")
      .doesNotExist("navigation is gated by the user flag");
  });
});
