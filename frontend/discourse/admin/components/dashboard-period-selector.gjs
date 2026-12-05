import Component from "@glimmer/component";
import { hash } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import PeriodChooser from "discourse/select-kit/components/period-chooser";
import DButton from "discourse/ui-kit/d-button";
import DSelectPeriod from "discourse/ui-kit/select/recipes/periods/d-select-period";
import { i18n } from "discourse-i18n";
import CustomDateRangeModal from "../components/modal/custom-date-range.gjs";

export default class DashboardPeriodSelector extends Component {
  @service modal;
  @service siteSettings;

  availablePeriods = ["yearly", "quarterly", "monthly", "weekly"];

  @action
  openCustomDateRangeModal() {
    this.modal.show(CustomDateRangeModal, {
      model: {
        startDate: this.args.startDate,
        endDate: this.args.endDate,
        setCustomDateRange: this.args.setCustomDateRange,
      },
    });
  }

  <template>
    <div>
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if this.siteSettings.enable_new_select_controls}}
        <DSelectPeriod
          @endDate={{@endDate}}
          @onChange={{@setPeriod}}
          @onCustomRange={{@setCustomDateRange}}
          @periods={{this.availablePeriods}}
          @startDate={{@startDate}}
          @texts={{hash
            customRangeTitle=(i18n "admin.dashboard.reports.dates")
          }}
          @value={{@period}}
        />
      {{else}}
        <PeriodChooser
          @action={{@setPeriod}}
          @content={{this.availablePeriods}}
          @endDate={{@endDate}}
          @fullDay={{false}}
          @period={{@period}}
          @startDate={{@startDate}}
        />
        <DButton
          class="btn-default custom-date-range-button"
          @action={{this.openCustomDateRangeModal}}
          @icon="gear"
          @title="admin.dashboard.custom_date_range"
        />
      {{/if}}
    </div>
  </template>
}
