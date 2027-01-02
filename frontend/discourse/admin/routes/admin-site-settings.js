import { service } from "@ember/service";
import DiscourseRoute from "discourse/routes/discourse";

// Today's site settings page is retired: its URLs, with or without a
// category, open All settings. A filter names a setting, which the old page
// showed outside its category too, so the category only becomes a filter
// word when there's no filter.
export default class AdminSiteSettingsRoute extends DiscourseRoute {
  @service router;

  queryParams = { filter: {}, dependsOn: {} };

  beforeModel(transition) {
    // A visited URL has the whole query string; a named transition only the
    // declared params.
    const query = new URLSearchParams(
      transition.intent?.url?.split("?")[1] ?? ""
    );
    const param = (key) => query.get(key) ?? transition.to.queryParams?.[key];
    const category = transition.to.params?.category_id;

    const words = [
      param("dependsOn") ? `depends_on:${param("dependsOn")}` : null,
      param("filter"),
    ].filter(Boolean);
    if (!words.length && category && category !== "all_results") {
      words.push(`category:${category}`);
    }

    this.router.replaceWith("adminAllSettings", {
      queryParams: { filter: words.join(" ") || null },
    });
  }
}
