import { module, test } from "qunit";
import {
  agentMcpTools,
  updateAgentMcpToolSelection,
} from "discourse/plugins/discourse-ai/discourse/lib/ai-agent-mcp-tools";

module("Unit | Lib | ai-agent-mcp-tools", function () {
  test("assigning an MCP server before it lists tools keeps its tools dynamic", function (assert) {
    const server = { id: 1, tools: [] };
    const data = { mcp_server_ids: [], mcp_server_tool_names: {} };
    const tools = agentMcpTools([server], data);

    assert.deepEqual(
      tools.map(({ id, selected }) => [id, selected]),
      [["mcp-1", false]]
    );

    const updated = updateAgentMcpToolSelection(tools, ["mcp-1"], data);
    assert.deepEqual(updated, {
      mcp_server_ids: [1],
      mcp_server_tool_names: {},
    });
    server.tools.push({ name: "list_topics" });
    assert.deepEqual(
      agentMcpTools([server], updated).map(({ id, selected }) => [
        id,
        selected,
      ]),
      [["mcp-1:list_topics", true]]
    );
  });

  test("selecting every current tool pins that selection and preserves existing all-tools assignments", function (assert) {
    const servers = [
      { id: 1, tools: [{ name: "list_topics" }] },
      { id: 2, tools: [{ name: "get_properties" }] },
      { id: 3, tools: [] },
    ];
    const data = { mcp_server_ids: [1, 3], mcp_server_tool_names: {} };
    const tools = agentMcpTools(servers, data);

    const updated = updateAgentMcpToolSelection(
      tools,
      ["mcp-1:list_topics", "mcp-2:get_properties", "mcp-3"],
      data
    );
    assert.deepEqual(updated, {
      mcp_server_ids: [1, 3, 2],
      mcp_server_tool_names: { 2: ["get_properties"] },
    });

    const newTool = { name: "new_tool" };
    servers[0].tools.push(newTool);
    servers[1].tools.push(newTool);
    const selected = agentMcpTools(servers, updated)
      .filter((tool) => tool.selected)
      .map((tool) => tool.id)
      .sort();

    assert.deepEqual(selected, [
      "mcp-1:list_topics",
      "mcp-1:new_tool",
      "mcp-2:get_properties",
      "mcp-3",
    ]);
  });

  test("restoring the saved selection before submit keeps an all-tools assignment", function (assert) {
    const servers = [{ id: 1, tools: [{ name: "read" }, { name: "search" }] }];
    const saved = { mcp_server_ids: [1], mcp_server_tool_names: {} };
    const tools = agentMcpTools(servers, saved);

    const draft = updateAgentMcpToolSelection(tools, ["mcp-1:read"], saved);
    assert.deepEqual(draft.mcp_server_tool_names, { 1: ["read"] });

    const restored = updateAgentMcpToolSelection(
      agentMcpTools(servers, draft),
      ["mcp-1:read", "mcp-1:search"],
      draft,
      saved
    );
    assert.deepEqual(restored, saved);
  });
});
