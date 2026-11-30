import getURL from "discourse/lib/get-url";
import { escapeExpression } from "discourse/lib/utilities";

export default function settingDependencyLinks(setting, upcomingChanges) {
  return setting.depends_on
    .map((name, index) => {
      const filter = encodeURIComponent(name);
      const href = getURL(
        Object.hasOwn(upcomingChanges, name)
          ? `/admin/config/upcoming-changes?changeNamesFilter=${filter}`
          : `/admin/site_settings/category/all_results?filter=${filter}`
      );
      const label =
        setting.depends_on_humanized_names?.[index] ||
        name.replaceAll("_", " ");
      return `<a href="${href}">${escapeExpression(label)}</a>`;
    })
    .join(", ");
}
