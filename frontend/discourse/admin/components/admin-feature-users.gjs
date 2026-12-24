import Component from "@glimmer/component";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { next } from "@ember/runloop";
import { service } from "@ember/service";
import AdminNewBotButton from "discourse/admin/components/admin-new-bot-button";
import AdminUsersList from "discourse/admin/components/admin-users-list";
import { exportEntity } from "discourse/lib/export-csv";
import { outputExportResult } from "discourse/lib/export-result";
import DNativeSelect from "discourse/ui-kit/d-native-select";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

const DEFAULT_LIST = "active";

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
  @service currentUser;
  @service router;

  constructor() {
    super(...arguments);
    this.state.setup(this.args.list, this.args.queryParams);
  }

  get state() {
    return this.adminUsersList.list;
  }

  get isOtherList() {
    return this.args.list !== DEFAULT_LIST;
  }

  get showNewBot() {
    return this.args.list === "bots" && this.currentUser.admin;
  }

  @action
  resetList() {
    // After the filter controls' own URL update, which would undo this one.
    next(() => this.args.onChangeList(DEFAULT_LIST));
  }

  @action
  sendInvites() {
    this.router.transitionTo("userInvited", this.currentUser);
  }

  @action
  exportUsers() {
    exportEntity("user_list", { trust_level: this.args.list }).then(
      outputExportResult
    );
  }

  <template>
    <AdminUsersList
      @isOtherList={{this.isOtherList}}
      @onResetList={{this.resetList}}
      @state={{this.state}}
    >
      <:header>
        <DPageSubheader
          @hideMoreActions={{not
            (or this.showNewBot this.state.canCheckEmails)
          }}
          @mobile={{if this.showNewBot "buttons"}}
        >
          <:actions as |actions|>
            {{#if this.currentUser.admin}}
              <actions.Default
                class="admin-users__header-export-users"
                @action={{this.exportUsers}}
                @label="admin.export_csv.button_text"
                @title="admin.export_csv.button_title.user"
              />
            {{/if}}
            {{#if this.showNewBot}}
              <AdminNewBotButton @actions={{actions}} />
            {{else if this.currentUser.can_invite_to_forum}}
              <actions.Primary
                class="admin-users__header-send-invites"
                @action={{this.sendInvites}}
                @label="admin.invite.button_text"
                @title="admin.invite.button_title"
              />
            {{/if}}
          </:actions>
          <:moreActions as |actions|>
            {{#if (and this.showNewBot this.currentUser.can_invite_to_forum)}}
              <actions.Default
                class="admin-users__header-send-invites"
                @action={{this.sendInvites}}
                @label="admin.invite.button_text"
              />
            {{/if}}
            {{#if this.state.canCheckEmails}}
              <actions.Default
                class={{if
                  this.state.showEmails
                  "admin-users__subheader-hide-emails"
                  "admin-users__subheader-show-emails"
                }}
                @action={{this.state.toggleEmailVisibility}}
                @label={{if
                  this.state.showEmails
                  "admin.users.hide_emails"
                  "admin.users.show_emails"
                }}
              />
            {{/if}}
          </:moreActions>
        </DPageSubheader>
      </:header>
      <:lists>{{yield this.isOtherList}}</:lists>
    </AdminUsersList>
  </template>
}

/**
 * Today's users list (/admin/users/list/:filter) in the All users tab of
 * Users. The list is the tab's `?list=`, and its filters and sort order are
 * the tab's query params under today's names.
 */
export default class AdminFeatureUsers extends Component {
  @service siteSettings;

  #listChanged = false;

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
    return LISTS.includes(list) || OTHER_LISTS.includes(list)
      ? list
      : DEFAULT_LIST;
  }

  @action
  changeList(list) {
    this.#listChanged = true;
    // Like today's list tabs, another list starts unfiltered and unsorted.
    this.args.onChangeQueryParams?.({
      list: list === DEFAULT_LIST ? null : list,
      filter: null,
      username: null,
      order: null,
      asc: null,
      account_type: null,
      activation: null,
    });
  }

  // Another list renders anew, so its dropdown takes the focus back.
  @action
  restoreFocus(element) {
    if (this.#listChanged) {
      this.#listChanged = false;
      // Once the select has closed.
      next(() => element.querySelector("select, [tabindex='0']")?.focus());
    }
  }

  <template>
    <div class="admin-feature-users admin-users">
      {{#each (array this.list) key="@identity" as |list|}}
        <UsersListInTab
          @list={{list}}
          @onChangeList={{this.changeList}}
          @queryParams={{@queryParams}}
          as |isOtherList|
        >
          <div
            class="admin-feature-users__lists"
            {{didInsert this.restoreFocus}}
          >
            {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
            {{#if this.siteSettings.enable_new_select_controls}}
              <DSelect
                class={{dConcatClass
                  "admin-feature-users__list"
                  (if isOtherList "--active")
                }}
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
                class={{dConcatClass
                  "admin-feature-users__list"
                  (if isOtherList "--active")
                }}
                @includeNone={{false}}
                @onChange={{this.changeList}}
                @value={{this.list}}
                as |select|
              >
                {{#each this.lists as |option|}}
                  <select.Option
                    @value={{option.id}}
                  >{{option.name}}</select.Option>
                {{/each}}
              </DNativeSelect>
            {{/if}}
          </div>
        </UsersListInTab>
      {{/each}}
    </div>
  </template>
}
