import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import AiExternalAgentNotice from "discourse/plugins/discourse-ai/discourse/components/ai-external-agent-notice";

module("Integration | Component | AiExternalAgentNotice", function (hooks) {
  setupRenderingTest(hooks, { stubRouter: true });

  test("shows singular effects and formats group and model lists", async function (assert) {
    const feature = {
      can_enable: true,
      ai_agents: 1,
      bot_accounts_to_create: 1,
      allowed_groups: [
        { name: "staff", full_name: "Staff" },
        { name: "members" },
      ],
      models: ["First model", "Second model"],
      sidebar_link: true,
      header_button: true,
    };
    await render(
      <template><AiExternalAgentNotice @feature={{feature}} /></template>
    );

    const text = assert.dom(".ai-external-agent-notice__text");
    text.includesText(
      "People can still mention or message this bot",
      "explains what works now"
    );
    text.includesText(
      "up to 1 AI agent in AI conversations to Staff or members.",
      "uses the singular and locale-aware group list"
    );
    text.includesText(
      "It answers using First model and Second model.",
      "formats the model list"
    );
    text.includesText(
      "It creates 1 bot account.",
      "uses the singular account form"
    );
    text.includesText(
      "get an AI bot link in their sidebar",
      "describes the sidebar effect"
    );
    text.includesText(
      "get an AI bot button in the header",
      "describes the header effect"
    );
    assert
      .dom(".btn-primary")
      .hasText("Enable AI bot", "can enable the feature");
  });

  test("shows plural effects and links to Models when there is no model", async function (assert) {
    const feature = {
      can_enable: true,
      ai_agents: 3,
      bot_accounts_to_create: 2,
      allowed_groups: [{ name: "staff" }],
      models: [],
    };
    await render(
      <template>
        <AiExternalAgentNotice @connecting={{true}} @feature={{feature}} />
      </template>
    );

    const text = assert.dom(".ai-external-agent-notice__text");
    text.includesText(
      "A bot you connect can still be mentioned or messaged",
      "uses the connect form wording"
    );
    text.includesText(
      "up to 3 AI agents in AI conversations to staff.",
      "uses the plural form"
    );
    text.includesText(
      "They cannot answer until a model is added.",
      "explains the missing model"
    );
    text.includesText(
      "It creates 2 bot accounts.",
      "uses the plural account form"
    );
    assert
      .dom(".ai-external-agent-notice__text a")
      .hasText("a model", "links from the sentence");
  });

  test("only offers review when enabling is unavailable", async function (assert) {
    const feature = { can_enable: false, ai_agents: 0 };
    await render(
      <template><AiExternalAgentNotice @feature={{feature}} /></template>
    );

    assert
      .dom(".ai-external-agent-notice__text")
      .includesText(
        "No other AI agents would be added to AI conversations.",
        "shows the empty effects variant"
      );
    assert
      .dom(".ai-external-agent-notice__actions")
      .hasText("Review in Features", "offers review without an enable button");
  });
});
