// Spike: the site setting that switches a feature on or off, by `item` or
// `item/tab`. Settings a site doesn't have (plugin not installed) are skipped
// at runtime, so a feature only gets a toggle where it can be switched.
// Plugins name theirs with `toggle_setting` in config/admin_features.yml.
import {
  pluginToggleSetting,
  pluginToggleSettings,
} from "discourse/lib/admin-ia-plugin-features";

export const ADMIN_IA_TOGGLES = {
  "emoji-and-reactions/emoji": "enable_emoji",
  "emoji-and-reactions/gifs": "enable_gifs",
  badges: "enable_badges",
  "mcp-server": "mcp_server_enabled",
  // Core's login providers turn on like the plugins' ones beside them; a
  // provider without its credentials needs setup (its validator refuses).
  "social-login/discord": "enable_discord_logins",
  "social-login/facebook": "enable_facebook_logins",
  "social-login/github": "enable_github_logins",
  "social-login/google": "enable_google_oauth2_logins",
  "social-login/linkedin": "enable_linkedin_oidc_logins",
  "social-login/twitter": "enable_twitter_logins",
  "single-sign-on/discourseconnect": "enable_discourse_connect",
};

// Switches in a card's header (one tool on a tab, not the whole feature).
export const ADMIN_IA_CARD_TOGGLES = ["enable_safe_mode"];

export function toggleSettingFor(itemId, tabId) {
  return (
    pluginToggleSetting(itemId, tabId) ??
    ADMIN_IA_TOGGLES[tabId ? `${itemId}/${tabId}` : itemId]
  );
}

export function allToggleSettings() {
  return [
    ...new Set([
      ...Object.values(ADMIN_IA_TOGGLES),
      ...ADMIN_IA_CARD_TOGGLES,
      ...pluginToggleSettings(),
    ]),
  ];
}
