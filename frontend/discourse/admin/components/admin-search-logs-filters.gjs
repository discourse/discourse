import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DashboardDateRange from "discourse/admin/components/dashboard/date-range";
import {
  searchLogDates,
  searchLogPeriods,
  searchTypeOptions,
} from "discourse/admin/lib/search-logs";
import DFilterControls from "discourse/ui-kit/d-filter-controls";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";

const DATE_FORMAT = "YYYY-MM-DD";

// The dates and the search type of the search logs list and of a term's page.
export default class AdminSearchLogsFilters extends Component {
  @service siteSettings;

  get dates() {
    return searchLogDates(this.args);
  }

  get typeOptions() {
    return searchTypeOptions(this.siteSettings, {
      clickThrough: this.args.clickThrough,
    });
  }

  @action
  selectPeriod(period) {
    this.args.onChangeDates({ period, startDate: null, endDate: null });
  }

  @action
  selectDates(from, to) {
    this.args.onChangeDates({
      period: this.args.period,
      startDate: moment(from).format(DATE_FORMAT),
      endDate: moment(to).format(DATE_FORMAT),
    });
  }

  <template>
    <DPageSubheader @mobile="buttons">
      <:actions as |actions|>
        <actions.Wrapped>
          <DashboardDateRange
            @compact={{true}}
            @endDate={{this.dates.to}}
            @period={{this.dates.period}}
            @presets={{(searchLogPeriods)}}
            @setCustomDateRange={{this.selectDates}}
            @setPeriod={{this.selectPeriod}}
            @startDate={{this.dates.from}}
          />
        </actions.Wrapped>
      </:actions>
    </DPageSubheader>

    <div class="search-logs-filters">
      <DFilterControls
        @dropdownOptions={{this.typeOptions}}
        @dropdownValue={{@searchType}}
        @onDropdownChange={{@onChangeSearchType}}
        @showNoResults={{false}}
        @showTextFilter={{false}}
      />
    </div>
  </template>
}
