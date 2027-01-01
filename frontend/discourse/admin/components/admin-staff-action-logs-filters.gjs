import DashboardDateRange from "discourse/admin/components/dashboard/date-range";
import DButton from "discourse/ui-kit/d-button";
import DFilterControls from "discourse/ui-kit/d-filter-controls";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

// The Staff actions tab's search, filters and dates. `@state` is a
// StaffActionLogsState.
const AdminStaffActionLogsFilters = <template>
  <DPageSubheader @mobile="buttons">
    <:actions as |actions|>
      <actions.Default
        class="export-staff-action-logs"
        @action={{@state.exportStaffActionLogs}}
        @icon="download"
        @label="admin.export_csv.button_text"
      />
      <actions.Wrapped>
        <DashboardDateRange
          @compact={{true}}
          @endDate={{@state.shownDates.to}}
          @period={{@state.period}}
          @presets={{@state.periodPresets}}
          @setCustomDateRange={{@state.selectDates}}
          @setPeriod={{@state.selectPeriod}}
          @startDate={{@state.shownDates.from}}
        />
      </actions.Wrapped>
    </:actions>
  </DPageSubheader>
  <DFilterControls
    @additionalFiltersActive={{gt @state.rowFilters.length 0}}
    @dropdownOptions={{@state.actionOptions}}
    @dropdownValue={{@state.actionValue}}
    @dropdownVariant="typeahead"
    @initialTextFilter={{@state.initialSearch}}
    @inputPlaceholder={{@state.searchPlaceholder}}
    @onDropdownFilterChange={{@state.selectAction}}
    @onResetFilters={{@state.clearFilters}}
    @onTextFilterChange={{@state.changeSearch}}
    @showNoResults={{false}}
  >
    <:aboveContent>
      {{#if @state.rowFilters.length}}
        <div class="staff-action-logs-row-filters">
          {{#each @state.rowFilters as |filter|}}
            <DButton
              class="btn-default staff-action-logs-row-filters__filter"
              @action={{fn @state.clearFilter filter.key}}
              @suffixIcon="xmark"
              @translatedLabel={{i18n
                "admin.logs.staff_actions.active_filter"
                label=(i18n filter.label)
                value=filter.value
              }}
              @translatedTitle={{filter.value}}
            />
          {{/each}}
        </div>
      {{/if}}
    </:aboveContent>
  </DFilterControls>
</template>;

export default AdminStaffActionLogsFilters;
