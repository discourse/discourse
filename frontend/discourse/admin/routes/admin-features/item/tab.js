import { action } from "@ember/object";
import { service } from "@ember/service";
import { tabNameInFeature } from "discourse/admin/lib/admin-ia-breadcrumbs";
import { opensElsewhere } from "discourse/admin/lib/admin-ia-destination";
import { clearedQueryParams } from "discourse/admin/lib/admin-ia-forms";
import { tabSettings } from "discourse/admin/lib/admin-ia-registry";
import {
  adminPageRedirectTarget,
  transitionUrl,
} from "discourse/admin/lib/admin-page-redirects";
import { bind } from "discourse/lib/decorators";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminFeaturesItemTabRoute extends DiscourseRoute {
  @service router;
  @service siteSettingChangeTracker;

  queryParams = {
    account_type: { replace: true },
    activation: { replace: true },
    additional_filters: { replace: true },
    address: { replace: true },
    asc: { replace: true },
    category_id: { replace: true },
    claimed_by: { replace: true },
    created_by_id: { replace: true },
    created_from: { replace: true },
    created_through: { replace: true },
    error: { replace: true },
    filter: { replace: true },
    flagged_by: { replace: true },
    from: { replace: true },
    from_date: { replace: true },
    list: { replace: true },
    locale: { replace: true },
    onlySelectedLocale: { replace: true },
    order: { replace: true },
    outdated: { replace: true },
    overridden: { replace: true },
    priority: { replace: true },
    q: { replace: true },
    reply_key: { replace: true },
    reviewed_by: { replace: true },
    score_type: { replace: true },
    sort_order: { replace: true },
    subject: { replace: true },
    theme_id: { replace: true },
    to: { replace: true },
    to_date: { replace: true },
    topic_id: { replace: true },
    type: { replace: true },
    untranslated: { replace: true },
    user: { replace: true },
    username: { replace: true },
    uses_default: { replace: true },
  };

  activate() {
    super.activate(...arguments);
    this.router.on("routeDidChange", this.paramsChanged);
  }

  deactivate() {
    super.deactivate(...arguments);
    this.router.off("routeDidChange", this.paramsChanged);
  }

  @bind
  paramsChanged({ from, to }) {
    const path = (route) =>
      route && [route.name, route.parent?.params.item_id, route.params.tab_id];
    this.controller?.paramsChanged({
      sameTab: String(path(from)) === String(path(to)),
    });
  }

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

  titleToken() {
    const { item, tab } = this.currentModel ?? {};
    return item ? tabNameInFeature(item, tab) : null;
  }

  // Going to another tab stays on this route, where Ember keeps the old tab's
  // params: links back to it leave them out (`clearedQueryParams`).
  resetController(controller, isExiting) {
    if (isExiting && this.currentModel) {
      const { item, tab } = this.currentModel;
      controller.setProperties(clearedQueryParams(item, tab));
    }
  }

  // Leaving a tab with unsaved settings asks first.
  @action
  async willTransition(transition) {
    if (this.siteSettingChangeTracker.hasUnsavedChanges) {
      transition.abort();
      if (this.siteSettingChangeTracker.isSaving) {
        return;
      }

      if (await this.siteSettingChangeTracker.confirmLeave()) {
        transition.retry();
      }
    }
  }

  // A tab whose page is elsewhere (a link to its URL) opens it. A tab that's
  // gone follows the redirect map, or opens the feature.
  afterModel(model, transition) {
    if (!model) {
      const url = transitionUrl(this.router, transition);
      const target =
        url && adminPageRedirectTarget(url, this.currentUser, this.router);
      this.router.replaceWith(target || "adminFeatures.item.index");
    } else if (opensElsewhere(model.item, model.tab) && model.tab.route) {
      this.router.replaceWith(
        model.tab.route,
        ...(model.tab.routeModels ?? [])
      );
    }
  }

  // A phone's header names the feature, as its tabs name the tab.
  @action
  _collectTitleTokens(tokens) {
    tokens.pageTitle = this.currentModel?.item.name;
    return super._collectTitleTokens(tokens);
  }
}
