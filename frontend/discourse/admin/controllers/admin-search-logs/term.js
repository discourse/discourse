import Controller from "@ember/controller";
import { action } from "@ember/object";
import {
  DEFAULT_PERIOD,
  DEFAULT_SEARCH_TYPE,
} from "discourse/admin/lib/search-logs";

export default class AdminSearchLogsTermController extends Controller {
  loading = false;

  /** @type {string | null} */
  term = null;
  period = DEFAULT_PERIOD;

  /** @type {string | null} */
  startDate = null;

  /** @type {string | null} */
  endDate = null;
  searchType = DEFAULT_SEARCH_TYPE;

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
