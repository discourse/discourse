import { i18n } from "discourse-i18n";

const PREFIX = "admin.dashboard.sections.system";

// Whether the installed version is up to date, from a VersionCheck: the
// icon, CSS modifier and message the dashboard shows. Home shows the message
// too, unless the check `failed`.
export function versionStatus(check) {
  if (
    check.noCheckPerformed ||
    (check.stale_data && !check.version_check_pending)
  ) {
    return {
      icon: "triangle-exclamation",
      className: "--critical",
      message: i18n(`${PREFIX}.update_check_failed`),
      failed: true,
    };
  }

  if (check.stale_data) {
    return {
      icon: "circle-check",
      className: "--ok",
      message: i18n("admin.dashboard.version_check_pending"),
    };
  }

  if (check.upToDate) {
    return {
      icon: "circle-check",
      className: "--ok",
      message: check.newerCommitsAvailable
        ? i18n("admin.dashboard.up_to_date_newer_commits", {
            count: check.newChangesCount,
          })
        : i18n("admin.dashboard.up_to_date"),
    };
  }

  return {
    icon: "triangle-exclamation",
    className: "--warning",
    message: check.latest_version
      ? i18n(`${PREFIX}.update_available`, { version: check.latest_version })
      : i18n("admin.dashboard.updates_available"),
  };
}
