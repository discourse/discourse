import { i18n } from "discourse-i18n";

export function agentMcpTools(servers, data) {
  const assignedServers = new Set(data.mcp_server_ids);

  return servers.flatMap((server) => {
    const assigned = assignedServers.has(server.id);
    const selectedNames = new Set(
      assigned ? data.mcp_server_tool_names?.[server.id] : []
    );
    const available = new Map(
      (server.tools ?? []).map((tool) => [tool.name, tool])
    );
    const names = new Set([...available.keys(), ...selectedNames]);

    if (!names.size) {
      return [
        {
          id: `mcp-${server.id}`,
          name: i18n("discourse_ai.ai_agent.tools_modal.mcp_use_server"),
          help: i18n("discourse_ai.ai_agent.tools_modal.mcp_no_tools"),
          mcpServer: server,
          assignmentOnly: true,
          selected: assigned,
        },
      ];
    }

    return [...names]
      .map((name) => {
        const tool = available.get(name);
        const help = tool
          ? tool.description
          : i18n("discourse_ai.ai_agent.tools_modal.mcp_tool_unavailable");
        return {
          id: `mcp-${server.id}:${name}`,
          name: (typeof tool?.title === "string" && tool.title) || name,
          help: typeof help === "string" ? help : undefined,
          unavailable: !tool,
          mcpName: name,
          mcpServer: server,
          selected:
            assigned && (!selectedNames.size || selectedNames.has(name)),
        };
      })
      .sort((a, b) => a.name.localeCompare(b.name));
  });
}

export function updateAgentMcpToolSelection(
  tools,
  selectedIds,
  data,
  persistedData = data
) {
  const byServer = new Map();
  for (const tool of tools) {
    const serverId = tool.mcpServer.id;
    if (!byServer.has(serverId)) {
      byServer.set(serverId, []);
    }
    byServer.get(serverId).push(tool);
  }
  const selection = new Set(selectedIds);
  const serverIds = new Set(data.mcp_server_ids);
  const names = { ...data.mcp_server_tool_names };
  const persistedServerIds = new Set(persistedData.mcp_server_ids);
  let changed = false;

  for (const [serverId, serverTools] of byServer) {
    if (serverTools.every((tool) => tool.selected === selection.has(tool.id))) {
      continue;
    }

    changed = true;
    const selectedTools = serverTools.filter((tool) => selection.has(tool.id));
    delete names[serverId];
    if (selectedTools.length) {
      serverIds.add(serverId);
      const restoresAllTools =
        selectedTools.length === serverTools.length &&
        persistedServerIds.has(serverId) &&
        !persistedData.mcp_server_tool_names?.[serverId]?.length;
      if (!selectedTools[0].assignmentOnly && !restoresAllTools) {
        names[serverId] = selectedTools.map((tool) => tool.mcpName);
      }
    } else {
      serverIds.delete(serverId);
    }
  }

  return changed
    ? { mcp_server_ids: [...serverIds], mcp_server_tool_names: names }
    : {};
}
