import { settingHomes } from "discourse/admin/lib/admin-ia-all-settings";
import { ajax } from "discourse/lib/ajax";

// The staff action log writes this instead of a secret setting's values.
const FILTERED = "[FILTERED]";

// How it once wrote a list of images, which can't be read back.
const IMAGE_RECORDS = "[#<Upload";

// Spike: site setting changes from the staff action log, newest first. Each
// names its setting as admins see it (`settingName`) and where it lives
// (`settingPlace`, e.g. "Discussions › Posting"); the key stays `subject`.
// A removed or hidden setting can't be changed (`settingEditable`).
export async function loadSettingChanges({ limit } = {}) {
  const data = { action_name: "change_site_setting" };
  if (limit) {
    data.limit = limit;
  }

  const result = await ajax("/admin/logs/staff_action_logs.json", { data });
  return withSettingNames(result.staff_action_logs);
}

// Whether writing a change's previous value back would restore it.
export function canRevert(change) {
  return (
    change.settingEditable &&
    change.previous_value !== FILTERED &&
    !change.previous_value?.startsWith(IMAGE_RECORDS)
  );
}

async function withSettingNames(changes) {
  const names = [...new Set(changes.map((change) => change.subject))];
  let humanized;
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
    settingName: humanized?.[change.subject] ?? change.subject,
    settingEditable: !humanized || change.subject in humanized,
    settingPlace: homes.get(change.subject)?.label,
  }));
}
