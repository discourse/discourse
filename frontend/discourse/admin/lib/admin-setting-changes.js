import { settingHomes } from "discourse/admin/lib/admin-ia-all-settings";
import { ajax } from "discourse/lib/ajax";

// The log writes this instead of a secret setting's values.
const FILTERED = "[FILTERED]";

/**
 * Site setting changes from the staff action log, newest first. Each names its
 * setting as admins see it (`settingName`) and where it lives (`settingPlace`,
 * e.g. "Discussion › Posting"); the key stays `subject`.
 *
 * @param {{ limit?: number }} [options]
 */
export async function loadSettingChanges({ limit } = {}) {
  const data = { action_name: "change_site_setting" };
  if (limit) {
    data.limit = limit;
  }

  const result = await ajax("/admin/logs/staff_action_logs.json", { data });
  return withSettingNames(result.staff_action_logs);
}

/**
 * Whether writing a change's previous value back would restore it.
 *
 * @param {object} change
 */
export function canRevert(change) {
  return change.previous_value !== FILTERED;
}

async function withSettingNames(changes) {
  const names = [...new Set(changes.map((change) => change.subject))];
  let humanized = {};
  if (names.length) {
    try {
      const { site_settings } = await ajax("/admin/config/site_settings.json", {
        data: { filter_names: names },
      });
      humanized = Object.fromEntries(
        site_settings.map((s) => [s.setting, s.humanized_name])
      );
    } catch {
      // Without names, the keys still say which setting changed.
    }
  }
  const homes = settingHomes();
  return changes.map((change) => ({
    ...change,
    settingName: humanized[change.subject] ?? change.subject,
    settingPlace: homes.get(change.subject)?.label,
  }));
}
