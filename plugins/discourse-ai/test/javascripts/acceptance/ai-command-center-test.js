import { click, fillIn, triggerKeyEvent, visit } from "@ember/test-helpers";
import { test } from "qunit";
import {
  acceptance,
  metaModifier,
} from "discourse/tests/helpers/qunit-helpers";
import aiHelperPrompts from "../fixtures/ai-helper-prompts.js";

acceptance("Discourse AI - Command Center composer actions", function (needs) {
  needs.settings({
    enable_command_center: true,
    discourse_ai_enabled: true,
    ai_helper_enabled: true,
    ai_helper_enabled_features: "suggestions|context_menu",
    allow_uncategorized_topics: true,
  });

  needs.user({
    admin: true,
    can_use_assistant: true,
    ai_helper_prompts: aiHelperPrompts,
  });

  needs.pretender((server, helper) => {
    server.get("/u/search/users", () =>
      helper.response({ users: [], groups: [] })
    );
    server.get("/search/query", () =>
      helper.response({
        posts: [],
        topics: [],
        users: [],
        categories: [],
        tags: [],
      })
    );
    server.post("/discourse-ai/ai-helper/stream_suggestion", () =>
      helper.response({ progress_channel: "/some/progress/channel" })
    );
    server.get("/discourse-ai/ai-bot/conversations.json", () =>
      helper.response({})
    );
  });

  test("surfaces AI composer prompts on new topic and opens proofread diff modal", async function (assert) {
    await visit("/latest");
    await click("#create-topic");
    await fillIn(
      ".d-editor-input",
      "This is a draft topic with enough characters to trigger title suggestions and proofreading."
    );

    await triggerKeyEvent(".d-editor-input", "keydown", "K", {
      ...metaModifier,
      altKey: true,
    });

    await fillIn(".command-center__input", "suggest topic titles");
    assert
      .dom(
        '[data-group="composer"] [data-command-id="discourse-ai:composer:generate_titles"]'
      )
      .exists("shows title suggestion action for new topic with enough text");

    await fillIn(".command-center__input", "custom prompt");
    assert
      .dom('[data-command-id="discourse-ai:composer:custom_prompt"]')
      .doesNotExist("excludes custom_prompt from Command Center");

    await fillIn(".command-center__input", "proofread");
    assert
      .dom(
        '[data-group="composer"] [data-command-id="discourse-ai:composer:proofread"]'
      )
      .exists("shows proofread action in Composer group");

    await click('[data-command-id="discourse-ai:composer:proofread"]');
    assert
      .dom(".command-center-modal")
      .doesNotExist("closes Command Center modal before opening proofread");
    assert
      .dom(".composer-ai-helper-modal")
      .exists("opens AI helper diff modal for proofreading");

    await click(".composer-ai-helper-modal .btn-flat.discard");
    assert
      .dom(".composer-ai-helper-modal")
      .doesNotExist("closes AI helper diff modal when discarded");
  });

  test("hides title generation while keeping proofread when replying to a topic", async function (assert) {
    await visit("/t/internationalization-localization/280");
    await click("#topic-footer-buttons .create");
    await fillIn(
      ".d-editor-input",
      "This is a reply with more than forty characters so proofreading works without title generation."
    );

    await triggerKeyEvent(".d-editor-input", "keydown", "K", {
      ...metaModifier,
      altKey: true,
    });

    await fillIn(".command-center__input", "proofread");
    assert
      .dom(
        '[data-group="composer"] [data-command-id="discourse-ai:composer:proofread"]'
      )
      .exists("shows proofread action on topic reply");

    await fillIn(".command-center__input", "suggest topic titles");
    assert
      .dom('[data-command-id="discourse-ai:composer:generate_titles"]')
      .doesNotExist("hides generate_titles when replying to an existing topic");
  });
});
