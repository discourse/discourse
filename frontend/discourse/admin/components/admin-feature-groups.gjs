import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import GroupList from "discourse/components/group-list";
import { popupAjaxError } from "discourse/lib/ajax-error";
import discourseDebounce from "discourse/lib/debounce";
import { INPUT_DELAY } from "discourse/lib/environment";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

/**
 * Groups › All groups in its feature tab: today's groups list, with today's
 * `filter` and `type` in the tab's URL, and `order`, `asc` and `username`
 * from the URL passed on as today's route does.
 */
export default class AdminFeatureGroups extends Component {
  @service store;

  @tracked groups = null;
  @tracked loading = true;
  @tracked filter = this.args.queryParams?.filter ?? "";
  @tracked type = this.args.queryParams?.type ?? null;

  #sequence = 0;

  constructor() {
    super(...arguments);
    this.load();
  }

  async load() {
    const sequence = ++this.#sequence;
    const { order, asc, username } = this.args.queryParams ?? {};
    try {
      const groups = await this.store.findAll("group", {
        filter: this.filter,
        type: this.type,
        ...(order && { order }),
        ...(asc && { asc }),
        ...(username && { username }),
      });
      if (sequence === this.#sequence) {
        this.groups = groups;
      }
    } catch (error) {
      popupAjaxError(error);
    } finally {
      if (sequence === this.#sequence) {
        this.loading = false;
      }
    }
  }

  @action
  onTypeChanged(type) {
    this.type = type;
    this.args.onChangeQueryParams?.({ type });
    this.load();
  }

  @action
  onFilterChanged(filter) {
    discourseDebounce(this, this.#changeFilter, filter, INPUT_DELAY);
  }

  #changeFilter(filter) {
    this.filter = filter;
    this.args.onChangeQueryParams?.({ filter: filter || null });
    this.load();
  }

  <template>
    <DConditionalLoadingSpinner @condition={{this.loading}}>
      {{#if this.groups}}
        <GroupList
          @filter={{this.filter}}
          @groups={{this.groups}}
          @onFilterChanged={{this.onFilterChanged}}
          @onTypeChanged={{this.onTypeChanged}}
          @type={{this.type}}
        />
      {{/if}}
    </DConditionalLoadingSpinner>
  </template>
}
