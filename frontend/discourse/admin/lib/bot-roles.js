import { ajax } from "discourse/lib/ajax";
import { i18n } from "discourse-i18n";

export const BOT_ROLES = ["admin", "moderator"];
export const BOT_ROLE_TIMEFRAMES = [
  "day",
  "week",
  "month",
  "custom",
  "forever",
];

export function botRoleText(key, options) {
  return i18n(`admin.bot_roles.${key}`, options);
}

export function formatBotRoleDate(date) {
  return moment(date).format("lll");
}

export function botRoleUntil(date) {
  return date
    ? botRoleText("until", { date: formatBotRoleDate(date) })
    : botRoleText("no_expiry");
}

export function botRoleTimeframe(timeframe, expiresAt) {
  return timeframe === "custom" && expiresAt
    ? botRoleText("custom_timeframe", { date: formatBotRoleDate(expiresAt) })
    : botRoleText(`timeframe.${timeframe}`);
}

export async function grantBotRole(botId, role, data) {
  try {
    return await ajax(`/admin/users/${botId}/bot_roles/${role}.json`, {
      type: "PUT",
      data,
    });
  } catch (error) {
    const nonce = error.jqXHR?.responseJSON?.second_factor_challenge_nonce;
    if (!nonce) {
      throw error;
    }
    return { nonce };
  }
}

export function revokeBotRole(botId, role) {
  return ajax(`/admin/users/${botId}/bot_roles/${role}.json`, {
    type: "DELETE",
  });
}
