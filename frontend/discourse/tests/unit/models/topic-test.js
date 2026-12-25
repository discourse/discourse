import { getOwner } from "@ember/owner";
import { setupTest } from "ember-qunit";
import { IMAGE_VERSION as v } from "pretty-text/emoji/version";
import { module, test } from "qunit";
import sinon from "sinon";
import { withPluginApi } from "discourse/lib/plugin-api";
import DiscourseURL from "discourse/lib/url";
import Bookmark from "discourse/models/bookmark";
import Category from "discourse/models/category";
import Topic from "discourse/models/topic";
import TopicDetails from "discourse/models/topic-details";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Unit | Model | topic", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.store = getOwner(this).lookup("service:store");
  });

  test("defaults", function (assert) {
    const topic = this.store.createRecord("topic", { id: 1234 });

    assert.blank(topic.deleted_at, "deleted_at defaults to blank");
    assert.blank(topic.deleted_by, "deleted_by defaults to blank");
  });

  test("visited", function (assert) {
    const topic = this.store.createRecord("topic", {
      highest_post_number: 2,
      last_read_post_number: 1,
    });

    assert.false(topic.visited, "not visited unless we've read all the posts");

    topic.set("last_read_post_number", 2);
    assert.true(topic.visited, "is visited once we've read all the posts");

    topic.set("last_read_post_number", 3);
    assert.true(
      topic.visited,
      "is visited if we've read all the posts and some are deleted at the end"
    );
  });

  test("lastUnreadUrl when user read the whole topic", function (assert) {
    const topic = this.store.createRecord("topic", {
      id: 101,
      highest_post_number: 10,
      last_read_post_number: 10,
      slug: "hello",
    });

    assert.strictEqual(topic.lastUnreadUrl, "/t/hello/101/10");
  });

  test("lastUnreadUrl when there are unread posts", function (assert) {
    const topic = this.store.createRecord("topic", {
      id: 101,
      highest_post_number: 10,
      last_read_post_number: 5,
      slug: "hello",
    });

    assert.strictEqual(topic.lastUnreadUrl, "/t/hello/101/6");
  });

  test("lastUnreadUrl when last_read_post_number is incorrect", function (assert) {
    const topic = this.store.createRecord("topic", {
      id: 101,
      highest_post_number: 10,
      last_read_post_number: 15,
      slug: "hello",
    });

    assert.strictEqual(topic.lastUnreadUrl, "/t/hello/101/10");
  });

  test("lastUnreadUrl with navigate_to_first_post_after_read setting", function (assert) {
    const category = this.store.createRecord("category", {
      id: 22,
      navigate_to_first_post_after_read: true,
    });

    const topic = this.store.createRecord("topic", {
      id: 101,
      highest_post_number: 10,
      last_read_post_number: 10,
      slug: "hello",
      category_id: category.id,
    });

    assert.strictEqual(topic.lastUnreadUrl, "/t/hello/101/1");
  });

  test("lastUnreadUrl with navigate_to_first_post_after_read setting and unread posts", function (assert) {
    const category = this.store.createRecord("category", {
      id: 22,
      navigate_to_first_post_after_read: true,
    });

    const topic = this.store.createRecord("topic", {
      id: 101,
      highest_post_number: 10,
      last_read_post_number: 5,
      slug: "hello",
      category_id: category.id,
    });

    assert.strictEqual(topic.lastUnreadUrl, "/t/hello/101/6");
  });

  test("nested view URLs omit post number", function (assert) {
    const topic = this.store.createRecord("topic", {
      id: 101,
      highest_post_number: 10,
      last_read_post_number: 5,
      slug: "hello",
      is_nested_view: true,
    });

    assert.strictEqual(topic.lastUnreadUrl, "/t/hello/101");
    assert.strictEqual(topic.lastReadUrl, "/t/hello/101");
    assert.strictEqual(topic.lastPostUrl, "/t/hello/101");
  });

  test("has details", function (assert) {
    const topic = this.store.createRecord("topic", { id: 1234 });
    const topicDetails = topic.details;

    assert.true(
      topicDetails instanceof TopicDetails,
      "topicDetails is an instance of TopicDetails"
    );
    assert.present(topicDetails, "a topic has topicDetails after we create it");
    assert.strictEqual(
      topicDetails.topic,
      topic,
      "the topicDetails has a reference back to the topic"
    );
  });

  test("has a postStream", function (assert) {
    const topic = this.store.createRecord("topic", { id: 1234 });
    const postStream = topic.postStream;

    assert.present(postStream, "a topic has a postStream after we create it");
    assert.strictEqual(
      postStream.topic,
      topic,
      "the postStream has a reference back to the topic"
    );
  });

  test("has suggestedTopics", function (assert) {
    const topic = this.store.createRecord("topic", {
      suggested_topics: [{ id: 1 }, { id: 2 }],
    });
    const suggestedTopics = topic.suggestedTopics;

    assert.strictEqual(
      suggestedTopics.length,
      2,
      "it loaded the suggested_topics"
    );
    assert.containsInstance(suggestedTopics, Topic);
  });

  test("category relationship", function (assert) {
    // It finds the category by id
    const category = Category.list()[0];
    const topic = this.store.createRecord("topic", {
      id: 1111,
      category_id: category.id,
    });

    assert.strictEqual(topic.category, category);
  });

  test("updateFromJson", function (assert) {
    const topic = this.store.createRecord("topic", { id: 1234 });
    const category = Category.list()[0];

    topic.updateFromJson({
      post_stream: [1, 2, 3],
      details: { hello: "world" },
      cool: "property",
      category_id: category.id,
    });

    assert.blank(topic.post_stream, "it does not update post_stream");
    assert.true(
      topic.details instanceof TopicDetails,
      "topicDetails is an instance of TopicDetails"
    );
    assert.strictEqual(topic.details.hello, "world", "it updates the details");
    assert.strictEqual(topic.cool, "property", "it updates other properties");
    assert.strictEqual(topic.category, category);
  });

  test("recover", async function (assert) {
    const user = this.store.createRecord("user", { username: "eviltrout" });
    const topic = this.store.createRecord("topic", {
      id: 1234,
      deleted_at: new Date(),
      deleted_by: user,
    });

    await topic.recover();

    assert.blank(topic.deleted_at, "it clears deleted_at");
    assert.blank(topic.deleted_by, "it clears deleted_by");
  });

  test("fancyTitle", function (assert) {
    const topic = this.store.createRecord("topic", {
      fancy_title: ":smile: with all :) the emojis :pear::peach:",
    });

    assert.strictEqual(
      topic.fancyTitle,
      `<img width=\"20\" height=\"20\" src='/images/emoji/twitter/smile.png?v=${v}' title='smile' alt='smile' class='emoji'> with all <img width=\"20\" height=\"20\" src='/images/emoji/twitter/slight_smile.png?v=${v}' title='slight_smile' alt='slight_smile' class='emoji'> the emojis <img width=\"20\" height=\"20\" src='/images/emoji/twitter/pear.png?v=${v}' title='pear' alt='pear' class='emoji'><img width=\"20\" height=\"20\" src='/images/emoji/twitter/peach.png?v=${v}' title='peach' alt='peach' class='emoji'>`,
      "supports emojis"
    );
  });

  test("fancyTitle direction", function (assert) {
    const rtlTopic = this.store.createRecord("topic", {
      fancy_title: "هذا اختبار",
    });
    const ltrTopic = this.store.createRecord("topic", {
      fancy_title: "This is a test",
    });

    const siteSettings = getOwner(this).lookup("service:site-settings");
    siteSettings.support_mixed_text_direction = true;

    assert.strictEqual(
      rtlTopic.fancyTitle,
      `<span dir="auto">هذا اختبار</span>`,
      "sets the dir-span to auto"
    );
    assert.strictEqual(
      ltrTopic.fancyTitle,
      `<span dir="auto">This is a test</span>`,
      "sets the dir-span to auto"
    );
  });

  test("excerpt", function (assert) {
    const topic = this.store.createRecord("topic", {
      excerpt: "This is a test topic :smile:",
      pinned: true,
    });

    assert.strictEqual(
      topic.escapedExcerpt,
      `This is a test topic <img width=\"20\" height=\"20\" src='/images/emoji/twitter/smile.png?v=${v}' title='smile' alt='smile' class='emoji'>`,
      "supports emojis"
    );
  });

  test("visible & invisible", function (assert) {
    const topic = this.store.createRecord("topic");
    assert.strictEqual(topic.visible, undefined);
    assert.strictEqual(topic.invisible, undefined);

    const visibleTopic = this.store.createRecord("topic", { visible: true });
    assert.true(visibleTopic.visible);
    assert.false(visibleTopic.invisible);

    const invisibleTopic = this.store.createRecord("topic", { visible: false });
    assert.false(invisibleTopic.visible);
    assert.true(invisibleTopic.invisible);
  });

  test("addTrackedTopicProperties", function (assert) {
    withPluginApi((api) => {
      api.addTrackedTopicProperties("plugin_property", "other_plugin_property");
    });

    const topic = this.store.createRecord("topic", { id: 1234 });

    topic.plugin_property = "test value";
    topic.other_plugin_property = "other value";

    assert.strictEqual(
      topic.plugin_property,
      "test value",
      "plugin tracked property can be set and read via direct assignment"
    );
    assert.strictEqual(
      topic.other_plugin_property,
      "other value",
      "other plugin tracked property can be set and read via direct assignment"
    );

    topic.updateFromJson({
      details: {},
      plugin_property: "updated value",
      other_plugin_property: "other updated value",
    });

    assert.strictEqual(
      topic.plugin_property,
      "updated value",
      "plugin tracked property is updated via updateFromJson"
    );
    assert.strictEqual(
      topic.other_plugin_property,
      "other updated value",
      "other plugin tracked property is updated via updateFromJson"
    );
  });

  for (const { description, result, opts, redirects } of [
    {
      description: "eligible author",
      result: { can_recover_own_deleted_topic: true },
      opts: {},
      redirects: false,
    },
    {
      description: "ordinary author",
      result: {},
      opts: {},
      redirects: true,
    },
    {
      description: "forced deletion",
      result: { can_recover_own_deleted_topic: true },
      opts: { force_destroy: true },
      redirects: true,
    },
  ]) {
    test(`destroy redirects appropriately for ${description}`, async function (assert) {
      pretender.delete("/t/1234", () => response(200, result));

      const topic = this.store.createRecord("topic", { id: 1234 });
      const redirect = sinon.stub(DiscourseURL, "redirectTo");

      try {
        await topic.destroy(
          {
            admin: false,
            staff: false,
            visibleGroups: [],
            can_delete_all_posts_and_topics: false,
          },
          opts
        );

        assert.strictEqual(redirect.callCount, redirects ? 1 : 0);

        assert.strictEqual(redirect.calledWith("/"), redirects);
      } finally {
        redirect.restore();
      }
    });
  }

  test("destroy keeps the server's shape for deleted_at", async function (assert) {
    pretender.delete("/t/1234", () => response(200, {}));
    const topic = this.store.createRecord("topic", { id: 1234 });

    await topic.destroy({ admin: true, staff: true, visibleGroups: [] });

    assert.strictEqual(
      typeof topic.deleted_at,
      "string",
      "deleted_at is a string, like the server sends"
    );
    assert.strictEqual(
      new Date(topic.deleted_at).toISOString(),
      topic.deleted_at,
      "deleted_at is an ISO 8601 timestamp"
    );
    assert.true(topic.deleted);
  });

  test("removeBookmark keeps the server's shape for bookmarked", function (assert) {
    const topic = this.store.createRecord("topic", { id: 1234 });
    topic.set("bookmarks", [
      Bookmark.create({
        id: 1,
        bookmarkable_type: "Post",
        bookmarkable_id: 10,
      }),
      Bookmark.create({
        id: 2,
        bookmarkable_type: "Post",
        bookmarkable_id: 11,
      }),
    ]);

    topic.removeBookmark(1);
    assert.true(topic.bookmarked, "a bookmark remains");

    topic.removeBookmark(2);
    assert.false(topic.bookmarked, "no bookmarks remain");
  });
});

module("Unit | Model | topic | updateTags", function (hooks) {
  setupTest(hooks);

  test("updateTags serializes tags before sending them", async function (assert) {
    let body;
    pretender.put("/t/1/tags", (request) => {
      body = decodeURIComponent(request.requestBody);
      return response({ success: "OK", tags: [] });
    });
    const topic = getOwner(this)
      .lookup("service:store")
      .createRecord("topic", { id: 1 });

    await topic.updateTags([
      { id: "foo", name: "foo", isNew: true },
      { id: "5", name: "5", isNew: true },
      { id: 7, name: "seven" },
      "bar",
    ]);

    assert.true(body.includes("tags[0][name]=foo"), body);
    assert.false(body.includes("tags[0][id]"), "a new tag carries no id");
    assert.false(
      body.includes("tags[1][id]"),
      "a new tag named 5 is not tag id 5"
    );
    assert.true(body.includes("tags[2][id]=7"), "an existing tag keeps its id");
    assert.true(body.includes("tags[3][name]=bar"), "a name becomes {name}");
  });
});

module("Unit | Model | topic | findByIds", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.requests = [];
    this.hiddenIds = new Set();

    pretender.get("/topics/lookup.json", (request) => {
      const ids = []
        .concat(request.queryParams.topic_ids ?? [])
        .map((id) => parseInt(id, 10));
      this.requests.push(ids);

      return response({
        topics: ids
          .filter((id) => !this.hiddenIds.has(id))
          .map((id) => ({
            id,
            title: `Topic ${id}`,
            fancy_title: `Topic ${id}`,
          })),
      });
    });
  });

  test("looks up the topics in one request", async function (assert) {
    const topics = await Topic.findByIds([3, 1]);

    assert.deepEqual(this.requests, [[3, 1]]);
    assert.deepEqual(
      topics.map((topic) => topic.id),
      [3, 1]
    );
    assert.true(topics[0] instanceof Topic, "answers topic models");
    assert.strictEqual(topics[0].title, "Topic 3");
  });

  test("splits more ids than one request allows", async function (assert) {
    const ids = Array.from({ length: 120 }, (_, index) => index + 1);

    const topics = await Topic.findByIds(ids);

    assert.deepEqual(
      this.requests.map((request) => request.length),
      [50, 50, 20]
    );
    assert.deepEqual(
      topics.map((topic) => topic.id),
      ids
    );
  });

  test("leaves out the topics the server does not answer", async function (assert) {
    this.hiddenIds.add(2);

    const topics = await Topic.findByIds([1, 2, 3]);

    assert.deepEqual(
      topics.map((topic) => topic.id),
      [1, 3]
    );
  });

  test("asks nothing without ids", async function (assert) {
    const topics = await Topic.findByIds([]);

    assert.deepEqual(topics, []);
    assert.deepEqual(this.requests, []);
  });
});
