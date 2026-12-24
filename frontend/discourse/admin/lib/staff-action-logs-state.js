import EmberObject, { action, computed } from "@ember/object";
import { cancel, scheduleOnce } from "@ember/runloop";
import { service } from "@ember/service";
import AdminStaffActionLogComponent from "discourse/admin/components/modal/staff-action-log-change";
import StaffActionLogDetailsModal from "discourse/admin/components/modal/staff-action-log-details";
import {
  ALL_PRESETS,
  calculatePresetStartDate,
  PERIOD_CUSTOM,
  PRESET_LABEL_KEYS,
} from "discourse/admin/lib/dashboard-date-range";
import discourseDebounce from "discourse/lib/debounce";
import { INPUT_DELAY } from "discourse/lib/environment";
import { exportEntity } from "discourse/lib/export-csv";
import { outputExportResult } from "discourse/lib/export-result";
import { i18n } from "discourse-i18n";

const ALL_ACTIONS = "all";
const ALL_TIME = "all";

// Staff action logs with their filters and date range. Shared by today's
// staff action logs page (whose controller mirrors the filters in the URL
// through `onFiltersChange`) and the Logs & screening feature tab.
export default class StaffActionLogsState extends EmberObject {
  @service currentUser;
  @service modal;
  @service store;

  /** @type {((filters: object) => void) | null} */
  onFiltersChange = null;

  /** @type {((range: { from?: moment.Moment, to?: moment.Moment }) => void) | null} */
  onDateRangeChange = null;

  /** @type {import("discourse/models/result-set").default | (import("@ember/object").default & { loadingMore: boolean }) | null} */
  model = null;

  /** @type {import("@ember/object").default & { action_name?: string, action_id?: number, custom_type?: string, acting_user?: string, target_user?: string, subject?: string, search?: string } | null} */
  filters = null;

  /** What the search starts with. @type {string | undefined} */
  initialSearch;

  /** The typed search, in `filters` once it applies. @type {string | undefined} */
  search;

  /** @type {{ id: string, action_id: number, name: string, name_raw: string }[] | null} */
  userHistoryActions = null;

  /** @type {moment.Moment | null} */
  startDate = null;

  /** @type {moment.Moment | null} */
  endDate = null;

  @computed("filters.action_name")
  get actionValue() {
    return this.filters?.action_name ?? ALL_ACTIONS;
  }

  @computed("userHistoryActions", "actionValue")
  get actionOptions() {
    const actions = (this.userHistoryActions ?? []).map(({ id, name }) => ({
      value: id,
      label: name,
    }));
    const value = this.actionValue;
    if (
      value !== ALL_ACTIONS &&
      !actions.some((option) => option.value === value)
    ) {
      actions.unshift({
        value,
        label: i18n(`admin.logs.staff_actions.actions.${value}`),
      });
    }
    return [
      {
        value: ALL_ACTIONS,
        label: i18n("admin.logs.staff_actions.all_actions"),
      },
      ...actions,
    ];
  }

  // The filters set from a row, next to the action's.
  @computed("filters.{acting_user,target_user,subject}")
  get rowFilters() {
    const filters = this.filters;
    return [
      {
        key: "acting_user",
        label: "admin.logs.staff_actions.staff_user",
        value: filters?.acting_user,
      },
      {
        key: "target_user",
        label: "admin.logs.staff_actions.target_user",
        value: filters?.target_user,
      },
      {
        key: "subject",
        label: "admin.logs.staff_actions.subject",
        value: filters?.subject,
      },
    ].filter((filter) => filter.value);
  }

  // Moderators' searches don't cover the details: some are hidden from them.
  get searchPlaceholder() {
    return i18n(
      this.currentUser.admin
        ? "admin.logs.staff_actions.search_placeholder"
        : "admin.logs.staff_actions.search_placeholder_moderator"
    );
  }

  get periodPresets() {
    return [
      { id: ALL_TIME, label: i18n("filters.top.all.title") },
      ...ALL_PRESETS.map((id) => ({ id, label: i18n(PRESET_LABEL_KEYS[id]) })),
    ];
  }

  @computed("startDate", "endDate")
  get period() {
    if (!this.startDate && !this.endDate) {
      return ALL_TIME;
    }
    const preset =
      !this.endDate &&
      ALL_PRESETS.find((id) =>
        this.startDate.isSame(calculatePresetStartDate(id))
      );
    return preset || PERIOD_CUSTOM;
  }

  /** The dates the calendar marks, none for all time. */
  @computed("startDate", "endDate")
  get shownDates() {
    if (!this.startDate && !this.endDate) {
      return {};
    }
    return {
      from: this.startDate?.toDate() ?? new Date(0),
      to: this.endDate?.toDate() ?? new Date(),
    };
  }

  scheduleRefresh() {
    scheduleOnce("afterRender", this, this._refresh);
  }

  @action
  resetFilters() {
    this.setProperties({
      model: EmberObject.create({ loadingMore: true }),
      filters: EmberObject.create(),
    });
    this.scheduleRefresh();
  }

  changeFilters(props) {
    this.set("model", EmberObject.create({ loadingMore: true }));

    if (!this.filters) {
      this.set("filters", EmberObject.create());
    }

    Object.keys(props).forEach((key) => {
      if (props[key] === undefined || props[key] === null) {
        this.filters.set(key, undefined);
        delete this.filters[key];
      } else {
        this.filters.set(key, props[key]);
      }
    });

    if (this.onFiltersChange) {
      this.onFiltersChange(this.filters);
    } else {
      // Today's page gets new filters back from the URL; without one, the
      // mutated filters need a change notification.
      this.notifyPropertyChange("filters");
    }
    this.scheduleRefresh();
  }

  @action
  selectAction(value) {
    if (value === ALL_ACTIONS) {
      this.clearFilter("action_name");
      return;
    }
    this.changeFilters({
      action_name: value,
      action_id: this.userHistoryActions.find(({ id }) => id === value)
        ?.action_id,
      custom_type: null,
    });
  }

  @action
  changeSearch(event) {
    this.search = event.target.value.trim();
    this._searchDebounce = discourseDebounce(
      this,
      this.applySearch,
      INPUT_DELAY
    );
  }

  applySearch() {
    if (this.search !== (this.filters?.search ?? "")) {
      this.changeFilters({ search: this.search || null });
    }
  }

  cancelSearch() {
    cancel(this._searchDebounce);
  }

  @action
  clearFilters() {
    this.cancelSearch();
    this.changeFilters(
      Object.fromEntries(Object.keys(this.filters).map((key) => [key, null]))
    );
  }

  @action
  clearFilter(key) {
    if (key === "action_name") {
      this.changeFilters({
        action_name: null,
        action_id: null,
        custom_type: null,
      });
    } else {
      this.changeFilters({ [key]: null });
    }
  }

  @action
  filterBy(key, value) {
    this.changeFilters({ [key]: value });
  }

  @action
  filterByAction(logItem) {
    this.changeFilters({
      action_name: logItem.action_name,
      action_id: logItem.action,
      custom_type: logItem.custom_type,
    });
  }

  @action
  exportStaffActionLogs() {
    exportEntity("staff_action", {
      ...this.filters,
      start_date: this.startDate?.toISOString(),
      end_date: this.endDate?.toISOString(),
    }).then(outputExportResult);
  }

  @action
  showDetailsModal(model) {
    this.modal.show(StaffActionLogDetailsModal, {
      model: { staffActionLog: model },
    });
  }

  @action
  showCustomDetailsModal(model) {
    this.modal.show(AdminStaffActionLogComponent, {
      model: { staffActionLog: model },
    });
  }

  /**
   * @arg {moment.Moment} from
   * @arg {moment.Moment} to
   */
  @action
  onChangeDateRange({ from, to }) {
    this.set("startDate", from);
    this.set("endDate", to);
    this.onDateRangeChange?.({ from, to });
    this.set("model", EmberObject.create({ loadingMore: true }));
    this.scheduleRefresh();
  }

  @action
  selectPeriod(period) {
    this.onChangeDateRange({
      from:
        period === ALL_TIME ? null : moment(calculatePresetStartDate(period)),
      to: null,
    });
  }

  @action
  selectDates(from, to) {
    this.onChangeDateRange({
      from: moment(from).startOf("day"),
      to: moment(to).endOf("day"),
    });
  }

  _refresh() {
    const request = (this._lastRequest = {});
    this.store
      .findAll("staff-action-log", {
        ...this.filters,
        start_date: this.startDate?.toISOString(),
        end_date: this.endDate?.toISOString(),
      })
      .then((result) => {
        // A slower, earlier search would replace the latest one's results.
        if (request !== this._lastRequest) {
          return;
        }
        this.set("model", result);

        if (!this.userHistoryActions) {
          this.set(
            "userHistoryActions",
            result.extras.user_history_actions
              .map((historyAction) => ({
                id: historyAction.id,
                action_id: historyAction.action_id,
                name: i18n(
                  "admin.logs.staff_actions.actions." + historyAction.id
                ),
                name_raw: historyAction.id,
              }))
              .sort((a, b) => a.name.localeCompare(b.name))
          );
        }
      });
  }
}
