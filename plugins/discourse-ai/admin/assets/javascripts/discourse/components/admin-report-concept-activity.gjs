import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";
import AiConceptsActivityMap from "./ai-concepts-activity-map.gjs";

export const DASHBOARD_SOURCE = "ai_concept_activity";
const PRESET_KEYS = ["category", "group", "include_subcategories", "metric"];
// The report's default group: all logged-in users (no group filter).
const LOGGED_IN_GROUP_ID = 5;

// Mirrors ActivityDashboardProvider.identifier_for: only filters that are set,
// sorted, with the default metric left out.
export function dashboardIdentifier(filters) {
  const preset = new URLSearchParams();
  PRESET_KEYS.forEach((key) => {
    const value = filters[key];
    if (
      value === null ||
      value === undefined ||
      value === "" ||
      value === false ||
      (key === "group" && Number(value) === LOGGED_IN_GROUP_ID) ||
      (key === "metric" && value === "views")
    ) {
      return;
    }
    preset.append(key, String(value));
  });
  return preset.toString() || "default";
}

export default class AdminReportConceptActivity extends Component {
  @service toasts;

  get filterParams() {
    return {
      start_date: this.args.model.start_date,
      end_date: this.args.model.end_date,
      category: this.filterValue("category"),
      include_subcategories: this.filterValue("include_subcategories"),
      group: this.filterValue("group"),
    };
  }

  get metric() {
    return this.args.model.data?.metric || "views";
  }

  filterValue(id) {
    return this.args.model.available_filters?.find((f) => f.id === id)?.default;
  }

  @action
  async addToDashboard() {
    try {
      await ajax("/admin/dashboard/reports/mount", {
        type: "POST",
        data: {
          source: DASHBOARD_SOURCE,
          identifier: dashboardIdentifier({
            ...this.filterParams,
            metric: this.metric,
          }),
        },
      });
      this.toasts.success({
        duration: "short",
        data: {
          message: i18n("discourse_ai.concepts.activity.added_to_dashboard"),
        },
      });
    } catch (e) {
      popupAjaxError(e);
    }
  }

  <template>
    <div class="admin-report-concept-activity">
      <AiConceptsActivityMap
        @data={{@model.data}}
        @filterParams={{this.filterParams}}
        @metric={{this.metric}}
      >
        <:toolbarActions>
          <DButton
            class="btn-default btn-small"
            @action={{this.addToDashboard}}
            @icon="plus"
            @label="discourse_ai.concepts.activity.add_to_dashboard"
            @title="discourse_ai.concepts.activity.add_to_dashboard_title"
          />
        </:toolbarActions>
      </AiConceptsActivityMap>
    </div>
  </template>
}
