import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import AiExternalAgentNotice from "discourse/plugins/discourse-ai/discourse/components/ai-external-agent-notice";

module("Integration | Component | AiExternalAgentNotice", function (hooks) {
  setupRenderingTest(hooks, { stubRouter: true });

  test("qualifies agent counts with the site-wide audience and lists the models", async function (assert) {
    const feature = {
      can_enable: true,
      ai_agents: 1,
      agent_groups: [
        { name: "staff", full_name: "Staff", count: 1 },
        { name: "members", count: 1 },
      ],
      bot_accounts_to_create: 1,
      allowed_groups: [
        { name: "support", full_name: "Support team" },
        { name: "partners" },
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
      "members of Support team or partners can see 1 other agent in AI conversations if they belong to a group listed below",
      "limits the per-group counts to members with site-wide conversation access"
    );
    assert
      .dom(".ai-external-agent-notice li:first-child")
      .hasText("1 agent for Staff", "shows the named group's count");
    assert
      .dom(".ai-external-agent-notice li:last-child")
      .hasText("1 agent for members", "falls back to the group name");
    text.includesText(
      "It can use First model and Second model.",
      "formats the model list"
    );
    text.includesText(
      "Enabling AI bot creates 1 bot account.",
      "uses the singular account form"
    );
    text.includesText(
      "Members with access will see an AI bot link in their navigation."
    );
    assert
      .dom(".btn-primary")
      .hasText("Enable AI bot", "can enable the feature");
    assert
      .dom(".ai-external-agent-notice__actions button + a")
      .hasText(
        "Review in Features",
        "links to the feature below the enable action"
      );
  });

  test("shows plural effects and links to Models when there is no model", async function (assert) {
    const feature = {
      can_enable: true,
      ai_agents: 3,
      agent_groups: [{ name: "staff", count: 3 }],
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
    text.includesText("3 agents for staff", "uses the plural form");
    text.includesText(
      "members of staff can see up to 3 other agents",
      "qualifies the audience even when no model is available"
    );
    text.includesText(
      "Add a model so they can reply.",
      "explains the missing model"
    );
    text.includesText(
      "Enabling AI bot creates 2 bot accounts.",
      "uses the plural account form"
    );
    assert
      .dom(".ai-external-agent-notice__text a")
      .hasText("a model", "links from the sentence");
  });

  test("only offers review when enabling is unavailable", async function (assert) {
    const feature = {
      can_enable: false,
      ai_agents: 0,
      allowed_groups: [{ name: "staff" }],
    };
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

  test("shows no agent counts when no group can start conversations", async function (assert) {
    const feature = {
      ai_agents: 1,
      agent_groups: [{ name: "staff", count: 1 }],
      allowed_groups: [],
      sidebar_link: true,
    };
    await render(
      <template><AiExternalAgentNotice @feature={{feature}} /></template>
    );

    assert
      .dom(".ai-external-agent-notice__text")
      .includesText(
        "No groups can currently start AI conversations.",
        "explains the empty audience"
      );
    assert
      .dom(".ai-external-agent-notice__text ul")
      .doesNotExist("agent groups alone do not confer conversation access");
  });
});
