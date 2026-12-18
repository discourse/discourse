import { service } from "@ember/service";
import { tabSettings } from "discourse/admin/lib/admin-ia-registry";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminFeaturesItemTabRoute extends DiscourseRoute {
  @service router;

  queryParams = {
    end_date: { replace: true },
    field: { replace: true },
    filter: { replace: true },
    filters: { replace: true },
    locale: { replace: true },
    onlySelectedLocale: { replace: true },
    outdated: { replace: true },
    overridden: { replace: true },
    q: { replace: true },
    range: { replace: true },
    start_date: { replace: true },
    theme_id: { replace: true },
    type: { replace: true },
    untranslated: { replace: true },
  };

  model(params) {
    const { section, item } = this.modelFor("adminFeatures.item") ?? {};
    const tab = item?.tabs.find((t) => t.id === params.tab_id);
    if (!tab) {
      return null;
    }

    return {
      key: `${item.id}/${tab.id}`,
      section,
      item,
      tab,
      settings: tabSettings(item, tab),
    };
  }

  // A single-tab feature is one page, named by the feature.
  titleToken() {
    const { item, tab } = this.currentModel ?? {};
    return item?.tabs.length > 1 ? tab.name : null;
  }

  afterModel(model) {
    if (!model) {
      this.router.replaceWith("adminFeatures.item.index");
    }
  }
}
