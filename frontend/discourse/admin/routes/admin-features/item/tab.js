import { service } from "@ember/service";
import { resolveFeatureTab } from "discourse/admin/lib/admin-ia-registry";
import DiscourseURL from "discourse/lib/url";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminFeaturesItemTabRoute extends DiscourseRoute {
  @service router;

  queryParams = {
    filter: { replace: true },
    filters: { replace: true },
    type: { replace: true },
  };

  model(params) {
    const { section, item, hasTabs } =
      this.modelFor("adminFeatures.item") ?? {};
    if (!item) {
      return null;
    }

    const found = resolveFeatureTab(item, params.tab_id);
    const isList = found.tab && !found.sections;
    return {
      key: `${item.id}/${params.tab_id}`,
      section,
      item,
      ...found,
      crumb:
        hasTabs && isList
          ? `/admin/features/${section.id}/${item.id}/${found.tab.id}`
          : null,
      titled: hasTabs,
      pageName: hasTabs ? found.tab?.name : item.name,
    };
  }

  // A tab that became a section, or moved, is an old URL: History and
  // Favorites still hold those, so they lead to where the tab went.
  afterModel(model) {
    if (!model || model.tab) {
      return;
    }

    const { moved, anchor, tabId } = model;
    if (moved) {
      this.router.replaceWith(
        "adminFeatures.item.tab",
        moved.section,
        moved.item,
        moved.tab
      );
      return;
    }

    const transition = tabId
      ? this.router.replaceWith("adminFeatures.item.tab", tabId)
      : this.router.replaceWith("adminFeatures.item.index");
    if (anchor) {
      transition.followRedirects().then(
        () => {
          DiscourseURL.replaceState(`#${anchor}`);
          DiscourseURL.jumpToElement(anchor);
        },
        () => {}
      );
    }
  }

  // A feature with a single tab is one page, named by the feature
  // (`pageName`, and no title of its own).
  titleToken() {
    const { tab, titled } = this.currentModel ?? {};
    return titled ? tab?.name : null;
  }
}
