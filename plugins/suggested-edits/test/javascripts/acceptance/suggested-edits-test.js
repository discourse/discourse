import {
  click,
  fillIn,
  find,
  settled,
  triggerKeyEvent,
  visit,
} from "@ember/test-helpers";
import { test } from "qunit";
import { cloneJSON } from "discourse/lib/object";
import topicFixtures from "discourse/tests/fixtures/topic";
import {
  acceptance,
  publishToMessageBus,
} from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const TOPIC_URL = "/t/internationalization-localization/280";
const CHANNEL = "/suggested-edits/topic/280";
const ORIGINAL = "Original post content";
const SUGGEST_EDIT = "#post_1 .post-action-menu__suggest-edit";
const EDITOR = "#reply-control .d-editor-input";
const SUBMIT = "#reply-control .save-or-cancel .create";

acceptance("Suggested Edits", function (needs) {
  let created;
  let draftSaves;
  let finishCreating;
  let createResponse;
  let suggestionStatus;

  needs.user();
  needs.settings({ suggested_edits_enabled: true });
  needs.hooks.beforeEach(() => {
    created = [];
    draftSaves = 0;
    finishCreating = Promise.resolve();
    createResponse = [201, { suggested_edit: { id: 7 } }];
    suggestionStatus = "pending";
  });

  needs.pretender((server, helper) => {
    server.get("/t/280.json", () => {
      const topic = cloneJSON(topicFixtures["/t/280/1.json"]);
      topic.post_stream.posts[0].can_suggest_edit = true;
      topic.own_pending_suggested_edit_id = null;
      topic.pending_suggested_edit_count = 0;
      return helper.response(topic);
    });
    server.get("/posts/:id.json", () => helper.response({ raw: ORIGINAL }));
    server.get("/drafts/topic_280.json", () =>
      helper.response({ draft: null, draft_sequence: 0 })
    );
    server.post("/drafts.json", () => {
      draftSaves++;
      return helper.response({ draft_sequence: 0 });
    });
    server.post("/suggested-edits/suggestions", async (request) => {
      created.push(helper.parsePostData(request.requestBody));
      await finishCreating;
      return helper.response(...createResponse);
    });
    server.get("/suggested-edits/suggestions/:id", () =>
      helper.response({
        suggested_edit: {
          id: 7,
          status: suggestionStatus,
          raw_suggestion: "My earlier suggestion",
          reason: "Clearer",
        },
      })
    );
  });

  test("keeps a refused suggestion, submits it once with its reason and never saves a draft", async function (assert) {
    await visit(TOPIC_URL);
    await click(SUGGEST_EDIT);
    assert.dom(EDITOR).hasValue(ORIGINAL, "starts from the current post");

    await fillIn(EDITOR, "Improved post content");
    await click(".suggested-edit-reason__link");
    assert.dom(".suggested-edit-reason__input").isFocused();
    await fillIn(".suggested-edit-reason__input", "Typo");

    createResponse = [409, { errors: ["This post was edited meanwhile."] }];
    await click(SUBMIT);
    assert.dom(".dialog-body").includesText("This post was edited meanwhile.");
    await click(".dialog-footer .btn-primary");
    assert
      .dom(EDITOR)
      .hasValue("Improved post content", "a refusal keeps the text");

    created = [];
    createResponse = [201, { suggested_edit: { id: 7 } }];
    const { promise, resolve } = Promise.withResolvers();
    finishCreating = promise;
    find(SUBMIT).click();
    find(SUBMIT).click();
    resolve();
    await settled();

    assert.deepEqual(
      created.map(({ raw, original_text, reason }) => ({
        raw,
        original_text,
        reason,
      })),
      [
        {
          raw: "Improved post content",
          original_text: ORIGINAL,
          reason: "Typo",
        },
      ],
      "a double submit sends one request"
    );
    assert.strictEqual(draftSaves, 0, "no draft was saved");
    assert.dom(EDITOR).doesNotExist("the composer closes");
    assert.dom(".suggested-edits-banner.--own").exists();
  });

  test("collapsing the reason keeps the text and returns focus without closing the composer", async function (assert) {
    await visit(TOPIC_URL);
    await click(SUGGEST_EDIT);
    await click(".suggested-edit-reason__link");
    await fillIn(".suggested-edit-reason__input", "Typo");
    await click(".suggested-edit-reason__close");
    assert
      .dom(".suggested-edit-reason__link")
      .isFocused("focus returns to the reason button")
      .hasText(
        i18n("suggested_edits.composer.edit_reason"),
        "the reason can be edited"
      );

    await click(".suggested-edit-reason__link");
    assert
      .dom(".suggested-edit-reason__input")
      .hasValue("Typo", "the reason is preserved");
    await fillIn(".suggested-edit-reason__input", "");
    await triggerKeyEvent(".suggested-edit-reason__input", "keydown", "Escape");
    assert
      .dom(".suggested-edit-reason__link")
      .isFocused("Escape only closes the reason field")
      .hasText(
        i18n("suggested_edits.composer.add_reason"),
        "the reason was cleared"
      );
  });

  test("asks before discarding a changed suggestion", async function (assert) {
    await visit(TOPIC_URL);
    await click(SUGGEST_EDIT);
    await click(".suggested-edit-reason__link");
    await fillIn(".suggested-edit-reason__input", "Typo");
    await click(".toggle-save-and-close");
    assert.dom(".discard-draft-modal").exists("a changed reason counts too");
    await click(".discard-draft-modal__cancel-btn");

    await fillIn(".suggested-edit-reason__input", "");
    await fillIn(EDITOR, "Improved post content");
    await click("#topic-footer-buttons .create");
    await click(".discard-draft-modal__cancel-btn");
    assert.dom(EDITOR).hasValue("Improved post content", "it can be kept");

    await click("#topic-footer-buttons .create");
    await click(".discard-draft-modal__discard-btn");
    assert.dom(EDITOR).hasValue("", "the reply opens once it is discarded");
  });

  test("replies can be opened over a suggestion, save drafts again and are not replaced", async function (assert) {
    await visit(TOPIC_URL);
    await click(SUGGEST_EDIT);
    await click("#topic-footer-buttons .create");

    assert.dom(EDITOR).hasValue("", "the reply starts empty");

    await fillIn(EDITOR, "A reply that is worth keeping");
    assert.true(draftSaves > 0, "the reply is saved as a draft");

    await click(SUGGEST_EDIT);
    assert.dom(".discard-draft-modal").exists();
    assert
      .dom(EDITOR)
      .hasValue("A reply that is worth keeping", "the reply isn't replaced");
  });

  test("updates the banners live and continues only a pending suggestion", async function (assert) {
    await visit(TOPIC_URL);
    const topic = this.owner.lookup("controller:topic").model;
    assert.dom(".suggested-edits-banner").doesNotExist();

    await publishToMessageBus(CHANNEL, {
      type: "suggested_edits_changed",
      pending_count: 2,
    });
    assert
      .dom(".suggested-edits-banner.--review .suggested-edits-banner__text")
      .hasText("2 suggested edits");

    topic.set("own_pending_suggested_edit_id", 7);
    await settled();
    assert.dom(".suggested-edits-banner.--own").exists();

    await publishToMessageBus(CHANNEL, {
      type: "suggested_edit_resolved",
      suggestion_id: 6,
    });
    assert
      .dom(".suggested-edits-banner.--own")
      .exists("an earlier suggestion being resolved changes nothing");

    await publishToMessageBus(CHANNEL, {
      type: "suggested_edit_resolved",
      suggestion_id: 7,
    });
    assert.dom(".suggested-edits-banner.--own").doesNotExist();

    topic.set("own_pending_suggested_edit_id", 7);
    await click(SUGGEST_EDIT);
    assert.dom(EDITOR).hasValue("My earlier suggestion");
    assert.dom(".suggested-edit-reason__input").hasValue("Clearer");

    suggestionStatus = "applied";
    await click(SUGGEST_EDIT);
    assert.dom(EDITOR).hasValue(ORIGINAL, "a new suggestion is started");
    assert.dom(".suggested-edits-banner.--own").doesNotExist();
  });
});
