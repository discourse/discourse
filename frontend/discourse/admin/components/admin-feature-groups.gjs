import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import GroupList from "discourse/components/group-list";
import { popupAjaxError } from "discourse/lib/ajax-error";
import discourseDebounce from "discourse/lib/debounce";
import { INPUT_DELAY } from "discourse/lib/environment";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

// Spike: People › Groups › All groups is today's groups list (GroupList, as
// on /admin/groups), loading in the tab; filter and type live in the tab's
// query params.
export default class AdminFeatureGroups extends Component {
  @service store;

  @tracked groups = null;
  @tracked filter = "";
  @tracked type = null;

  #sequence = 0;

  constructor() {
    super(...arguments);
    this.filter = this.args.queryParams?.filter ?? "";
    this.type = this.args.queryParams?.type ?? null;
    this.load();
  }

  async load() {
    const sequence = ++this.#sequence;
    try {
      const groups = await this.store.findAll("group", {
        filter: this.filter,
        type: this.type,
      });
      if (sequence === this.#sequence) {
        this.groups = groups;
      }
    } catch (error) {
      popupAjaxError(error);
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
    discourseDebounce(this, this.#filter, filter, INPUT_DELAY);
  }

  #filter(filter) {
    this.filter = filter;
    this.args.onChangeQueryParams?.({ filter: filter || null });
    this.load();
  }

  <template>
    <DConditionalLoadingSpinner @condition={{if this.groups false true}}>
      <GroupList
        @filter={{this.filter}}
        @groups={{this.groups}}
        @onFilterChanged={{this.onFilterChanged}}
        @onTypeChanged={{this.onTypeChanged}}
        @type={{this.type}}
      />
    </DConditionalLoadingSpinner>
  </template>
}
