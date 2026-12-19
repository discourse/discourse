import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminUsersList from "discourse/admin/components/admin-users-list";
import DSegmentedControl from "discourse/components/d-segmented-control";
import { exportEntity } from "discourse/lib/export-csv";
import { outputExportResult } from "discourse/lib/export-result";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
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

// Spike: People › Users › All users is today's users list, in the tab. The
// list, filters and sorting come from the tab's query params.
export default class AdminFeatureUsers extends Component {
  @service currentUser;
  @service router;

  @tracked showEmails = false;

  lists = LISTS.map((value) => ({
    value,
    label: i18n(`admin.users.nav.${value}`),
  }));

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
    this.showEmails = value;
  }

  @action
  sendInvites() {
    this.router.transitionTo("userInvited", this.currentUser);
  }

  @action
  exportUsers() {
    exportEntity("user_list", { trust_level: this.query }).then(
      outputExportResult
    );
  }

  <template>
    <div class="admin-feature-users">
      <DPageSubheader @titleLabel={{i18n "admin.config.users.title"}}>
        <:actions as |actions|>
          {{#if this.currentUser.can_invite_to_forum}}
            <actions.Primary
              class="admin-users__header-send-invites"
              @action={{this.sendInvites}}
              @label="admin.invite.button_text"
              @title="admin.invite.button_title"
            />
          {{/if}}
          {{#if this.currentUser.admin}}
            <actions.Default
              class="admin-users__header-export-users"
              @action={{this.exportUsers}}
              @label="admin.export_csv.button_text"
              @title="admin.export_csv.button_title.user"
            />
          {{/if}}
        </:actions>
      </DPageSubheader>
      <DSegmentedControl
        class="admin-feature-users__lists"
        @items={{this.lists}}
        @name="admin-feature-users-list"
        @onSelect={{this.selectList}}
        @value={{this.query}}
      />
      {{#each (array this.query) key="@identity" as |query|}}
        <AdminUsersList
          @accountType={{@queryParams.account_type}}
          @activation={{@queryParams.activation}}
          @asc={{@queryParams.asc}}
          @filter={{this.filter}}
          @onToggleEmails={{this.setShowEmails}}
          @order={{@queryParams.order}}
          @query={{query}}
          @showEmails={{this.showEmails}}
        />
      {{/each}}
    </div>
  </template>
}
