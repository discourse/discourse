import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import AiAgentToolSummary from "discourse/plugins/discourse-ai/discourse/components/ai-agent-tool-summary";

module("Integration | Component | AiAgentToolSummary", function (hooks) {
  setupRenderingTest(hooks);

  test("shows an assigned MCP server with no listed tools in the summary", async function (assert) {
    const tools = [
      {
        id: "mcp-1",
        name: "Use this server’s tools when available",
        mcpServer: { id: 1, name: "Example connector" },
        assignmentOnly: true,
      },
    ];
    const forcedTools = [];

    await render(
      <template>
        <AiAgentToolSummary @forcedTools={{forcedTools}} @tools={{tools}} />
      </template>
    );

    assert.dom(".admin-config-area-card__title").hasText("No tools selected");
    assert
      .dom(".ai-agent-tool-summary__groups dt")
      .hasText("Example connector");
    assert
      .dom(".ai-agent-tool-summary__groups dd")
      .hasText("The server currently lists no tools.");
  });
});
