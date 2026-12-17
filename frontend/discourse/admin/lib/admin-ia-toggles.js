// Spike: the site setting that switches a feature on or off, by `item` or
// `item/tab`. Settings a site doesn't have (plugin not installed) are skipped
// at runtime, so a feature only gets a toggle where it can be switched.
// Plugins name theirs with `toggleSetting` in `api.addAdminFeature`.
import { pluginToggleSetting } from "discourse/lib/admin-ia-plugin-features";

export const ADMIN_IA_TOGGLES = {
  "welcome-banner": "enable_welcome_banner",
  chat: "chat_enabled",
  live: "live_enabled",
  events: "discourse_events_enabled",
  solved: "solved_enabled",
  "topic-voting": "topic_voting_enabled",
  "post-voting": "post_voting_enabled",
  policies: "policy_enabled",
  assign: "assign_enabled",
  automation: "discourse_automation_enabled",
  "localization/ai-translation": "ai_translation_enabled",
  "composer/polls": "poll_enabled",
  "composer/templates": "discourse_templates_enabled",
  "emoji-and-reactions/emoji": "enable_emoji",
  "emoji-and-reactions/gifs": "enable_gifs",
  "emoji-and-reactions/reactions": "discourse_reactions_enabled",
  badges: "enable_badges",
  gamification: "discourse_gamification_enabled",
  rewind: "discourse_rewind_enabled",
  discobot: "discourse_narrative_bot_enabled",
  "users/user-notes": "user_notes_enabled",
  "login-providers/apple": "sign_in_with_apple_enabled",
  "login-providers/amazon": "enable_login_with_amazon",
  "login-providers/microsoft": "microsoft_auth_enabled",
  "login-providers/oauth2": "oauth2_enabled",
  "login-providers/openid-connect": "openid_connect_enabled",
  "login-providers/lti": "lti_enabled",
  "security/captcha": "discourse_captcha_enabled",
  "spam/ai-spam-detection": "ai_spam_detection_enabled",
  "review-queue-suggestions": "ai_reviewable_action_suggestions_enabled",
  "data-explorer": "data_explorer_enabled",
  "ai-helper": "ai_helper_enabled",
  bot: "ai_bot_enabled",
  embeddings: "ai_embeddings_enabled",
  "sentiment-and-emotion": "ai_sentiment_enabled",
  summaries: "ai_summarization_enabled",
  "chat-integrations": "chat_integration_enabled",
  github: "enable_discourse_github_plugin",
  patreon: "patreon_enabled",
  zendesk: "zendesk_enabled",
  "rss-polling": "rss_polling_enabled",
  "mcp-server": "mcp_server_enabled",
  ads: "discourse_adplugin_enabled",
  affiliate: "affiliate_enabled",
  subscriptions: "discourse_subscriptions_enabled",
};

export function toggleSettingFor(itemId, tabId) {
  return (
    pluginToggleSetting(itemId, tabId) ??
    ADMIN_IA_TOGGLES[tabId ? `${itemId}/${tabId}` : itemId]
  );
}
