// Spike: the site setting that switches a feature on or off, by `item` or
// `item/tab`. Settings a site doesn't have (plugin not installed) are skipped
// at runtime, so a feature only gets a toggle where it can be switched.
// Plugins name theirs with `toggleSetting` in `api.addAdminFeature`.
import {
  pluginToggleSetting,
  pluginToggleSettings,
} from "discourse/lib/admin-ia-plugin-features";

export const ADMIN_IA_TOGGLES = {
  "welcome-banner": "enable_welcome_banner",
  "emoji-and-reactions/emoji": "enable_emoji",
  "emoji-and-reactions/gifs": "enable_gifs",
  badges: "enable_badges",
  "mcp-server": "mcp_server_enabled",
};

export function toggleSettingFor(itemId, tabId) {
  return (
    pluginToggleSetting(itemId, tabId) ??
    ADMIN_IA_TOGGLES[tabId ? `${itemId}/${tabId}` : itemId]
  );
}

export function allToggleSettings() {
  return [
    ...new Set([...Object.values(ADMIN_IA_TOGGLES), ...pluginToggleSettings()]),
  ];
}
