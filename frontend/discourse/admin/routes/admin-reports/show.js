import { action } from "@ember/object";
import { service } from "@ember/service";
import { BACK_TO_DASHBOARD } from "discourse/admin/controllers/admin-reports/show";
import { findAdminIaItem } from "discourse/admin/lib/admin-ia-registry";
import DiscourseRoute from "discourse/routes/discourse";

const DASHBOARD_ROUTES = ["admin.dashboard", "adminDashboard"];

// The dashboard a report was opened from, if any: today's page or the
// feature tab showing it.
function backToDashboard(from) {
  const query = from?.queryParams;
  if (DASHBOARD_ROUTES.includes(from?.name)) {
    return { route: from.name, query, label: BACK_TO_DASHBOARD };
  }
  if (from?.name !== "adminFeatures.item.tab") {
    return;
  }
  const { section_id, item_id } = from.parent?.params ?? {};
  const tab = findAdminIaItem(section_id, item_id)?.tabs.find(
    ({ id }) => id === from.params.tab_id
  );
  if (DASHBOARD_ROUTES.includes(tab?.route)) {
    return {
      route: from.name,
      models: [section_id, item_id, tab.id],
      query,
      label: BACK_TO_DASHBOARD,
    };
  }
}

export default class AdminReportsShowRoute extends DiscourseRoute {
  @service router;

  queryParams = {
    start_date: { refreshModel: true },
    end_date: { refreshModel: true },
    filters: { refreshModel: true },
    chart_grouping: { refreshModel: true },
    mode: { refreshModel: true },
  };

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
      this.router.transitionTo(this.routeName, "consolidated_page_views", {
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

    this.router.transitionTo(this.routeName, { queryParams });
  }
}
