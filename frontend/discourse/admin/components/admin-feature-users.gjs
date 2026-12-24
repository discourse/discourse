import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminUsersList from "discourse/admin/components/admin-users-list";
import { exportEntity } from "discourse/lib/export-csv";
import { outputExportResult } from "discourse/lib/export-result";
import DNativeSelect from "discourse/ui-kit/d-native-select";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import DSelect from "discourse/ui-kit/select/d-select";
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
  @service adminUsersList;

  constructor() {
    super(...arguments);
    this.adminUsersList.list.setup(this.args.list, this.args.queryParams);
  }

  <template><AdminUsersList @state={{this.adminUsersList.list}} /></template>
}

/**
 * Today's users list (/admin/users/list/:filter) in the All users tab of
 * Users. The list is the tab's `?list=`, and its filters and sort order are
 * the tab's query params under today's names.
 */
export default class AdminFeatureUsers extends Component {
  @service currentUser;
  @service router;
  @service siteSettings;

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
      <DPageSubheader>
        <:actions as |actions|>
          {{#if this.currentUser.admin}}
            <actions.Default
              class="admin-users__header-export-users"
              @action={{this.exportUsers}}
              @label="admin.export_csv.button_text"
              @title="admin.export_csv.button_title.user"
            />
          {{/if}}
          {{#if this.currentUser.can_invite_to_forum}}
            <actions.Primary
              class="admin-users__header-send-invites"
              @action={{this.sendInvites}}
              @label="admin.invite.button_text"
              @title="admin.invite.button_title"
            />
          {{/if}}
        </:actions>
      </DPageSubheader>
      <div class="admin-feature-users__controls">
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if this.siteSettings.enable_new_select_controls}}
          <DSelect
            class="admin-feature-users__list"
            @clearMode="never"
            @onChange={{this.changeList}}
            @options={{this.lists}}
            @texts={{hash ariaLabel=(i18n "admin.users.list_filter")}}
            @value={{this.list}}
            @variant="static"
          />
        {{else}}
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
        {{/if}}
      </div>
      {{#each (array this.list) key="@identity" as |list|}}
        <UsersListInTab @list={{list}} @queryParams={{@queryParams}} />
      {{/each}}
    </div>
  </template>
}
