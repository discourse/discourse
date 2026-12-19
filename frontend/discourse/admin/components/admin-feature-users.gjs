import Component from "@glimmer/component";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import { service } from "@ember/service";
import AdminUsersList from "discourse/admin/components/admin-users-list";
import UsersList from "discourse/admin/lib/users-list";
import { exportEntity } from "discourse/lib/export-csv";
import { outputExportResult } from "discourse/lib/export-result";
import DButton from "discourse/ui-kit/d-button";
import DNativeSelect from "discourse/ui-kit/d-native-select";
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

// Lists today's pages also show, only linked to (e.g. a trust level's users
// from the TL3 requirements page). The tab offers one while it's open.
const OTHER_LISTS = [
  "pending",
  "newuser",
  "basic",
  "member",
  "regular",
  "leader",
  "admins",
  "moderators",
];

// One list, from the tab's query params when it opens.
class UsersListInTab extends Component {
  usersList = new UsersList(getOwner(this), {
    onChangeQueryParams: this.args.onChangeQueryParams,
  });

  constructor() {
    super(...arguments);
    this.usersList.setup(this.args.list, this.args.queryParams);
  }

  <template><AdminUsersList @state={{this.usersList}} /></template>
}

/**
 * Today's users list (/admin/users/list/:filter) in the All users tab of
 * Users. The list is the tab's `?list=`, and its filters and sort order are
 * the tab's query params under today's names.
 */
export default class AdminFeatureUsers extends Component {
  @service currentUser;
  @service router;

  get lists() {
    const lists = LISTS.map((id) => ({
      id,
      name: i18n(`admin.users.nav.${id}`),
    }));
    if (OTHER_LISTS.includes(this.list)) {
      lists.push({
        id: this.list,
        name: i18n(`admin.users.titles.${this.list}`),
      });
    }
    return lists;
  }

  get list() {
    const list = this.args.queryParams?.list;
    return LISTS.includes(list) || OTHER_LISTS.includes(list) ? list : "active";
  }

  @action
  changeList(list) {
    // Like today's list tabs, another list starts unfiltered and unsorted.
    this.args.onChangeQueryParams?.({
      list: list === "active" ? null : list,
      filter: null,
      username: null,
      order: null,
      asc: null,
      account_type: null,
      activation: null,
    });
  }

  @action
  sendInvites() {
    this.router.transitionTo("userInvited", this.currentUser);
  }

  @action
  exportUsers() {
    exportEntity("user_list", { trust_level: this.list }).then(
      outputExportResult
    );
  }

  <template>
    <div class="admin-feature-users admin-users">
      <div class="admin-feature-users__controls">
        <DNativeSelect
          aria-label={{i18n "admin.users.list_filter"}}
          class="admin-feature-users__list"
          @includeNone={{false}}
          @onChange={{this.changeList}}
          @value={{this.list}}
          as |select|
        >
          {{#each this.lists as |list|}}
            <select.Option @value={{list.id}}>{{list.name}}</select.Option>
          {{/each}}
        </DNativeSelect>
        <div class="admin-feature-users__actions">
          {{#if this.currentUser.can_invite_to_forum}}
            <DButton
              class="btn-primary admin-users__header-send-invites"
              @action={{this.sendInvites}}
              @label="admin.invite.button_text"
              @title="admin.invite.button_title"
            />
          {{/if}}
          {{#if this.currentUser.admin}}
            <DButton
              class="btn-default admin-users__header-export-users"
              @action={{this.exportUsers}}
              @label="admin.export_csv.button_text"
              @title="admin.export_csv.button_title.user"
            />
          {{/if}}
        </div>
      </div>
      {{#each (array this.list) key="@identity" as |list|}}
        <UsersListInTab
          @list={{list}}
          @onChangeQueryParams={{@onChangeQueryParams}}
          @queryParams={{@queryParams}}
        />
      {{/each}}
    </div>
  </template>
}
