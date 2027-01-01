import Controller from "@ember/controller";
import { action } from "@ember/object";
import { service } from "@ember/service";
import {
  DEFAULT_PERIOD,
  DEFAULT_SEARCH_TYPE,
} from "discourse/admin/lib/search-logs";
import { i18n } from "discourse-i18n";

export default class AdminSearchLogsTermController extends Controller {
  @service siteSettings;

  loading = false;

  /** @type {string | null} */
  term = null;
  period = DEFAULT_PERIOD;

  /** @type {string | null} */
  startDate = null;

  /** @type {string | null} */
  endDate = null;
  searchType = DEFAULT_SEARCH_TYPE;

  get searchTypeOptions() {
    return [
      {
        id: "all",
        name: i18n("admin.logs.search_logs.types.all_search_types"),
      },
      {
        id: "non_staff_only",
        name: i18n("admin.logs.search_logs.types.non_staff_only"),
      },
      ...(this.siteSettings.improved_crawler_detection
        ? [
            {
              id: "human_only",
              name: i18n("admin.logs.search_logs.types.human_only"),
            },
          ]
        : []),
      { id: "header", name: i18n("admin.logs.search_logs.types.header") },
      {
        id: "full_page",
        name: i18n("admin.logs.search_logs.types.full_page"),
      },
      {
        id: "click_through_only",
        name: i18n("admin.logs.search_logs.types.click_through_only"),
      },
    ];
  }

  get chartConfig() {
    return {
      type: "bar",
      data: {
        labels: this.model.data.map((r) => r.x),
        datasets: [
          {
            data: this.model.data.map((r) => r.y),
            label: this.model.title,
            backgroundColor: "rgba(200,220,240,1)",
            borderColor: "#08C",
          },
        ],
      },
      options: {
        responsive: true,
        plugins: {
          tooltip: {
            callbacks: {
              title: (context) =>
                moment(context[0].label, "YYYY-MM-DD").format("LL"),
            },
          },
        },
        scales: {
          y: {
            display: true,
            ticks: {
              stepSize: 1,
            },
          },
        },
      },
    };
  }

  @action
  changeDates({ period, startDate, endDate }) {
    this.setProperties({ period, startDate, endDate });
  }

  @action
  changeSearchType(searchType) {
    this.set("searchType", searchType);
  }
}
