import { action } from "@ember/object";
import { service } from "@ember/service";
import { tabNameInFeature } from "discourse/admin/lib/admin-ia-breadcrumbs";
import { opensElsewhere } from "discourse/admin/lib/admin-ia-destination";
import { clearedParams } from "discourse/admin/lib/admin-ia-forms";
import { tabSettings } from "discourse/admin/lib/admin-ia-registry";
import {
  adminRedirectTarget,
  movedFeatureTarget,
} from "discourse/admin/lib/admin-redirects";
import { bind } from "discourse/lib/decorators";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminFeaturesItemTabRoute extends DiscourseRoute {
  @service currentUser;
  @service router;
  @service siteSettingChangeTracker;

  queryParams = {
    account_type: { replace: true },
    activation: { replace: true },
    additional_filters: { replace: true },
    address: { replace: true },
    asc: { replace: true },
    category_id: { replace: true },
    changeNamesFilter: { replace: true },
    claimed_by: { replace: true },
    created_by_id: { replace: true },
    created_from: { replace: true },
    created_through: { replace: true },
    email_type: { replace: true },
    enabled: { replace: true },
    endDate: { replace: true },
    end_date: { replace: true },
    error: { replace: true },
    field: { replace: true },
    filter: { replace: true },
    filters: { replace: true },
    flagged_by: { replace: true },
    from: { replace: true },
    from_date: { replace: true },
    group: { replace: true },
    impactRole: { replace: true },
    last_seen_at: { replace: true },
    locale: { replace: true },
    onlySelectedLocale: { replace: true },
    order: { replace: true },
    outdated: { replace: true },
    overridden: { replace: true },
    period: { replace: true },
    priority: { replace: true },
    q: { replace: true },
    range: { replace: true },
    reply_key: { replace: true },
    repoName: { replace: true },
    repoUrl: { replace: true },
    reviewed_by: { replace: true },
    score_type: { replace: true },
    scrollTo: { replace: true },
    searchType: { replace: true },
    sort: { replace: true },
    sort_order: { replace: true },
    startDate: { replace: true },
    start_date: { replace: true },
    status: { replace: true },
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
    const { section, item, breadcrumbs } =
      this.modelFor("adminFeatures.item") ?? {};
    const tab = item?.tabs.find((t) => t.id === params.tab_id);
    if (!tab) {
      return null;
    }

    return {
      key: `${item.id}/${tab.id}`,
      section,
      item,
      tab,
      breadcrumbs,
      settings: tabSettings(item, tab),
    };
  }

  titleToken() {
    const { item, tab } = this.currentModel ?? {};
    return item ? tabNameInFeature(item, tab) : null;
  }

  // Going to another tab stays on this route, where Ember keeps the old tab's
  // params: links back to it leave them out.
  resetController(controller, isExiting) {
    if (isExiting && this.currentModel) {
      const { item, tab } = this.currentModel;
      controller.setProperties(clearedParams(item, tab));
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

      if (await this.siteSettingChangeTracker.confirmTransition()) {
        transition.retry();
      }
    }
  }

  // A tab whose page is elsewhere (a link to its URL, a favorite) opens it.
  // A tab that's gone follows the redirect map, or shows the
  // feature's tabs.
  afterModel(model, transition) {
    const { page } = this.modelFor("adminFeatures.item") ?? {};
    if (!model && page) {
      this.#openMovedFeature(page, transition);
    } else if (!model) {
      const target = adminRedirectTarget(transition.intent?.url ?? "");
      target
        ? this.router.replaceWith(target)
        : this.router.replaceWith("adminFeatures.item.index");
    } else if (opensElsewhere(model.item, model.tab) && model.tab.route) {
      this.router.replaceWith(
        model.tab.route,
        ...(model.tab.routeModels ?? [])
      );
    }
  }

  // /admin/features/:section/:item, from before features dropped their
  // section segment, opens the feature.
  #openMovedFeature(page, transition) {
    const itemId = transition.to.params.tab_id;
    const url =
      transition.intent?.url ?? `/admin/features/${page.id}/${itemId}`;
    const target = movedFeatureTarget(url, page.id, itemId, this.currentUser);
    target
      ? this.router.replaceWith(target)
      : this.router.replaceWith("adminFeatures.item.index");
  }

  // A phone's header names the feature, as its tabs name the tab.
  @action
  _collectTitleTokens(tokens) {
    tokens.pageTitle = this.currentModel?.item.name;
    return super._collectTitleTokens(tokens);
  }
}
