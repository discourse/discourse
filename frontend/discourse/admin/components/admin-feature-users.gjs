import Component from "@glimmer/component";
import { action } from "@ember/object";
import { next } from "@ember/runloop";
import { service } from "@ember/service";
import AdminUsersList from "discourse/admin/components/admin-users-list";
import { i18n } from "discourse-i18n";

const LISTS = [
  "active",
  "new",
  "staff",
  "suspended",
  "silenced",
  "staged",
  "bots",
];

// Spike: Users › All users is today's users list, in the tab. The
// list, filters and sorting come from the tab's query params.
export default class AdminFeatureUsers extends Component {
  @service adminUsersList;

  lists = LISTS.map((value) => ({
    value,
    label: i18n(`admin.users.nav.${value}`),
  }));

  #listChanged = false;

  get query() {
    return this.args.queryParams?.list ?? "active";
  }

  // Today's /admin/users/list?username= links filter the list too.
  get filter() {
    const { filter, username } = this.args.queryParams ?? {};
    return filter || username || undefined;
  }

  @action
  selectList(value) {
    this.#listChanged = true;
    // Like today's list tabs, another list starts unfiltered and unsorted.
    this.args.onChangeQueryParams({
      list: value === "active" ? null : value,
      filter: null,
      username: null,
      order: null,
      asc: null,
      account_type: null,
      activation: null,
    });
  }

  @action
  setShowEmails(value) {
    this.adminUsersList.showEmails = value;
  }

  // Another list renders anew, so its dropdown takes the focus back.
  @action
  restoreFocus(element) {
    if (this.#listChanged) {
      this.#listChanged = false;
      // Once the select has closed.
      next(() =>
        element.querySelector("select, .d-select, [tabindex='0']")?.focus()
      );
    }
  }

  <template>
    <div class="admin-feature-users">
      {{#each (array this.query) key="@identity" as |query|}}
        <AdminUsersList
          @accountType={{@queryParams.account_type}}
          @activation={{@queryParams.activation}}
          @asc={{@queryParams.asc}}
          @filter={{this.filter}}
          @lists={{this.lists}}
          @onInsertLists={{this.restoreFocus}}
          @onSelectList={{this.selectList}}
          @onToggleEmails={{this.setShowEmails}}
          @order={{@queryParams.order}}
          @query={{query}}
          @showEmails={{this.adminUsersList.showEmails}}
        />
      {{/each}}
    </div>
  </template>
}
