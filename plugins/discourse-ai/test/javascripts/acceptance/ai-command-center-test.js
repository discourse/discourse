import {
  click,
  currentURL,
  fillIn,
  find,
  triggerKeyEvent,
  visit,
  waitUntil,
} from "@ember/test-helpers";
import { test } from "qunit";
import { cloneJSON } from "discourse/lib/object";
import topicFixtures from "discourse/tests/fixtures/topic";
import {
  acceptance,
  metaModifier,
  publishToMessageBus,
  updateCurrentUser,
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

acceptance(
  "Discourse AI - Command Center bot and summarization",
  function (needs) {
    needs.settings({
      enable_command_center: true,
      discourse_ai_enabled: true,
      ai_bot_enabled: true,
      ai_summarization_enabled: true,
    });

    needs.user({
      admin: true,
      ai_enabled_agents: [
        {
          id: -1,
          user_id: -100,
          username: "forum_helper",
          name: "Forum helper",
          description: "General assistant",
          allow_personal_messages: true,
          default_llm_id: 1,
          has_default_llm: true,
          force_default_llm: false,
        },
        {
          id: -2,
          user_id: -101,
          username: "code_bot",
          name: "Code Reviewer",
          description: "Reviews code",
          allow_personal_messages: true,
          default_llm_id: 1,
          has_default_llm: true,
          force_default_llm: false,
        },
      ],
      ai_available_llm_models: [
        { id: 1, model_name: "gpt-4", display_name: "GPT-4" },
      ],
    });

    needs.pretender((server, helper) => {
      server.get("/u/search/users", () =>
        helper.response({ users: [], groups: [] })
      );
      server.get("/search/query", () => helper.response({}));
      server.get("/discourse-ai/credits/status", () =>
        helper.response({
          topic_summaries: { hard_limit_reached: false },
        })
      );
      server.get("/discourse-ai/ai-bot/conversations.json", () =>
        helper.response({
          starred_conversations: [],
          conversations: [
            {
              id: 89,
              title: "SQL optimization tips",
              slug: "sql-optimization-tips",
            },
          ],
          meta: { has_more: false },
        })
      );
      server.get("/t/280.json", () => {
        const json = cloneJSON(topicFixtures["/t/280/1.json"]);
        json.summarizable = true;
        json.has_cached_summary = true;
        return helper.response(json);
      });
      server.get("/discourse-ai/summarization/t/280", () =>
        helper.response({
          ai_topic_summary: {
            summarized_text: "Topic summary output",
            summarized_on: "2026-01-01T00:00:00.000Z",
            updated_at: "2026-01-01 00:00:00 UTC",
          },
        })
      );
    });

    test("surfaces AI bot actions, agent picker submenu, conversation search, and Ask AI draft", async function (assert) {
      await visit("/latest");
      await triggerKeyEvent(document, "keydown", "K", metaModifier);

      assert
        .dom('[data-command-id="discourse-ai:new-conversation"]')
        .exists("shows New AI conversation action");
      assert
        .dom('[data-command-id="discourse-ai:new-conversation-with-agent"]')
        .exists("shows agent picker action when multiple agents exist");

      await click(
        '[data-command-id="discourse-ai:new-conversation-with-agent"]'
      );
      assert
        .dom('[data-command-id="discourse-ai:agent:-2"]')
        .exists("lists Code Reviewer agent in submenu");

      await click('[data-command-id="discourse-ai:agent:-2"]');
      assert.strictEqual(
        currentURL(),
        "/discourse-ai/ai-bot/conversations?agent=code-reviewer",
        "navigates to conversations route with slugified agent query param"
      );

      await visit("/latest");
      await triggerKeyEvent(document, "keydown", "K", metaModifier);
      await fillIn(".command-center__input", "optimization");

      await waitUntil(() =>
        document.querySelector(
          '[data-command-id="discourse-ai:conversation:89"]'
        )
      );
      assert
        .dom('[data-command-id="discourse-ai:conversation:89"]')
        .exists("returns matching AI bot conversation from search");
      assert
        .dom('[data-command-id="discourse-ai:ask:optimization"]')
        .exists("offers Ask AI about query item");

      await click('[data-command-id="discourse-ai:ask:optimization"]');
      assert.strictEqual(
        currentURL(),
        "/discourse-ai/ai-bot/conversations?agent=forum-helper",
        "clears prior agent query param and navigates to default AI bot conversation after clicking Ask AI"
      );
      assert
        .dom("#ai-bot-conversations-input")
        .hasValue(
          "optimization",
          "hydrates AI draft input with the searched query"
        );

      await triggerKeyEvent(document, "keydown", "K", metaModifier);
      await fillIn(".command-center__input", "follow up prompt");
      await waitUntil(() =>
        document.querySelector(
          '[data-command-id="discourse-ai:ask:follow up prompt"]'
        )
      );
      await click('[data-command-id="discourse-ai:ask:follow up prompt"]');
      assert
        .dom("#ai-bot-conversations-input")
        .hasValue(
          "follow up prompt",
          "applies Ask AI draft immediately when already on conversations route"
        );
      assert.strictEqual(
        this.owner
          .lookup("service:session-store")
          .get("ai-bot-conversations-draft"),
        null,
        "clears consumed draft from sessionStore on same-route handoff"
      );
    });

    test("surfaces Summarize topic contextual action on summarizable topics", async function (assert) {
      await visit("/t/internationalization-localization/280");
      await triggerKeyEvent(document, "keydown", "K", metaModifier);

      assert
        .dom('[data-command-id="discourse-ai:summarize-topic"]')
        .exists(
          "shows Summarize topic contextual action on summarizable topic"
        );

      await click('[data-command-id="discourse-ai:summarize-topic"]');
      assert
        .dom(".ai-summary-modal")
        .exists("opens AI summary modal from Command Center");
    });

    test("excludes agents without a usable LLM when ai_available_llm_models is empty", async function (assert) {
      updateCurrentUser({
        ai_enabled_agents: [
          {
            id: -1,
            name: "External Agent",
            username: "external_agent",
            allow_personal_messages: true,
            external_bot: true,
          },
          {
            id: -2,
            name: "Default LLM Agent",
            username: "default_llm_agent",
            allow_personal_messages: true,
            has_default_llm: true,
          },
          {
            id: -3,
            name: "Unconfigured Agent",
            username: "unconfigured_agent",
            allow_personal_messages: true,
            has_default_llm: false,
          },
        ],
        ai_available_llm_models: [],
      });

      await visit("/latest");
      await triggerKeyEvent(document, "keydown", "K", metaModifier);
      await click(
        '[data-command-id="discourse-ai:new-conversation-with-agent"]'
      );

      assert
        .dom('[data-command-id="discourse-ai:agent:-1"]')
        .exists("includes external bot agent");
      assert
        .dom('[data-command-id="discourse-ai:agent:-2"]')
        .exists("includes agent with default LLM");
      assert
        .dom('[data-command-id="discourse-ai:agent:-3"]')
        .doesNotExist("excludes agent without external bot or default LLM");
    });
  }
);

acceptance("Discourse AI - Command Center Ask AI discovery", function (needs) {
  let discoveryQueries;
  let lastRequestId;

  needs.settings({
    enable_command_center: true,
    discourse_ai_enabled: true,
    ai_bot_enabled: false,
    ai_ask_ai_enabled: true,
    ai_ask_ai_agent: "-41",
  });

  needs.user({
    admin: true,
    can_use_ask_ai: true,
  });

  needs.hooks.beforeEach(() => {
    discoveryQueries = [];
    lastRequestId = null;
  });

  needs.pretender((server, helper) => {
    server.get("/u/search/users", () =>
      helper.response({ users: [], groups: [] })
    );
    server.get("/search/query", () => helper.response({}));
    server.post("/discourse-ai/discoveries/reply", (request) => {
      const data = helper.parsePostData(request.requestBody);
      discoveryQueries.push(data.query);
      lastRequestId = data.request_id;
      return helper.response({ request_id: data.request_id });
    });
  });

  test("streams Ask AI discovery inline inside Command Center and re-queries on Enter", async function (assert) {
    await visit("/latest");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await fillIn(".command-center__input", "thumbnails");

    await waitUntil(() =>
      document.querySelector(
        '[data-group="search"] [data-command-id="discourse-ai:ask:thumbnails"]'
      )
    );
    assert
      .dom(
        '[data-group="search"] [data-command-id="discourse-ai:ask:thumbnails"] .command-center__item-arrow'
      )
      .exists("shows drilldown arrow on Ask AI search item");
    assert
      .dom(
        '[data-command-id="discourse-ai:ask:thumbnails"] mark.command-center__highlight'
      )
      .doesNotExist("does not highlight echoed query in Ask AI row");

    find('[data-command-id="discourse-ai:ask:thumbnails"]').dispatchEvent(
      new MouseEvent("click", { bubbles: true, cancelable: true })
    );
    await waitUntil(() => discoveryQueries.length === 1);
    await publishToMessageBus("/discourse-ai/discoveries", {
      request_id: lastRequestId,
      query: "thumbnails",
      ai_discover_reply: "Video thumbnails answer.",
      answerable: true,
      done: true,
    });
    assert.deepEqual(
      discoveryQueries,
      ["thumbnails"],
      "sends discovery request for selected query"
    );
    assert
      .dom(".command-center__panel .ai-search-discoveries")
      .exists("renders AI search discovery inline inside Command Center")
      .includesText("Video thumbnails answer.");
    assert
      .dom(".ai-search-discoveries__default-preference")
      .doesNotExist("hides Make Ask AI default toggle inside Command Center");

    await fillIn(".command-center__input", "backups");
    find(".command-center__input").dispatchEvent(
      new KeyboardEvent("keydown", {
        key: "Enter",
        bubbles: true,
        cancelable: true,
      })
    );
    await waitUntil(() => discoveryQueries.length === 2);
    await publishToMessageBus("/discourse-ai/discoveries", {
      request_id: lastRequestId,
      query: "backups",
      ai_discover_reply: "Backups answer.",
      answerable: true,
      done: true,
    });
    assert.deepEqual(
      discoveryQueries,
      ["thumbnails", "backups"],
      "triggers a new discovery request when pressing Enter in the panel"
    );
    assert
      .dom(".command-center__panel .ai-search-discoveries")
      .includesText("Backups answer.");

    await triggerKeyEvent(".command-center__input", "keydown", "Escape");
    assert
      .dom(".command-center__panel")
      .doesNotExist("closes discovery panel on Escape");
    assert
      .dom(".command-center__input")
      .hasValue("thumbnails", "restores prior query on Escape");
    assert
      .dom('[data-command-id="discourse-ai:ask:thumbnails"]')
      .exists("restores Command Center search results");
  });
});
