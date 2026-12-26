import { ajax } from "discourse/lib/ajax";
import { AUTO_GROUPS } from "discourse/lib/constants";

// Spike: features that are upcoming changes turn on and off with the Upcoming
// changes page's endpoint, so its audience lock and logging apply.

/** The changes that page lists: the ones you can switch. */
export async function switchableChanges() {
  const result = await ajax(
    "/admin/config/upcoming-changes?filter_statuses=experimental,alpha,beta,stable"
  );
  return result.upcoming_changes ?? [];
}

export function isChangeOn(change) {
  return change.upcoming_change.enabled_for !== "no_one";
}

// The groups to send when switching on, as the Upcoming changes page does: a
// change whose audience can't be chosen goes to the audience it allows, the
// rest keep the groups they have.
function enableGroupNames(change, site) {
  const allowed = change.upcoming_change.allow_enabled_for;
  if (change.group_setting || !allowed || allowed.includes("specific_groups")) {
    return undefined;
  }
  const staff = site.groupsById?.[AUTO_GROUPS.staff.id]?.name;
  return allowed.includes("staff") ? [staff ?? AUTO_GROUPS.staff.name] : [];
}

export function switchChange(change, enabled, site) {
  return saveChange(
    change.setting,
    enabled,
    enabled ? enableGroupNames(change, site) : undefined
  );
}

/** Without `groupNames`, the change keeps the groups it has. */
export function saveChange(name, enabled, groupNames) {
  return ajax("/admin/config/upcoming-changes/toggle", {
    type: "PUT",
    contentType: "application/json",
    data: JSON.stringify({
      enabled,
      setting_name: name,
      ...(groupNames === undefined ? {} : { group_names: groupNames }),
    }),
  });
}
