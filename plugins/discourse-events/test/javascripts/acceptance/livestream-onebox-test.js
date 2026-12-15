import { visit } from "@ember/test-helpers";
import { test } from "qunit";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import {
  acceptance,
  publishToMessageBus,
} from "discourse/tests/helpers/qunit-helpers";

acceptance("Events | Livestream onebox", function (needs) {
  needs.user();
  needs.settings({
    discourse_events_enabled: true,
    discourse_post_event_enabled: true,
  });

  test("renders a newly available livestream onebox after a post revision with unchanged cooked HTML", async function (assert) {
    const topicId = 280;
    const postId = 398;
    const topicUrl = `/t/livestream-event/${topicId}`;
    const initialTimestamp = "2026-12-01T12:00:00Z";
    const creator = {
      id: 42,
      username: "event_host",
      avatar_template: "/images/avatar.png",
    };
    const post = {
      id: postId,
      user_id: creator.id,
      username: creator.username,
      avatar_template: creator.avatar_template,
      post_number: 1,
      post_type: 1,
      topic_id: topicId,
      read: true,
      reply_count: 0,
      created_at: initialTimestamp,
      updated_at: initialTimestamp,
      cooked: '<div class="discourse-post-event"></div>',
      event: {
        id: postId,
        name: "Livestream event",
        starts_at: "2026-12-02T12:00:00Z",
        timezone: "UTC",
        status: "public",
        creator,
        post: { id: postId, url: topicUrl, topic: { id: topicId } },
        livestream: true,
        livestream_url: "/livestream",
      },
    };
    const topic = {
      id: topicId,
      slug: "livestream-event",
      title: "Livestream event",
      fancy_title: "Livestream event",
      archetype: "regular",
      category_id: 1,
      visible: true,
      created_at: initialTimestamp,
      last_posted_at: initialTimestamp,
      posts_count: 1,
      highest_post_number: 1,
      last_read_post_number: 1,
      timeline_lookup: [[1, 0]],
      chunk_size: 20,
      message_bus_last_id: 0,
      details: { created_by: creator, participants: [] },
      post_stream: { posts: [post], stream: [postId] },
    };
    pretender.get(`/t/${topicId}.json`, () => response(topic));
    pretender.get(`/t/${topicId}/:post_number.json`, () => response(topic));
    const updatedAt = "2026-12-01T12:00:01Z";
    pretender.get(`/posts/${postId}`, () =>
      response({
        ...post,
        updated_at: updatedAt,
        event: { ...post.event, livestream_onebox: "<p>Stream ready</p>" },
      })
    );

    await visit(topicUrl);

    const livestream = "#post_1 .event-livestream";
    assert.dom(livestream).exists("the livestream event renders initially");
    assert
      .dom(`${livestream} p`)
      .doesNotExist("the initial event payload has no onebox");

    await publishToMessageBus(`/topic/${topicId}`, {
      type: "revised",
      id: postId,
      updated_at: updatedAt,
    });

    assert
      .dom(`${livestream} p`)
      .hasText("Stream ready", "the open post renders the refreshed onebox");
  });
});
