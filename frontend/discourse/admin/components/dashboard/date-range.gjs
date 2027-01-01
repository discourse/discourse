import Component from "@glimmer/component";
import { action } from "@ember/object";
import DashboardDateRangePicker from "discourse/admin/components/dashboard/date-range-picker";
import {
  ALL_PRESETS,
  DEFAULT_PERIOD,
  formatRange,
  PERIOD_CUSTOM,
  PRESET_LABEL_KEYS,
} from "discourse/admin/lib/dashboard-date-range";
import DMenu from "discourse/float-kit/components/d-menu";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";

// A button with the date range, opening its presets and a calendar. `@presets`
// ({ id, label }) replaces the dashboard's own.
export default class DashboardDateRange extends Component {
  get triggerLabel() {
    const { period, startDate, endDate } = this.args;
    const preset = this.presets.find(({ id }) => id === period);
    if (preset) {
      return preset.label;
    }
    if (period === PERIOD_CUSTOM && startDate && endDate) {
      return formatRange(startDate, endDate);
    }
    return i18n(PRESET_LABEL_KEYS[DEFAULT_PERIOD]);
  }

  get presets() {
    return (
      this.args.presets ??
      ALL_PRESETS.map((id) => ({ id, label: i18n(PRESET_LABEL_KEYS[id]) }))
    );
  }

  get activePreset() {
    const { period } = this.args;
    return this.presets.some(({ id }) => id === period) ? period : null;
  }

  @action
  handleApply(close, { preset, from, to }) {
    if (preset) {
      this.args.setPeriod?.(preset);
    } else {
      this.args.setCustomDateRange?.(from, to);
    }
    close();
  }

  <template>
    <DMenu
      @contentClass="db-date-range__popover"
      @icon="calendar-days"
      @identifier="db-date-range-menu"
      @label={{this.triggerLabel}}
      @maxWidth={{800}}
      @modalForMobile={{true}}
      @placement="bottom-end"
      @triggerClass={{dConcatClass
        "btn-default db-date-range__trigger"
        (if @compact "btn-small")
      }}
    >
      <:content as |args|>
        <DashboardDateRangePicker
          @activePreset={{this.activePreset}}
          @from={{@startDate}}
          @onApply={{fn this.handleApply args.close}}
          @onCancel={{args.close}}
          @presets={{this.presets}}
          @presetsArePartial={{if @presets true}}
          @to={{@endDate}}
        />
      </:content>
    </DMenu>
  </template>
}
