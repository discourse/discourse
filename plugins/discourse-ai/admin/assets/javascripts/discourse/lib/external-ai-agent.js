import { ajax } from "discourse/lib/ajax";
import I18n, { i18n } from "discourse-i18n";

export const AGENTS_ROUTE = "adminPlugins.show.discourse-ai-agents";
export const AGENTS_API = "/admin/plugins/discourse-ai/ai-agents";

export function externalAgentText(key, options) {
  return i18n(`discourse_ai.ai_agent.external.${key}`, options);
}

export function formatExternalAgentList(names, empty = "", options) {
  return names.length
    ? new Intl.ListFormat(I18n.currentBcp47Locale, options).format(names)
    : empty;
}

export function formatExternalAgentGroups(groups, empty) {
  return formatExternalAgentList(
    groups.map(({ full_name, name }) => full_name || name),
    empty,
    { type: "disjunction" }
  );
}

export function saveExternalAgent(attributes, id) {
  return ajax(`${AGENTS_API}${id ? `/${id}` : ""}.json`, {
    type: id ? "PUT" : "POST",
    contentType: "application/json",
    data: JSON.stringify({ ai_agent: attributes }),
  });
}

export function updateBotFeatureOnList(agents, enabled) {
  for (const agent of agents.content) {
    if (
      agent.external_bot &&
      agent.setup &&
      agent.setup.feature_enabled !== enabled
    ) {
      agent.set("setup", { ...agent.setup, feature_enabled: enabled });
    }
  }
}
