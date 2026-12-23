import EmberObject, { action, computed } from "@ember/object";
import { scheduleOnce } from "@ember/runloop";
import { service } from "@ember/service";
import AdminStaffActionLogComponent from "discourse/admin/components/modal/staff-action-log-change";
import StaffActionLogDetailsModal from "discourse/admin/components/modal/staff-action-log-details";
import { exportEntity } from "discourse/lib/export-csv";
import { outputExportResult } from "discourse/lib/export-result";
import { i18n } from "discourse-i18n";

// Staff action logs with their filters and date range. Shared by today's
// staff action logs page (whose controller mirrors the filters in the URL
// through `onFiltersChange`) and the Logs & screening feature tab.
export default class StaffActionLogsState extends EmberObject {
  @service modal;
  // eslint-disable-next-line discourse/no-unused-services -- the list picks its select with it
  @service siteSettings;
  @service store;

  /** @type {((filters: object) => void) | null} */
  onFiltersChange = null;

  /** @type {((range: { from?: moment.Moment, to?: moment.Moment }) => void) | null} */
  onDateRangeChange = null;

  /** @type {import("discourse/models/result-set").default | (import("@ember/object").default & { loadingMore: boolean }) | null} */
  model = null;

  /** @type {import("@ember/object").default & { action_name?: string, action_id?: number, custom_type?: string, acting_user?: string, target_user?: string, subject?: string } | null} */
  filters = null;

  /** @type {{ id: string, action_id: number, name: string, name_raw: string }[] | null} */
  userHistoryActions = null;

  /** @type {moment.Moment | null} */
  startDate = null;

  /** @type {moment.Moment | null} */
  endDate = null;

  @computed("filters.{action_name,acting_user,target_user,subject}")
  get activeFilters() {
    const filters = this.filters;
    return [
      {
        key: "action_name",
        label: "admin.logs.action",
        value:
          filters?.action_name &&
          i18n(`admin.logs.staff_actions.actions.${filters.action_name}`),
      },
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

  /** @returns {boolean | null} */
  @computed("filters")
  get filtersExists() {
    return this.filters && Object.keys(this.filters).length > 0;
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
  filterActionIdChanged(filterActionId) {
    if (filterActionId) {
      this.changeFilters({
        action_name: filterActionId,
        action_id: this.userHistoryActions.find(
          (value) => value.id === filterActionId
        ).action_id,
      });
    }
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

  _refresh() {
    this.store
      .findAll("staff-action-log", {
        ...this.filters,
        start_date: this.startDate?.toISOString(),
        end_date: this.endDate?.toISOString(),
      })
      .then((result) => {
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
