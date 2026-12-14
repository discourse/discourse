import { getOwner } from "@ember/owner";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { USER_OPTION_COMPOSITION_MODES } from "discourse/lib/constants";
import Category from "discourse/models/category";
import {
  CREATE_TOPIC,
  EDIT,
  PRIVATE_MESSAGE,
  REPLY,
} from "discourse/models/composer";
import User from "discourse/models/user";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import { currentUser, logIn } from "discourse/tests/helpers/qunit-helpers";

function createComposer(opts = {}) {
  opts.user ??= currentUser();
  const store = getOwner(this).lookup("service:store");
  return store.createRecord("composer", opts);
}

function openComposer(opts) {
  const composer = createComposer.call(this, opts);
  composer.open(opts);
  return composer;
}

async function editTopicViaComposer(opts = {}) {
  const store = getOwner(this).lookup("service:store");
  const { topicProps = {}, ...composerProps } = opts;

  const composer = createComposer.call(this, {
    action: EDIT,
    post: store.createRecord("post", { id: 123, post_number: 1 }),
    topic: store.createRecord("topic", {
      id: 456,
      title: "a title",
      details: { can_edit: true },
      ...topicProps,
    }),
    title: "a title",
    reply: "the body",
    ...composerProps,
  });

  let payload;
  pretender.put("/t/topic/456", (request) => {
    payload = JSON.parse(request.requestBody);
    return response({ basic_topic: { title: composer.title } });
  });

  await composer.editPost({});
  return payload;
}

module("Unit | Model | composer", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    logIn();

    this.siteSettings = getOwner(this).lookup("service:site-settings");
    this.keyValueStore = getOwner(this).lookup("service:key-value-store");
  });

  test("replyLength", function (assert) {
    const replyLength = (val, expectedLength) => {
      const composer = createComposer.call(this, { reply: val });
      assert.strictEqual(composer.replyLength, expectedLength);
    };

    replyLength("basic reply", 11, "basic reply length");
    replyLength(" \nbasic reply\t", 11, "trims whitespaces");
    replyLength("ba sic\n\nreply", 12, "count only significant whitespaces");
    replyLength(
      "1[quote=]not counted[/quote]2[quote=]at all[/quote]3",
      3,
      "removes quotes"
    );
    replyLength(
      "1[quote=]not[quote=]counted[/quote]yay[/quote]2",
      2,
      "handles nested quotes correctly"
    );
    replyLength("<!-- a comment -->", 0, "remove comments");

    replyLength(
      "<!-- a comment -->\n more text \n<!-- a comment -->",
      9,
      "remove multiple comments"
    );

    replyLength(
      "<!-- <!-- a comment --> -->more text",
      12,
      "remove multiple comments"
    );
  });

  test("missingReplyCharacters", function (assert) {
    this.siteSettings.min_first_post_length = 40;

    const missingReplyCharacters = (
      val,
      isPM,
      isFirstPost,
      expected,
      message
    ) => {
      let action;

      if (isFirstPost) {
        action = CREATE_TOPIC;
      } else if (isPM) {
        action = PRIVATE_MESSAGE;
      } else {
        action = REPLY;
      }

      const composer = createComposer.call(this, { reply: val, action });
      assert.strictEqual(composer.missingReplyCharacters, expected, message);
    };

    missingReplyCharacters(
      "hi",
      false,
      false,
      this.siteSettings.min_post_length - 2,
      "too short public post"
    );
    missingReplyCharacters(
      "hi",
      false,
      true,
      this.siteSettings.min_first_post_length - 2,
      "too short first post"
    );
    missingReplyCharacters(
      "hi",
      true,
      false,
      this.siteSettings.min_personal_message_post_length - 2,
      "too short private message"
    );

    const link = "http://imgur.com/gallery/grxX8";
    this.siteSettings.topic_featured_link_enabled = true;
    this.siteSettings.topic_featured_link_allowed_category_ids = 12345;
    const composer = createComposer.call(this, {
      title: link,
      categoryId: 12345,
      featuredLink: link,
      action: CREATE_TOPIC,
      reply: link,
    });

    assert.strictEqual(
      composer.missingReplyCharacters,
      0,
      "don't require any post content"
    );
  });

  test("fires composer:category-changed when the category changes", function (assert) {
    const composer = createComposer.call(this, { action: CREATE_TOPIC });
    const appEvents = getOwner(this).lookup("service:app-events");

    let firedWith;
    appEvents.on("composer:category-changed", (model) => (firedWith = model));

    composer.set("categoryId", 12345);
    assert.strictEqual(firedWith, composer, "fires with the composer model");

    firedWith = undefined;
    composer.set("categoryId", 12345);
    assert.strictEqual(
      firedWith,
      undefined,
      "does not fire when the category is unchanged"
    );
  });

  test("missingTitleCharacters", function (assert) {
    const missingTitleCharacters = (val, isPM, expected, message) => {
      const composer = createComposer.call(this, {
        title: val,
        action: isPM ? PRIVATE_MESSAGE : REPLY,
      });
      assert.strictEqual(composer.missingTitleCharacters, expected, message);
    };

    missingTitleCharacters(
      "hi",
      false,
      this.siteSettings.min_topic_title_length - 2,
      "too short post title"
    );
    missingTitleCharacters(
      "z",
      true,
      this.siteSettings.min_personal_message_title_length - 1,
      "too short pm title"
    );
  });

  test("replyDirty", function (assert) {
    const composer = createComposer.call(this);
    assert.false(composer.replyDirty, "false by default");

    composer.setProperties({
      originalText: "hello",
      reply: "hello",
    });

    assert.false(
      composer.replyDirty,
      "false when the originalText is the same as the reply"
    );
    composer.set("reply", "hello world");
    assert.true(composer.replyDirty, "true when the reply changes");
  });

  test("appendText", function (assert) {
    const composer = createComposer.call(this);

    assert.blank(composer.reply, "the reply is blank by default");

    composer.appendText("hello");
    assert.strictEqual(composer.reply, "hello", "it appends text to nothing");
    composer.appendText(" world");
    assert.strictEqual(
      composer.reply,
      "hello world",
      "it appends text to existing text"
    );

    composer.clearState();
    composer.appendText("a\n\n\n\nb");
    composer.appendText("c", 3, { block: true });

    assert.strictEqual(composer.reply, "a\n\nc\n\nb");

    composer.clearState();
    composer.appendText("ab");
    composer.appendText("c", 1, { block: true });

    assert.strictEqual(composer.reply, "a\n\nc\n\nb");

    composer.clearState();
    composer.appendText("\nab");
    composer.appendText("c", 0, { block: true });

    assert.strictEqual(composer.reply, "c\n\nab");
  });

  test("prependText", function (assert) {
    const composer = createComposer.call(this);

    assert.blank(composer.reply, "the reply is blank by default");

    composer.prependText("hello");
    assert.strictEqual(composer.reply, "hello", "it prepends text to nothing");

    composer.prependText("world ");
    assert.strictEqual(
      composer.reply,
      "world hello",
      "it prepends text to existing text"
    );

    composer.prependText("before new line", { new_line: true });
    assert.strictEqual(
      composer.reply,
      "before new line\n\nworld hello",
      "it prepends text with new line to existing text"
    );
  });

  test("Title length for regular topics", function (assert) {
    this.siteSettings.min_topic_title_length = 5;
    this.siteSettings.max_topic_title_length = 10;
    const composer = createComposer.call(this);

    composer.set("title", "asdf");
    assert.false(composer.titleLengthValid, "short titles are not valid");

    composer.set("title", "this is a long title");
    assert.false(composer.titleLengthValid, "long titles are not valid");

    composer.set("title", "just right");
    assert.true(composer.titleLengthValid, "in the range is okay");
  });

  test("Title length for private messages", function (assert) {
    this.siteSettings.min_personal_message_title_length = 5;
    this.siteSettings.max_topic_title_length = 10;
    const composer = createComposer.call(this, { action: PRIVATE_MESSAGE });

    composer.set("title", "asdf");
    assert.false(composer.titleLengthValid, "short titles are not valid");

    composer.set("title", "this is a long title");
    assert.false(composer.titleLengthValid, "long titles are not valid");

    composer.set("title", "just right");
    assert.true(composer.titleLengthValid, "in the range is okay");
  });

  test("Post length for private messages with non human users", function (assert) {
    const store = getOwner(this).lookup("service:store");
    const topic = store.createRecord("topic", { pm_with_non_human_user: true });
    const composer = createComposer.call(this, {
      topic,
    });

    assert.strictEqual(composer.minimumPostLength, 1);
  });

  test("editingFirstPost", function (assert) {
    const composer = createComposer.call(this);
    assert.false(composer.editingFirstPost, "false by default");

    const store = getOwner(this).lookup("service:store");
    const post = store.createRecord("post", { id: 123, post_number: 2 });
    composer.setProperties({ post, action: EDIT });
    assert.false(
      composer.editingFirstPost,
      "false when not editing the first post"
    );

    post.set("post_number", 1);
    assert.true(composer.editingFirstPost, "true when editing the first post");
  });

  test("clearState", function (assert) {
    const store = getOwner(this).lookup("service:store");
    const composer = createComposer.call(this, {
      originalText: "asdf",
      reply: "asdf2",
      post: store.createRecord("post", { id: 1 }),
      title: "wat",
      reply_to_post_number: 3,
      reply_to_user: { username: "alice" },
    });

    composer.clearState();

    assert.blank(composer.originalText);
    assert.blank(composer.reply);
    assert.blank(composer.post);
    assert.blank(composer.title);
    assert.blank(composer.reply_to_post_number);
    assert.blank(composer.reply_to_user);
  });

  test("setReplyTo and replyOptions live updates in edit mode", function (assert) {
    const store = getOwner(this).lookup("service:store");
    const composer = createComposer.call(this, {
      action: EDIT,
      topic: store.createRecord("topic", { id: 1, title: "t" }),
      post: store.createRecord("post", {
        id: 1,
        post_number: 3,
        avatar_template: "/a.png",
        username: "bob",
        name: "Bob",
      }),
      reply_to_post_number: 2,
      reply_to_user: {
        username: "alice",
        avatar_template: "/alice.png",
      },
    });

    assert.strictEqual(
      composer.replyOptions.originalUser?.username,
      "alice",
      "originalUser reflects composer state on open"
    );

    composer.setReplyTo(null, null);
    assert.strictEqual(composer.reply_to_post_number, null);
    assert.strictEqual(composer.reply_to_user, null);
    assert.strictEqual(
      composer.replyOptions.originalUser,
      null,
      "originalUser clears after removing reply target"
    );

    composer.setReplyTo(1, {
      username: "carol",
      avatar_template: "/carol.png",
    });
    assert.strictEqual(composer.reply_to_post_number, 1);
    assert.strictEqual(
      composer.replyOptions.originalUser?.username,
      "carol",
      "originalUser reflects the newly chosen target"
    );
  });

  test("reply_to edits are serialized into drafts", function (assert) {
    const store = getOwner(this).lookup("service:store");
    const composer = createComposer.call(this, {
      action: EDIT,
      topic: store.createRecord("topic", { id: 1 }),
      post: store.createRecord("post", { id: 1, post_number: 3 }),
      reply_to_post_number: 2,
      reply_to_user: { username: "alice", avatar_template: "/alice.png" },
    });

    const draft = composer.serializeDraftData();

    assert.strictEqual(draft.reply_to_post_number, 2);
    assert.strictEqual(draft.reply_to_user.username, "alice");
  });

  test("original form answers are sent with form edits", function (assert) {
    const store = getOwner(this).lookup("service:store");
    const answers = { description: "A description.", confirmed: false };
    const composer = createComposer.call(this, {
      action: EDIT,
      topic: store.createRecord("topic", { id: 1 }),
      post: store.createRecord("post", { id: 1, post_number: 1 }),
      formSubmission: { template_id: 3, template: "", answers },
      originalFormTemplateDraft: { id: 3, answers },
    });

    assert.strictEqual(composer.originalFormAnswers, JSON.stringify(answers));
  });

  test("a form draft is ignored once the category no longer offers its form", function (assert) {
    const [formCategory, plainCategory] =
      getOwner(this).lookup("service:site").categories;
    const settings = getOwner(this).lookup("service:site-settings");
    settings.enable_form_templates = true;
    formCategory.set("form_template_ids", [3]);
    plainCategory.set("form_template_ids", []);
    const composer = createComposer.call(this, {
      action: CREATE_TOPIC,
      categoryId: formCategory.id,
      formTemplateDraft: { id: 3, answers: { description: "Typed." } },
      originalFormTemplateDraft: { id: 3, answers: {} },
    });

    assert.true(composer.replyDirty, "the form draft counts in its category");
    assert.true(composer.canSaveDraft, "the form draft can be saved");

    composer.set("categoryId", plainCategory.id);

    assert.false(composer.replyDirty, "the stale form draft is not a change");
    assert.false(composer.canSaveDraft, "an empty reply is not saved");

    settings.enable_form_templates = false;
    composer.setProperties({
      categoryId: formCategory.id,
      reply: "Markdown instead",
    });
    assert.strictEqual(composer.serializeDraftData().reply, "Markdown instead");
    formCategory.set("form_template_ids", undefined);
    plainCategory.set("form_template_ids", undefined);
  });

  test("saving only a title preserves the answers behind recovered Markdown", async function (assert) {
    this.siteSettings.enable_form_templates = false;
    const composer = createComposer.call(this);
    const formTemplateDraft = { id: 3, answers: { notes: "Omitted answer" } };
    await composer.open({
      action: CREATE_TOPIC,
      draftKey: "new_topic",
      draftSequence: 1,
      categoryId: getOwner(this).lookup("service:site").categories[0].id,
      formTemplateDraft,
      reply: "Rendered body",
    });
    composer.set("title", "An updated draft title");
    const saved = composer.serializeDraftData();
    assert.deepEqual(saved.formTemplateDraft, formTemplateDraft);
    assert.strictEqual(saved.markdownDraftCategoryId, undefined);
  });

  test("editing a post that left form mode opens the markdown editor", async function (assert) {
    const store = getOwner(this).lookup("service:store");
    const post = store.createRecord("post", {
      id: 123,
      post_number: 1,
      form_submission: { template_id: 3, template: "", answers: {} },
    });
    const topic = store.createRecord("topic", {
      id: 456,
      title: "a title",
      details: { can_edit: true },
    });
    pretender.get("/posts/123", () =>
      response({ id: 123, post_number: 1, raw: "Edited in markdown." })
    );

    const composer = createComposer.call(this, {});
    this.siteSettings.enable_form_templates = true;
    const [category] = getOwner(this).lookup("service:site").categories;
    category.set("form_template_ids", [3]);
    await composer.open({
      action: EDIT,
      post,
      topic,
      draftKey: "topic_456",
      originalFormDigest: "stale",
      formTemplateDraft: { id: 3, answers: { description: "Saved" } },
    });
    composer.set("categoryId", category.id);

    assert.strictEqual(composer.reply, "Edited in markdown.");
    assert.strictEqual(composer.formSubmission, null);
    assert.strictEqual(composer.originalFormDigest, null);
    composer.set("reply", "New Markdown");
    assert.strictEqual(composer.serializeDraftData().reply, "New Markdown");
    category.set("form_template_ids", undefined);
  });

  test("resuming an answer-only draft after a Markdown rewrite loads the current body", async function (assert) {
    const store = getOwner(this).lookup("service:store");
    store.createRecord("post", {
      id: 123,
      form_submission: { template_id: 3, template: "", answers: {} },
    });
    pretender.get("/posts/123", () =>
      response({ id: 123, post_number: 1, raw: "Current Markdown" })
    );
    const composer = createComposer.call(this, {});
    await composer.open({
      action: EDIT,
      postId: 123,
      draftKey: "topic_456",
      originalFormDigest: "stale",
      formTemplateDraft: { id: 3, answers: { description: "Saved" } },
    });
    assert.strictEqual(composer.formSubmission, null);
    assert.strictEqual(composer.reply, "Current Markdown");
    assert.strictEqual(composer.originalText, "Current Markdown");
  });

  test("initial category when uncategorized is allowed", function (assert) {
    this.siteSettings.allow_uncategorized_topics = true;
    const composer = openComposer.call(this, {
      action: CREATE_TOPIC,
      draftKey: "abcd",
      draftSequence: 1,
    });
    assert.strictEqual(composer.categoryId, null, "Uncategorized by default");
  });

  test("initial category when uncategorized is not allowed", function (assert) {
    this.siteSettings.allow_uncategorized_topics = false;
    const composer = openComposer.call(this, {
      action: CREATE_TOPIC,
      draftKey: "abcd",
      draftSequence: 1,
    });
    assert.strictEqual(
      composer.categoryId,
      null,
      "Uncategorized by default. Must choose a category."
    );
  });

  test("initial category when creating PM and there is a default composer category", function (assert) {
    this.siteSettings.default_composer_category = 2;
    const composer = openComposer.call(this, {
      action: PRIVATE_MESSAGE,
      draftKey: "abcd",
      draftSequence: 1,
    });
    assert.strictEqual(
      composer.categoryId,
      null,
      "it doesn't save the category"
    );
  });

  test("open with a quote", function (assert) {
    const quote =
      '[quote="neil, post:5, topic:413"]\nSimmer down you two.\n[/quote]';
    const newComposer = () => {
      return openComposer.call(this, {
        action: REPLY,
        draftKey: "abcd",
        draftSequence: 1,
        quote,
      });
    };

    assert.strictEqual(
      newComposer().originalText,
      quote,
      "originalText is the quote"
    );
    assert.false(
      newComposer().replyDirty,
      "replyDirty is initially false with a quote"
    );
  });

  test("Title length for static page topics as admin", function (assert) {
    this.siteSettings.min_topic_title_length = 5;
    this.siteSettings.max_topic_title_length = 10;
    const composer = createComposer.call(this);

    const store = getOwner(this).lookup("service:store");
    const post = store.createRecord("post", {
      id: 123,
      post_number: 2,
      static_doc: true,
    });
    composer.setProperties({ post, action: EDIT });

    composer.set("title", "asdf");
    assert.true(composer.titleLengthValid, "admins can use short titles");

    composer.set("title", "this is a long title");
    assert.true(composer.titleLengthValid, "admins can use long titles");

    composer.set("title", "just right");
    assert.true(composer.titleLengthValid, "in the range is okay");

    composer.set("title", "");
    assert.false(
      composer.titleLengthValid,
      "admins must set title to at least 1 character"
    );
  });

  test("title placeholder depends on what you're doing", function (assert) {
    this.siteSettings.topic_featured_link_enabled = false;
    let composer = createComposer.call(this, { action: CREATE_TOPIC });
    assert.strictEqual(
      composer.titlePlaceholder,
      "composer.title_placeholder",
      "placeholder for normal topic"
    );

    composer = createComposer.call(this, { action: PRIVATE_MESSAGE });
    assert.strictEqual(
      composer.titlePlaceholder,
      "composer.title_placeholder",
      "placeholder for private message"
    );

    this.siteSettings.topic_featured_link_enabled = true;

    composer = createComposer.call(this, { action: CREATE_TOPIC });
    assert.strictEqual(
      composer.titlePlaceholder,
      "composer.title_or_link_placeholder",
      "placeholder invites you to paste a link"
    );

    composer = createComposer.call(this, { action: PRIVATE_MESSAGE });
    assert.strictEqual(
      composer.titlePlaceholder,
      "composer.title_placeholder",
      "placeholder for private message with topic links enabled"
    );
  });

  test("allows featured link before choosing a category", function (assert) {
    this.siteSettings.topic_featured_link_enabled = true;
    this.siteSettings.allow_uncategorized_topics = false;
    const composer = createComposer.call(this, { action: CREATE_TOPIC });
    assert.strictEqual(
      composer.titlePlaceholder,
      "composer.title_or_link_placeholder",
      "placeholder invites you to paste a link"
    );
    assert.true(composer.canEditTopicFeaturedLink, "can paste link");
  });

  test("targetRecipientsArray contains types", function (assert) {
    const composer = createComposer.call(this, {
      targetRecipients: "test,codinghorror,staff,foo@bar.com",
    });
    assert.deepEqual(composer.targetRecipientsArray, [
      { name: "test", type: "user" },
      { name: "codinghorror", type: "user" },
      { name: "staff", type: "group" },
      { name: "foo@bar.com", type: "email" },
    ]);
  });

  test("can add meta_data", async function (assert) {
    let saved = false;
    pretender.post("/posts", function (request) {
      const data = parsePostData(request.requestBody);

      assert.strictEqual(data.meta_data.some_custom_field, "some_value");
      saved = true;

      return response(200, {
        success: true,
        action: "create_post",
        post: {
          id: 12345,
          topic_id: 280,
          topic_slug: "internationalization-localization",
        },
      });
    });
    const composer = createComposer.call(this, {});
    composer.currentUser = User.current();
    composer.currentUser.set("user_option.composition_mode", 0);

    await composer.open({
      action: CREATE_TOPIC,
      title: "some topic title here",
      categoryId: 1,
      reply: "some reply here some reply here some reply here",
      draftKey: "abcd",
      draftSequence: 1,
    });

    assert.false(composer.loading);

    composer.metaData = { some_custom_field: "some_value" };
    await composer.save({});

    assert.true(saved);
  });

  test("composerVersion is correct when using modern 'rich text' composer", async function (assert) {
    const composer = createComposer.call(this, {});
    composer.currentUser = User.current();
    composer.currentUser.set(
      "user_option.composition_mode",
      USER_OPTION_COMPOSITION_MODES.rich
    );
    assert.strictEqual(composer.composerVersion, 2);
  });

  test("composerVersion is correct when using 'classic' composer", async function (assert) {
    const composer = createComposer.call(this, {});
    composer.currentUser = User.current();
    composer.currentUser.set(
      "user_option.composition_mode",
      USER_OPTION_COMPOSITION_MODES.markdown
    );
    assert.strictEqual(composer.composerVersion, 1);
  });

  test("serialize normalizes tags to {id, name} objects", function (assert) {
    const composer = createComposer.call(this, {
      tags: [
        { id: 1, name: "bug", slug: "bug" },
        { id: 2, name: "feature", slug: "feature" },
      ],
      originalTags: [
        { id: 1, name: "bug", slug: "bug" },
        { id: 3, name: "support", slug: "support" },
      ],
    });

    const serialized = composer.serialize({
      tags: "tags",
      original_tags: "originalTags",
    });

    assert.deepEqual(
      serialized.tags,
      [
        { id: 1, name: "bug" },
        { id: 2, name: "feature" },
      ],
      "tags are sent as objects with IDs for backend to resolve original names"
    );
    assert.deepEqual(
      serialized.original_tags,
      [
        { id: 1, name: "bug", slug: "bug" },
        { id: 3, name: "support", slug: "support" },
      ],
      "original_tags are kept as objects for backend to extract IDs"
    );
  });

  test("showCategoryChooser with lazy loaded categories", function (assert) {
    const site = getOwner(this).lookup("service:site");
    site.set("lazy_load_categories", true);
    site.set("categories", []);

    const composer = createComposer.call(this, { action: CREATE_TOPIC });

    assert.true(
      composer.showCategoryChooser,
      "shows category chooser when lazy_load_categories is enabled even with no categories loaded"
    );
  });

  test("open loads the category when categories are lazy loaded", async function (assert) {
    getOwner(this).lookup("service:site").set("lazy_load_categories", true);
    const composer = createComposer.call(this);

    await composer.open({
      action: CREATE_TOPIC,
      categoryId: 12345,
      draftKey: "new_topic",
    });

    assert.true(Category.hasAsyncFoundAll([12345]));
  });

  test("open does not fail when the category cannot be loaded", async function (assert) {
    getOwner(this).lookup("service:site").set("lazy_load_categories", true);
    pretender.get("/categories/find", () => response(500, {}));
    const composer = createComposer.call(this);

    await composer.open({
      action: CREATE_TOPIC,
      categoryId: 12345,
      draftKey: "new_topic",
    });

    assert.false(composer.loading);
  });

  test("editPost rolls back state on save failure", async function (assert) {
    const store = getOwner(this).lookup("service:store");
    const post = store.createRecord("post", {
      id: 123,
      post_number: 2,
      cooked: "<p>original content</p>",
    });

    const composer = createComposer.call(this, {
      action: EDIT,
      post,
      reply: "this will 409",
      topic: store.createRecord("topic", { id: 456 }),
    });

    await assert.rejects(composer.editPost({}));

    assert.strictEqual(post.cooked, "<p>original content</p>");
    assert.false(post.staged);
    assert.strictEqual(composer.composeState, "open");
    assert.true(composer.editConflict);
  });

  test("editPost sends the topic edit-conflict fields", async function (assert) {
    const payload = await editTopicViaComposer.call(this, {
      topicProps: { title: "the original title" },
      title: "a brand new title",
      originalTitle: "the original title",
      originalTags: [{ id: 7, name: "bug" }],
    });

    assert.strictEqual(
      payload.original_title,
      "the original title",
      "sends original_title so the server can detect a conflict"
    );
    assert.deepEqual(
      payload.original_tags,
      [{ id: 7, name: "bug" }],
      "sends original_tags so the server can detect a conflict"
    );
  });

  test("editPost omits the edit-conflict fields when overwriting edits", async function (assert) {
    const payload = await editTopicViaComposer.call(this, {
      topicProps: { title: "the original title" },
      title: "a brand new title",
      originalTitle: "the original title",
      originalTags: [{ id: 7, name: "bug" }],
      editConflict: true,
    });

    assert.false(
      "original_title" in payload,
      "lets the overwrite go through instead of conflicting again"
    );
    assert.false("original_tags" in payload, "same for the tags");
  });

  test("editPost only sends featured_link when it changed", async function (assert) {
    const cleared = await editTopicViaComposer.call(this, {
      topicProps: { featured_link: "https://discourse.org" },
      featuredLink: null,
    });
    assert.strictEqual(
      cleared.featured_link,
      null,
      "sends an explicit null when the link was cleared"
    );
    assert.false(
      "featuredLink" in cleared,
      "never sends the camelCase key the server ignores"
    );

    const unchanged = await editTopicViaComposer.call(this, {
      topicProps: { featured_link: "https://discourse.org" },
      featuredLink: "https://discourse.org",
    });
    assert.false(
      "featured_link" in unchanged,
      "leaves the link alone when it didn't change"
    );
  });
});
