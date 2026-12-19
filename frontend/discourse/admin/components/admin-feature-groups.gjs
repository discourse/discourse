import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import GroupList from "discourse/components/group-list";
import { popupAjaxError } from "discourse/lib/ajax-error";
import discourseDebounce from "discourse/lib/debounce";
import { INPUT_DELAY } from "discourse/lib/environment";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

// Spike: People › Groups › All groups is the groups list (GroupList),
// loading in the tab; filter and type live in the tab's query params, and
// order, asc and username from the URL are passed on.
export default class AdminFeatureGroups extends Component {
  @service currentUser;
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
      const { order, asc, username } = this.args.queryParams ?? {};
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
    <DPageSubheader @titleLabel={{i18n "admin.groups.title"}}>
      <:actions as |actions|>
        {{#if this.currentUser.can_create_group}}
          <actions.Primary
            class="groups-header-new"
            @icon="plus"
            @label="admin.groups.new.title"
            @route="groups.new"
          />
        {{/if}}
      </:actions>
    </DPageSubheader>
    <DConditionalLoadingSpinner @condition={{eq this.groups null}}>
      <GroupList
        @filter={{this.filter}}
        @groups={{this.groups}}
        @hideNew={{true}}
        @onFilterChanged={{this.onFilterChanged}}
        @onTypeChanged={{this.onTypeChanged}}
        @type={{this.type}}
      />
    </DConditionalLoadingSpinner>
  </template>
}
