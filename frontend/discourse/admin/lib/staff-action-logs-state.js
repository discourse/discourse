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
  @service store;

  /** @type {((filters: object) => void) | null} */
  onFiltersChange = null;

  /** @type {string | null} */
  filterActionId = null;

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

  @computed("model")
  get initialModelLoading() {
    return !this.model?.content;
  }

  @computed("filters.action_name")
  get actionFilter() {
    return this.filters?.action_name
      ? i18n("admin.logs.staff_actions.actions." + this.filters?.action_name)
      : null;
  }

  /** @returns {boolean | null} */
  @computed("filters")
  get filtersExists() {
    return this.filters && Object.keys(this.filters).length > 0;
  }

  scheduleRefresh() {
    scheduleOnce("afterRender", this, this._refresh);
  }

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
  clearFilter(key, event) {
    event?.preventDefault();
    if (key === "actionFilter") {
      this.set("filterActionId", null);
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
  clearAllFilters(event) {
    event?.preventDefault();
    this.set("filterActionId", null);
    this.resetFilters();
  }

  @action
  filterByAction(logItem, event) {
    event?.preventDefault();
    this.changeFilters({
      action_name: logItem.get("action_name"),
      action_id: logItem.get("action"),
      custom_type: logItem.get("custom_type"),
    });
  }

  @action
  filterByStaffUser(acting_user, event) {
    event?.preventDefault();
    this.changeFilters({ acting_user: acting_user.username });
  }

  @action
  filterByTargetUser(target_user, event) {
    event?.preventDefault();
    this.changeFilters({ target_user: target_user.username });
  }

  @action
  filterBySubject(subject, event) {
    event?.preventDefault();
    this.changeFilters({ subject });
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
  loadMore() {
    if (!this.initialModelLoading) {
      this.model.loadMore();
    }
  }

  @action
  showDetailsModal(model, event) {
    event?.preventDefault();
    this.modal.show(StaffActionLogDetailsModal, {
      model: { staffActionLog: model },
    });
  }

  @action
  showHtmlSafeContext(model) {
    if (model.action_name === "upcoming_change_toggled") {
      return true;
    }

    return false;
  }

  @action
  showCustomDetailsModal(model, event) {
    event?.preventDefault();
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
