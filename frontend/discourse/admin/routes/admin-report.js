import { action } from "@ember/object";
import { service } from "@ember/service";
import { findAdminIaItem } from "discourse/admin/lib/admin-ia-registry";
import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

// The dashboard a report was opened from, if any: /admin/dashboard or the
// feature tab showing it.
const DASHBOARD_ROUTES = ["adminDashboard"];

function dashboardTab(from) {
  if (from?.name !== "adminFeatures.item.tab") {
    return;
  }
  const { section_id, item_id } = from.parent?.params ?? {};
  const tab = findAdminIaItem(section_id, item_id)?.tabs?.find(
    ({ id }) => id === from.params.tab_id
  );
  const routes = [tab?.route, ...(tab?.covers ?? [])];
  if (routes.some((route) => DASHBOARD_ROUTES.includes(route))) {
    return [section_id, item_id, tab.id];
  }
}

function backToDashboard(from) {
  const label = "admin.reports.back_to_dashboard";
  const query = from?.queryParams;
  if (DASHBOARD_ROUTES.includes(from?.name)) {
    return { route: from.name, query, label };
  }
  const models = dashboardTab(from);
  return models && { route: from.name, models, query, label };
}

export default class AdminReportRoute extends DiscourseRoute {
  @service router;

  queryParams = {
    start_date: { refreshModel: true },
    end_date: { refreshModel: true },
    filters: { refreshModel: true },
    chart_grouping: { refreshModel: true },
    mode: { refreshModel: true },
  };

  titleToken() {
    return i18n("admin.config.reports.title");
  }

  beforeModel(transition) {
    if (transition.from?.name === this.routeName) {
      return;
    }

    this.backLink = backToDashboard(transition.from) ?? null;
  }

  setupController(controller, model) {
    super.setupController(controller, model);

    if (this.backLink) {
      controller.setBackLink(this.backLink);
    } else {
      controller.resetBackLink();
    }
  }

  model(params) {
    params.customFilters = params.filters;
    delete params.filters;

    params.startDate =
      params.start_date ||
      moment()
        .subtract(1, "day")
        .subtract(1, "month")
        .startOf("day")
        .format("YYYY-MM-DD");
    delete params.start_date;

    params.endDate =
      params.end_date || moment().endOf("day").format("YYYY-MM-DD");
    delete params.end_date;

    params.chartGrouping = params.chart_grouping || "daily";
    delete params.chart_grouping;

    return params;
  }

  deserializeQueryParam(value, urlKey, defaultValueType) {
    if (urlKey === "filters") {
      return JSON.parse(decodeURIComponent(value));
    }

    return super.deserializeQueryParam(value, urlKey, defaultValueType);
  }

  serializeQueryParam(value, urlKey, defaultValueType) {
    if (urlKey === "filters") {
      if (value && Object.keys(value).length > 0) {
        return JSON.stringify(value);
      } else {
        return null;
      }
    }

    return super.serializeQueryParam(value, urlKey, defaultValueType);
  }

  redirect(params) {
    if (
      params.type === "site_traffic" &&
      this.siteSettings.use_legacy_pageviews
    ) {
      this.router.transitionTo("adminReport", "consolidated_page_views", {
        queryParams: {
          ...params,
          type: "consolidated_page_views",
        },
      });
    }
  }

  @action
  onParamsChange(params) {
    const queryParams = {
      type: params.type,
      mode: params.mode,
      start_date: params.startDate
        ? params.startDate.toISOString(true).split("T")[0]
        : null,
      chart_grouping: params.chartGrouping,
      filters: params.filters,
      end_date: params.endDate
        ? params.endDate.toISOString(true).split("T")[0]
        : null,
    };

    this.router.transitionTo("adminReport", { queryParams });
  }
}
