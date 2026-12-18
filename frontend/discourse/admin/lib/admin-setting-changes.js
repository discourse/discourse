import { ajax } from "discourse/lib/ajax";

// Spike: site setting changes from the staff action log, newest first.
export async function loadSettingChanges({ subject, limit } = {}) {
  const data = { action_name: "change_site_setting" };
  if (subject) {
    data.subject = subject;
  }
  if (limit) {
    data.limit = limit;
  }

  const result = await ajax("/admin/logs/staff_action_logs.json", { data });
  return result.staff_action_logs;
}
