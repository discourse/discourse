import { fillIn, settled, triggerEvent, visit } from "@ember/test-helpers";
import { test } from "qunit";
import User from "discourse/models/user";
import {
  acceptance,
  updateCurrentUser,
} from "discourse/tests/helpers/qunit-helpers";

const INPUT = "#ai-bot-conversations-input";

acceptance("AI Bot - Conversations IME handling", function (needs) {
  let conversationRequests = 0;

  needs.user({
    ai_enabled_agents: [
      {
        id: -1,
        user_id: -100,
        username: "forum_helper",
        name: "Forum helper",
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

  needs.settings({
    discourse_ai_enabled: true,
    ai_bot_enabled: true,
    min_personal_message_post_length: 10,
  });

  needs.pretender((server, helper) => {
    server.get("/discourse-ai/credits/status", () => helper.response({}));
    server.get("/discourse-ai/ai-bot/conversations.json", () =>
      helper.response({
        conversations: [],
        meta: { has_more: false },
      })
    );

    server.post("/discourse-ai/ai-bot/conversations.json", () => {
      conversationRequests += 1;
      return helper.response({
        id: 1,
        topic_id: 1,
        topic_slug: "ai-conversation",
        post_url: "/t/ai-conversation/1/1",
      });
    });

    server.get("/t/:slug/:id.json", () => helper.response({}));
  });

  needs.hooks.beforeEach(() => (conversationRequests = 0));

  async function prepareDraft() {
    await visit("/discourse-ai/ai-bot/conversations");
    await fillIn(INPUT, "これはテスト入力として十分長い文章です");
  }

  test("Enter submits the message and cancels the keydown", async function (assert) {
    await prepareDraft();

    const event = new KeyboardEvent("keydown", {
      key: "Enter",
      keyCode: 13,
      bubbles: true,
      cancelable: true,
    });
    document.querySelector(INPUT).dispatchEvent(event);
    await settled();

    assert.true(event.defaultPrevented, "keydown default prevented");
    assert.strictEqual(conversationRequests, 1, "submitted once");
  });

  test("Enter submits from beforeinput when keydown leaves it", async function (assert) {
    await prepareDraft();

    await triggerEvent(INPUT, "keydown", { key: "Enter", keyCode: 229 });
    await triggerEvent(INPUT, "beforeinput", { inputType: "insertLineBreak" });

    assert.strictEqual(conversationRequests, 1, "submitted once");
  });

  test("submits with an agent default when no models are selectable", async function (assert) {
    updateCurrentUser({ ai_available_llm_models: [] });
    await prepareDraft();

    await triggerEvent(INPUT, "keydown", { key: "Enter" });

    assert.strictEqual(conversationRequests, 1, "submitted once");
  });

  test("Shift+Enter does not submit", async function (assert) {
    await prepareDraft();

    await triggerEvent(INPUT, "keydown", { key: "Enter", shiftKey: true });
    await triggerEvent(INPUT, "beforeinput", { inputType: "insertLineBreak" });

    assert.strictEqual(conversationRequests, 0, "did not submit");
  });

  test("IME-confirming Enter does not submit", async function (assert) {
    await prepareDraft();

    await triggerEvent(INPUT, "keydown", { key: "Enter", keyCode: 229 });
    await triggerEvent(INPUT, "beforeinput", {
      inputType: "insertCompositionText",
    });

    assert.strictEqual(conversationRequests, 0, "did not submit");
  });

  test("Enter does not submit with the meta_enter send shortcut", async function (assert) {
    updateCurrentUser({
      user_option: {
        ...User.current().user_option,
        send_shortcut: "meta_enter",
      },
    });
    await prepareDraft();

    await triggerEvent(INPUT, "keydown", { key: "Enter" });
    await triggerEvent(INPUT, "beforeinput", { inputType: "insertLineBreak" });

    assert.strictEqual(conversationRequests, 0, "did not submit");
  });

  test("Meta+Enter submits with the meta_enter send shortcut", async function (assert) {
    updateCurrentUser({
      user_option: {
        ...User.current().user_option,
        send_shortcut: "meta_enter",
      },
    });
    await prepareDraft();

    await triggerEvent(INPUT, "keydown", { key: "Enter", metaKey: true });

    assert.strictEqual(conversationRequests, 1, "submitted once");
  });

  test("an emptied input leaves an empty message", async function (assert) {
    await prepareDraft();
    await fillIn(INPUT, "");

    assert.strictEqual(
      this.owner.lookup("service:ai-bot-conversations-hidden-submit")
        .inputValue,
      ""
    );
  });
});
