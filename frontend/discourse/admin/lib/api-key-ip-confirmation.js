import { allowsAnyIp } from "discourse/admin/lib/api-key-ips";
import { splitIpSettingEntries } from "discourse/admin/lib/ip-address-list";
import { ajax } from "discourse/lib/ajax";
import { i18n } from "discourse-i18n";

const PREFIX =
  "admin.site_settings.requires_confirmation_messages.api_key_default_allowed_ips";

export async function apiKeyIpConfirmation(value) {
  let count;
  try {
    /** @type {{ total_keys_using_default?: number }} */
    const result = await ajax("/admin/api/keys.json", {
      data: { uses_default: true, limit: 0 },
    });
    count = result.total_keys_using_default;
  } catch {
    // A missing count should not prevent the admin from confirming the change.
  }

  if (count === 0) {
    return null;
  }

  let prompt = "prompt";
  if (!value) {
    prompt = "clear";
  } else if (allowsAnyIp(splitIpSettingEntries(value))) {
    prompt = "open";
  }
  return Number.isInteger(count) && count > 0
    ? i18n(`${PREFIX}.${prompt}_with_count`, { count })
    : i18n(`${PREFIX}.${prompt}`);
}
