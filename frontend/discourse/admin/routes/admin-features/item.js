import { service } from "@ember/service";
import { featureBreadcrumbs } from "discourse/admin/lib/admin-ia-breadcrumbs";
import { firstTab } from "discourse/admin/lib/admin-ia-destination";
import {
  findAdminIaFeature,
  findAdminIaPage,
  findAdminIaShortcut,
  shortcutPath,
} from "discourse/admin/lib/admin-ia-registry";
import { adminRedirectTarget } from "discourse/admin/lib/admin-redirects";
import DiscourseRoute from "discourse/routes/discourse";

// A feature's tabs, or a page of cards: a section's or group's features, or
// (without a tab in the URL) a feature's tabs.
export default class AdminFeaturesItemRoute extends DiscourseRoute {
  @service currentUser;
  @service router;

  model(params, transition) {
    const feature = findAdminIaFeature(params.item_id, this.currentUser);
    if (feature) {
      const { section, item } = feature;
      return {
        section,
        item,
        breadcrumbs: featureBreadcrumbs(section, item, this.currentUser),
      };
    }
    const page = findAdminIaPage(params.item_id, this.currentUser);
    if (page) {
      return {
        page: {
          ...page,
          breadcrumbs: featureBreadcrumbs(page, null, this.currentUser),
        },
      };
    }
    // A shortcut opens what its card does; a feature that became a tab, or
    // moved, follows the redirect map.
    const shortcut = findAdminIaShortcut(params.item_id, this.currentUser);
    const url = transition.intent?.url ?? `/admin/features/${params.item_id}`;
    const target = shortcut
      ? shortcutPath(shortcut, this.currentUser)
      : adminRedirectTarget(url);
    if (target) {
      this.router.replaceWith(target);
    }
    return null;
  }

  // A page with a single card is that card's page.
  afterModel(model, transition) {
    if (!model) {
      if (!transition.isAborted) {
        // Moderators on an admin-only page go Home, like on All settings.
        this.router.replaceWith(
          this.currentUser.admin ? "adminFeatures.index" : "admin.dashboard"
        );
      }
      return;
    }
    const [card, ...others] = model.page?.items ?? [];
    if (card && !others.length && !card.shortcut) {
      this.router.replaceWith(
        "adminFeatures.item.tab",
        card.id,
        firstTab(card).id
      );
    }
  }

  titleToken() {
    const model = this.currentModel;
    return model?.item?.name ?? model?.page?.name;
  }
}
