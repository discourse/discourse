import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import AiAgentToolCost from "discourse/plugins/discourse-ai/discourse/components/ai-agent-tool-cost";

module("Integration | Component | AiAgentToolCost", function (hooks) {
  setupRenderingTest(hooks);

  test("shows the combined tool count before expanding the cost breakdown", async function (assert) {
    const tools = [{ name: "Read", tokenCount: 74 }];
    const mcpServers = [
      { name: "Sample server", selectedToolCount: 5, selectedTokenCount: 750 },
    ];

    await render(
      <template>
        <AiAgentToolCost @mcpServers={{mcpServers}} @tools={{tools}} />
      </template>
    );

    assert.dom(".ai-agent-tool-cost summary").includesText("6 tools");
  });
});
