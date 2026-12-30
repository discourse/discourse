import { tracked } from "@glimmer/tracking";
import Controller, { inject as controller } from "@ember/controller";
import { action } from "@ember/object";
import { cancel } from "@ember/runloop";
import { service } from "@ember/service";
import { popupAjaxError } from "discourse/lib/ajax-error";
import discourseDebounce from "discourse/lib/debounce";
import { INPUT_DELAY } from "discourse/lib/environment";
import { i18n } from "discourse-i18n";

export default class GroupManageLogsController extends Controller {
  // eslint-disable-next-line discourse/no-unused-services
  @service siteSettings; // used in the route template

  @controller group;

  @tracked filters = {};
  @tracked loading = false;

  #offset = 0;
  #searchDebounce;

  get actionOptions() {
    return [
      { value: "all", label: i18n("groups.manage.logs.all_actions") },
      ...this.model.actions.map((value) => ({
        value,
        label: i18n(`group_histories.actions.${value}`),
      })),
    ];
  }

  get additionalFiltersActive() {
    const { acting_user, target_user, from, to } = this.filters;
    return Boolean(acting_user || target_user || from || to);
  }

  get showEmptyState() {
    return (
      !this.loading &&
      !this.model.logs.length &&
      !Object.values(this.filters).some(Boolean)
    );
  }

  reset() {
    cancel(this.#searchDebounce);
    this.filters = {};
    this.loading = false;
    this.#offset = 0;
  }

  @action
  changeAction(value) {
    this.#refresh({ action: value === "all" ? undefined : value });
  }

  @action
  changeDateRange({ from, to }) {
    if (
      from?.valueOf() !== this.filters.from?.valueOf() ||
      to?.valueOf() !== this.filters.to?.valueOf()
    ) {
      this.#refresh({ from, to });
    }
  }

  @action
  changeSubject(event) {
    this.filters = {
      ...this.filters,
      subject_contains: event.target.value,
    };
    this.loading = true;
    this.#searchDebounce = discourseDebounce(this, this.#load, 0, INPUT_DELAY);
  }

  @action
  changeUser(key, [username]) {
    this.#refresh({ [key]: username });
  }

  @action
  resetFilters() {
    this.reset();
    return this.#load(0);
  }

  @action
  loadMore() {
    if (!this.loading && !this.model.all_loaded) {
      return this.#load(this.#offset + 1);
    }
  }

  #refresh(changes) {
    cancel(this.#searchDebounce);
    this.filters = { ...this.filters, ...changes };
    return this.#load(0);
  }

  async #load(offset) {
    this.loading = true;
    const filters = this.filters;
    const { from, to, ...params } = filters;
    if (params.subject_contains) {
      params.subject_contains = params.subject_contains.trim();
    }
    if (from) {
      params.start_date = from.toISOString();
    }
    if (to) {
      params.end_date = to.clone().add(1, "day").toISOString();
    }

    try {
      const result = await this.group.model.findLogs(offset, params);
      if (filters !== this.filters) {
        return;
      }

      if (offset) {
        result.logs = this.model.logs.concat(result.logs);
      }
      this.#offset = offset;
      this.model = result;
    } catch (error) {
      if (filters === this.filters) {
        if (!offset) {
          this.model = { ...this.model, logs: [], all_loaded: true };
        }
        popupAjaxError(error);
      }
    } finally {
      if (filters === this.filters) {
        this.loading = false;
      }
    }
  }
}
