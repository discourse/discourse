import { click, findAll, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import AiAgentToolCost from "discourse/plugins/discourse-ai/discourse/components/ai-agent-tool-cost";

module("Integration | Component | AiAgentToolCost", function (hooks) {
  setupRenderingTest(hooks);

  test("shows the combined tool count before expanding the cost breakdown", async function (assert) {
    const tools = [{ name: "Read", tokenCount: 74 }];
    const mcpServers = [
      {
        name: "Sample server",
        availableForAgent: true,
        selectedToolCount: 5,
        selectedTokenCount: 750,
      },
    ];

    await render(
      <template>
        <AiAgentToolCost @mcpServers={{mcpServers}} @tools={{tools}} />
      </template>
    );

    assert.dom(".ai-agent-tool-cost summary").includesText("6 tools");
  });

  // parity: plugin-ai.agents.edit.tool-cost
  test("counts the agent's upfront tools in the starting cost", async function (assert) {
    const tools = [
      { id: "Read", name: "Read", tokenCount: 74 },
      {
        id: "SearchSettings",
        name: "Settings",
        tokenCount: 59,
        deferable: true,
      },
      { id: "OtherTool", name: "Other tool", tokenCount: 280, deferable: true },
    ];
    const subagentTool = { name: "Spawn agent", tokenCount: 87 };
    const discoverySettings = { minimum_tokens: 500, token_count: 120 };
    const upfrontTools = ["SearchSettings"];
    const none = [];

    await render(
      <template>
        <AiAgentToolCost
          @discoverySettings={{discoverySettings}}
          @forcedTools={{none}}
          @mcpServers={{none}}
          @subagentTool={{subagentTool}}
          @tools={{tools}}
          @upfrontTools={{upfrontTools}}
        />
      </template>
    );

    assert
      .dom(".ai-agent-tool-cost summary")
      .includesText("~340 tokens at the start of a reply");
  });

  test("puts costs included in the upfront total first and emphasizes only those costs", async function (assert) {
    const tools = [
      { id: "Read", name: "Read", tokenCount: 74 },
      { id: "OtherTool", name: "Other tool", tokenCount: 280, deferable: true },
      {
        id: "ListCategories",
        name: "Categories",
        tokenCount: 29,
        deferable: true,
      },
    ];
    const mcpServers = [
      {
        name: "Sample server",
        availableForAgent: true,
        selectedToolCount: 5,
        selectedTokenCount: 750,
      },
    ];
    const discoverySettings = {
      minimum_tokens: 1000,
      token_count: 120,
    };
    const forcedTools = ["ListCategories"];

    await render(
      <template>
        <AiAgentToolCost
          @discoverySettings={{discoverySettings}}
          @forcedTools={{forcedTools}}
          @mcpServers={{mcpServers}}
          @tools={{tools}}
        />
      </template>
    );

    assert
      .dom(".ai-agent-tool-cost summary")
      .includesText("~223 tokens at the start of a reply");
    assert.dom(".ai-agent-tool-cost summary").includesText("3 tools");
    assert
      .dom(".ai-agent-tool-cost summary")
      .doesNotIncludeText("Many tools at the start");
    assert.dom(".ai-agent-tool-cost").doesNotHaveAttribute("open");
    await click(".ai-agent-tool-cost summary");
    assert
      .dom(".ai-agent-tool-cost")
      .includesText(
        "All selected tools would cost ~1,133 tokens if loaded upfront. Tool discovery is enabled, and reduces the starting cost. Forced tools still load upfront."
      );
    assert.deepEqual(
      findAll(".ai-agent-tool-cost__entry > :first-child").map((name) =>
        name.textContent.trim()
      ),
      [
        "Tool discovery",
        "Categories",
        "Read",
        "Other tool",
        "Sample server (MCP server)",
      ]
    );
    assert.deepEqual(
      findAll(".ai-agent-tool-cost__tokens.--upfront").map((cost) =>
        cost.textContent.trim()
      ),
      ["~120 tokens", "~29 tokens", "~74 tokens"]
    );
  });
});
