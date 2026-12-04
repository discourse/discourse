import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/d-select-helper";
import AiExternalAgentConnect from "discourse/plugins/discourse-ai/discourse/components/ai-external-agent-connect";

const BOT = ".ai-external-agent-connect__picker";
const GROUPS = ".form-kit__field[data-name='allowed_group_ids'] .d-select";

module("Integration | Component | AiExternalAgentConnect", function (hooks) {
  setupRenderingTest(hooks, { stubRouter: true });

  test("connects a free bot and the picked groups", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    this.owner.lookup("service:router").replaceWith = () => {};
    let saved;
    pretender.post("/admin/plugins/discourse-ai/ai-agents.json", (request) => {
      saved = JSON.parse(request.requestBody).ai_agent;
      return response({ ai_agent: { id: 9, ...saved } });
    });
    pretender.get("/admin/users/bots/username_suggestion.json", () =>
      response({ username: "night_rides" })
    );
    const avatar_template =
      "/letter_avatar_proxy/v4/letter/u/45deac/{size}.png";
    const model = {
      agents: { content: [], resultSetMeta: { llms: [] } },
      feature: { enabled: true },
      bots: [
        { id: 21, username: "ride_bot", has_api_key: true, avatar_template },
        {
          id: 22,
          username: "gig_bot",
          agent_name: "Gig guide",
          avatar_template,
        },
      ],
      groups: [
        { id: 10, name: "trust_level_0" },
        { id: 41, name: "cyclists" },
      ],
    };

    await render(
      <template><AiExternalAgentConnect @model={{model}} /></template>
    );
    await fillIn("[name='name']", "Night rides");
    await fillIn("[name='description']", "Plans the rides");

    assert.dom(`${BOT} [role='combobox']`).hasAttribute("placeholder", /bot/);

    await dSelect(BOT).open();

    assert
      .dom("[role='option'][data-value='21'] img.avatar")
      .exists("the row shows the bot's avatar");
    assert
      .dom(
        "[role='option'][data-value='22'] .ai-external-agent-connect__candidate-status"
      )
      .includesText("Gig guide", "the row says which agent uses the bot");
    assert.dSelect(BOT).hasDisabledOption(22);

    await dSelect(BOT).select(21);
    await dSelect(GROUPS).select(41);
    await dSelect(GROUPS).close();
    await click(".form-kit__button[type='submit']");

    assert.strictEqual(saved.user_id, 21);
    assert.deepEqual(saved.allowed_group_ids, [10, 41]);
  });
});
