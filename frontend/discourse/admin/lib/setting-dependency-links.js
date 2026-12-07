import { urlForUpcomingChange } from "discourse/lib/admin-utilities";
import getURL from "discourse/lib/get-url";
import { escapeExpression } from "discourse/lib/utilities";

export default function settingDependencyLinks(setting, upcomingChanges) {
  return setting.depends_on
    .map((name, index) => {
      const href = Object.hasOwn(upcomingChanges ?? {}, name)
        ? urlForUpcomingChange(name)
        : getURL(
            `/admin/site_settings/category/all_results?filter=${encodeURIComponent(name)}`
          );
      const label =
        setting.depends_on_humanized_names?.[index] ||
        name.replaceAll("_", " ");
      return `<a href="${href}">${escapeExpression(label)}</a>`;
    })
    .join(", ");
}
