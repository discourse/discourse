import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat, get } from "@ember/helper";
import { action } from "@ember/object";
import { trackedArray } from "@ember/reactive/collections";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { LinkTo } from "@ember/routing";
import { next } from "@ember/runloop";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import AdminNewBotButton from "discourse/admin/components/admin-new-bot-button";
import AdminUserSource from "discourse/admin/components/admin-user-source";
import BulkUserDeleteConfirmation from "discourse/admin/components/bulk-user-delete-confirmation";
import BulkUserSuspendConfirmation from "discourse/admin/components/bulk-user-suspend-confirmation";
import { USER_ACCOUNT_TYPES } from "discourse/admin/lib/user-account-types";
import AdminUser from "discourse/admin/models/admin-user";
import PluginOutlet from "discourse/components/plugin-outlet";
import DMenu from "discourse/float-kit/components/d-menu";
import DTooltip from "discourse/float-kit/components/d-tooltip";
import i18nYesNo from "discourse/helpers/i18n-yes-no";
import lazyHash from "discourse/helpers/lazy-hash";
import rawDate from "discourse/helpers/raw-date";
import CanCheckEmailsHelper from "discourse/lib/can-check-emails-helper";
import discourseDebounce from "discourse/lib/debounce";
import { bind } from "discourse/lib/decorators";
import { INPUT_DELAY } from "discourse/lib/environment";
import { exportEntity } from "discourse/lib/export-csv";
import { outputExportResult } from "discourse/lib/export-result";
import DiscourseURL, { applyQueryParams } from "discourse/lib/url";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import DEmptyState from "discourse/ui-kit/d-empty-state";
import DFilterControls from "discourse/ui-kit/d-filter-controls";
import DLoadMore from "discourse/ui-kit/d-load-more";
import DNativeSelect from "discourse/ui-kit/d-native-select";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import DResponsiveTable from "discourse/ui-kit/d-responsive-table";
import DTableHeaderToggle from "discourse/ui-kit/d-table-header-toggle";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dFormatDuration from "discourse/ui-kit/helpers/d-format-duration";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import dNumber from "discourse/ui-kit/helpers/d-number";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

const MAX_BULK_SELECT_LIMIT = 100;
const USERS_PER_PAGE = 100;
const DEFAULT_LIST = "active";

const ACTIVATION_FILTER_OPTIONS = [
  { value: "all", label: i18n("admin.users.activation_filter.all") },
  {
    value: "activated",
    label: i18n("admin.users.activation_filter.activated"),
  },
  {
    value: "not_activated",
    label: i18n("admin.users.activation_filter.not_activated"),
  },
];

const ACCOUNT_TYPE_FILTER_OPTIONS = [
  {
    value: USER_ACCOUNT_TYPES.HUMAN,
    label: i18n("admin.users.account_type_filter.human"),
  },
  {
    value: USER_ACCOUNT_TYPES.BOT,
    label: i18n("admin.users.account_type_filter.bot"),
  },
  {
    value: USER_ACCOUNT_TYPES.ALL,
    label: i18n("admin.users.account_type_filter.all"),
  },
];

export default class AdminUsersList extends Component {
  @service currentUser;
  @service modal;
  @service router;
  @service siteSettings;
  @service toasts;

  @tracked bulkSelect = false;
  @tracked displayBulkActions = false;
  @tracked bulkSelectedUsersMap = {};

  @tracked accountType = USER_ACCOUNT_TYPES.HUMAN;

  /** @type {string | null | undefined} */
  @tracked activation = null;
  @tracked refreshing = false;

  /** @type {string | null | undefined} */
  @tracked listFilter = null;

  /** @type {string | null | undefined} */
  @tracked initialFilter = null;

  /** @type {string | null} */
  @tracked query = null;

  /** @type {string | null | undefined} */
  @tracked order = null;

  /** @type {boolean | string | null | undefined} */
  @tracked asc = null;

  /** @type {HTMLInputElement | null} */
  lastSelected = null;

  #page = 1;
  #refreshSequence = 0;

  #results = trackedArray();
  #canLoadMore = true;
  @tracked _showEmails = false;

  constructor() {
    super(...arguments);
    this._showEmails = this.args.showEmails ?? false;
    const { query, filter, order, asc, accountType, activation } = this.args;
    this.query = query;
    this.listFilter = filter;
    this.initialFilter = filter;
    this.order = order;
    this.asc = asc;
    this.accountType =
      query === "staff" &&
      Object.values(USER_ACCOUNT_TYPES).includes(accountType)
        ? accountType
        : USER_ACCOUNT_TYPES.HUMAN;
    this.activation = query === "new" ? activation : null;
    this.resetFilters();
  }

  get users() {
    return this.#results.flat();
  }

  get title() {
    return i18n("admin.users.titles." + this.query);
  }

  get columnCount() {
    let colCount = 7; // note that the first column is hardcoded in the template

    if (this.showSource) {
      colCount += 1;
    }

    if (this.showPostCount) {
      colCount += 1;
    }

    if (this.showInteractive) {
      colCount += 1;
    }

    if (!this.showLastEmailed) {
      colCount -= 1;
    }

    if (!this.showReadTime) {
      colCount -= 1;
    }

    if (this.showEmails) {
      colCount += 1;
    }

    if (this.siteSettings.must_approve_users) {
      colCount += 1;
    }

    return colCount;
  }

  get showNewBot() {
    return this.query === "bots" && this.currentUser.admin;
  }

  get isDefaultList() {
    return this.query === DEFAULT_LIST;
  }

  get canCheckEmails() {
    if (this.query === "bots") {
      return false;
    }

    return new CanCheckEmailsHelper(
      this.args.model?.id,
      this.siteSettings.moderators_view_emails,
      this.currentUser
    ).canCheckEmails;
  }

  get showEmails() {
    return this.canCheckEmails && this._showEmails;
  }

  get showLastEmailed() {
    return this.query !== "bots";
  }

  get showInteractive() {
    return this.query === "bots";
  }

  get showPostCount() {
    return this.query === "bots";
  }

  get showReadTime() {
    return this.query !== "bots";
  }

  get showSilenceReason() {
    return this.query === "silenced";
  }

  get showSource() {
    return this.query === "bots" && this.currentUser.admin;
  }

  get showSuspendReason() {
    return this.query === "suspended";
  }

  get showAccountTypeFilter() {
    return this.query === "staff";
  }

  get showActivationFilter() {
    return this.query === "new";
  }

  get showEmptyState() {
    return (
      !this.refreshing &&
      this.users.length === 0 &&
      !this.listFilter &&
      !this.activation &&
      (!this.showAccountTypeFilter ||
        this.accountType === USER_ACCOUNT_TYPES.HUMAN)
    );
  }

  get bulkSelectedUsers() {
    return Object.values(this.bulkSelectedUsersMap);
  }

  resetFilters() {
    this.#page = 1;
    this.#results.length = 0;
    this.#canLoadMore = true;
    return this.#refreshUsers();
  }

  stripHtml(html) {
    if (!html) {
      return "";
    }
    const doc = new DOMParser().parseFromString(html, "text/html");
    return doc.body.textContent || "";
  }

  @action
  onListFilterChange(event) {
    this.listFilter = event.target.value;
    discourseDebounce(this, this.resetFilters, INPUT_DELAY);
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

  @action
  onResetFilters() {
    if (this.args.lists && !this.isDefaultList) {
      // After the filter controls' own URL update, which would undo this one.
      next(() => this.args.onSelectList(DEFAULT_LIST));
      return;
    }

    this.listFilter = null;
    this.activation = null;
    this.accountType = USER_ACCOUNT_TYPES.HUMAN;
    DiscourseURL.replaceState(
      applyQueryParams(this.router.currentURL, {
        username: null,
        filter: null,
        activation: null,
        account_type: null,
      })
    );
    this.resetFilters();
  }

  @action
  loadMore() {
    if (this.refreshing) {
      return;
    }
    this.#page += 1;
    this.#refreshUsers();
  }

  @action
  toggleEmailVisibility() {
    this._showEmails = !this._showEmails;
    this.args.onToggleEmails?.(this._showEmails);
    this.resetFilters();
  }

  @action
  updateOrder(field, asc) {
    this.order = field;
    this.asc = asc;
    DiscourseURL.replaceState(
      applyQueryParams(this.router.currentURL, { order: field, asc })
    );
    this.resetFilters();
  }

  @action
  onAccountTypeChange(value) {
    this.accountType = value;
    this.resetFilters();
  }

  @action
  onActivationChange(value) {
    this.activation = value === "all" ? null : value;
    this.resetFilters();
  }

  @action
  toggleBulkSelect() {
    this.bulkSelect = !this.bulkSelect;
    this.displayBulkActions = false;
    this.bulkSelectedUsersMap = {};
  }

  @action
  bulkSelectAll() {
    const unchecked = [
      ...document.querySelectorAll(
        "input.directory-table__cell-bulk-select:not(:checked)"
      ),
    ];
    const remaining = MAX_BULK_SELECT_LIMIT - this.bulkSelectedUsers.length;
    unchecked.slice(0, remaining).forEach((input) => input.click());

    if (unchecked.length > remaining) {
      this.#showBulkSelectionLimitToast();
    }
  }

  @action
  bulkClearAll() {
    document
      .querySelectorAll("input.directory-table__cell-bulk-select:checked")
      .forEach((input) => input.click());
  }

  @action
  bulkSelectItemToggle(userId, event) {
    if (event.target.checked) {
      if (!this.#canBulkSelectMoreUsers(1)) {
        event.preventDefault();
        this.#showBulkSelectionLimitToast();
        return;
      }

      if (event.shiftKey && this.lastSelected) {
        const list = Array.from(
          document.querySelectorAll(
            "input.directory-table__cell-bulk-select:not([disabled])"
          )
        );
        const lastSelectedIndex = list.indexOf(this.lastSelected);
        if (lastSelectedIndex !== -1) {
          const newSelectedIndex = list.indexOf(event.target);
          const start = Math.min(lastSelectedIndex, newSelectedIndex);
          const end = Math.max(lastSelectedIndex, newSelectedIndex);

          if (!this.#canBulkSelectMoreUsers(end - start)) {
            event.preventDefault();
            this.#showBulkSelectionLimitToast();
            return;
          }

          list.slice(start, end).forEach((input) => {
            input.checked = true;
            this.#addUserToBulkSelection(parseInt(input.dataset.userId, 10));
          });
        }
      }
      this.#addUserToBulkSelection(userId);
      this.lastSelected = event.target;
    } else {
      delete this.bulkSelectedUsersMap[userId];
    }

    this.displayBulkActions = this.bulkSelectedUsers.length > 0;
  }

  @bind
  async afterBulkAction() {
    await this.resetFilters();
    this.bulkSelectedUsersMap = {};
    this.displayBulkActions = false;
  }

  @action
  openBulkDeleteConfirmation() {
    this.#openBulkActionConfirmation({
      canBeActioned: (user) => user.can_be_deleted,
      emptyMessageKey: "admin.users.bulk_actions.no_users_can_be_deleted",
      modal: BulkUserDeleteConfirmation,
    });
  }

  @action
  openBulkSuspendConfirmation() {
    this.#openBulkActionConfirmation({
      canBeActioned: (user) => user.can_be_suspended,
      emptyMessageKey: "admin.users.bulk_actions.no_users_can_be_suspended",
      modal: BulkUserSuspendConfirmation,
    });
  }

  #openBulkActionConfirmation({ canBeActioned, emptyMessageKey, modal }) {
    const userIds = this.bulkSelectedUsers
      .filter(canBeActioned)
      .map((user) => user.id);

    if (userIds.length === 0) {
      this.toasts.error({
        duration: "short",
        data: { message: i18n(emptyMessageKey) },
      });
      return;
    }

    this.modal.show(modal, {
      model: { userIds, afterBulkAction: this.afterBulkAction },
    });
  }

  #addUserToBulkSelection(userId) {
    this.bulkSelectedUsersMap[userId] = this.users.find(
      (user) => user.id === userId
    );
  }

  #canBulkSelectMoreUsers(count) {
    return this.bulkSelectedUsers.length + count <= MAX_BULK_SELECT_LIMIT;
  }

  #showBulkSelectionLimitToast() {
    this.toasts.error({
      duration: "short",
      data: {
        message: i18n("admin.users.bulk_actions.too_many_selected_users", {
          count: MAX_BULK_SELECT_LIMIT,
        }),
      },
    });
  }

  #refreshUsers() {
    if (!this.#canLoadMore) {
      return;
    }

    const page = this.#page;
    const sequence = ++this.#refreshSequence;
    this.refreshing = true;

    return AdminUser.findAll(this.query, {
      filter: this.listFilter,
      show_emails: this.showEmails,
      order: this.order,
      asc: this.asc,
      activation: this.activation,
      account_type: this.showAccountTypeFilter ? this.accountType : undefined,
      page,
    })
      .then((result) => {
        // A newer filter refresh can finish before an older request.
        if (sequence !== this.#refreshSequence) {
          return;
        }

        this.#results[page] = result;
        if (result.length < USERS_PER_PAGE) {
          this.#canLoadMore = false;
        }
      })
      .finally(() => {
        if (sequence === this.#refreshSequence) {
          this.refreshing = false;
        }
      });
  }

  <template>
    <DPageSubheader
      @hideMoreActions={{not (or this.showNewBot this.canCheckEmails)}}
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
        {{#if this.canCheckEmails}}
          <actions.Default
            class={{if
              this.showEmails
              "admin-users__subheader-hide-emails"
              "admin-users__subheader-show-emails"
            }}
            @action={{this.toggleEmailVisibility}}
            @label={{if
              this.showEmails
              "admin.users.hide_emails"
              "admin.users.show_emails"
            }}
          />
        {{/if}}
      </:moreActions>
    </DPageSubheader>

    <PluginOutlet @name="admin-users-list-show-before" />

    <DFilterControls
      @additionalFiltersActive={{and @lists (not this.isDefaultList)}}
      @array={{this.users}}
      @defaultDropdownValue={{if
        this.showAccountTypeFilter
        USER_ACCOUNT_TYPES.HUMAN
        "all"
      }}
      @dropdownFilterQueryParam={{if
        this.showAccountTypeFilter
        "account_type"
        (if this.showActivationFilter "activation")
      }}
      @dropdownOptions={{if
        this.showAccountTypeFilter
        ACCOUNT_TYPE_FILTER_OPTIONS
        (if this.showActivationFilter ACTIVATION_FILTER_OPTIONS)
      }}
      @dropdownValue={{if
        this.showAccountTypeFilter
        this.accountType
        (or this.activation "all")
      }}
      @initialTextFilter={{this.initialFilter}}
      @inputPlaceholder={{i18n "search_hint"}}
      @loading={{this.refreshing}}
      @noResultsMessage={{i18n "search.no_results"}}
      @onDropdownFilterChange={{if
        this.showAccountTypeFilter
        this.onAccountTypeChange
        this.onActivationChange
      }}
      @onResetFilters={{this.onResetFilters}}
      @onTextFilterChange={{this.onListFilterChange}}
      @showNoResults={{not this.showEmptyState}}
      @textFilterQueryParam="filter"
    >
      <:inlineFilters>
        {{#if @lists}}
          <div class="admin-users-list__lists" {{didInsert @onInsertLists}}>
            {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
            {{#if this.siteSettings.enable_new_select_controls}}
              <DSelect
                class={{dConcatClass
                  "admin-feature-users__lists"
                  (unless this.isDefaultList "--active")
                }}
                @clearMode="never"
                @labelField="label"
                @onChange={{@onSelectList}}
                @options={{@lists}}
                @texts={{hash ariaLabel=(i18n "admin.users.list_label")}}
                @value={{this.query}}
                @valueField="value"
                @variant="static"
              />
            {{else}}
              <DNativeSelect
                aria-label={{i18n "admin.users.list_label"}}
                class={{dConcatClass
                  "admin-feature-users__lists"
                  (unless this.isDefaultList "--active")
                }}
                @includeNone={{false}}
                @onChange={{@onSelectList}}
                @value={{this.query}}
                as |select|
              >
                {{#each @lists as |list|}}
                  <select.Option @value={{list.value}}>
                    {{list.label}}
                  </select.Option>
                {{/each}}
              </DNativeSelect>
            {{/if}}
          </div>
        {{/if}}
      </:inlineFilters>

      <:actions>
        {{#if this.displayBulkActions}}
          <div class="bulk-actions-dropdown">
            <DMenu
              @autofocus={{true}}
              @identifier="bulk-select-admin-users-dropdown"
              @triggerClass="btn-default"
            >
              <:trigger>
                <span class="d-button-label">
                  {{i18n "admin.users.bulk_actions.title"}}
                </span>
                {{dIcon "angle-down"}}
              </:trigger>

              <:content>
                <DDropdownMenu as |dropdown|>
                  <dropdown.item>
                    <DButton
                      class="bulk-suspend btn-danger"
                      @action={{this.openBulkSuspendConfirmation}}
                      @icon="ban"
                      @translatedLabel={{i18n
                        "admin.users.bulk_actions.suspend.label"
                      }}
                    />
                  </dropdown.item>
                  <dropdown.item>
                    <DButton
                      class="bulk-delete btn-danger"
                      @action={{this.openBulkDeleteConfirmation}}
                      @icon="trash-can"
                      @translatedLabel={{i18n
                        "admin.users.bulk_actions.delete.label"
                      }}
                    />
                  </dropdown.item>
                </DDropdownMenu>
              </:content>
            </DMenu>
          </div>
        {{/if}}
      </:actions>

      <:aboveContent>
        {{! only spin above the table when there are no rows yet; otherwise the
      pagination spinner lives below the table (see :content) so loading more
      doesn't shove the table down }}
        {{#unless this.users.length}}
          <DConditionalLoadingSpinner @condition={{this.refreshing}} />
        {{/unless}}

        {{#if this.showEmptyState}}
          <DEmptyState
            class="admin-users-list__no-results"
            @icon="users"
            @identifier="admin-users-list-empty"
            @title={{i18n "search.no_results"}}
          />
        {{/if}}
      </:aboveContent>

      <:content as |users|>
        <DLoadMore class="users-list-container" @action={{this.loadMore}}>
          <DResponsiveTable
            @ariaLabel={{this.title}}
            @className={{dConcatClass "users-list" this.query}}
            @style={{trustHTML
              (concat
                "grid-template-columns: minmax(min-content, 2fr) repeat("
                (trustHTML this.columnCount)
                ", minmax(min-content, 1fr))"
              )
            }}
          >
            <:header>
              <div class="directory-table__column-header-wrapper">
                <DButton
                  class="btn-flat bulk-select"
                  @action={{this.toggleBulkSelect}}
                  @icon="list-check"
                />
                {{#if this.bulkSelect}}
                  <DButton
                    class="btn-flat bulk-select-all"
                    @action={{this.bulkSelectAll}}
                    @label="admin.users.bulk_actions.select_all"
                  />
                  <DButton
                    class="btn-flat bulk-clear-all"
                    @action={{this.bulkClearAll}}
                    @label="admin.users.bulk_actions.clear_all"
                  />
                {{/if}}
                <DTableHeaderToggle
                  class="directory-table__column-header--username"
                  @asc={{this.asc}}
                  @automatic={{true}}
                  @field="username"
                  @labelKey="username"
                  @onToggle={{this.updateOrder}}
                  @order={{this.order}}
                />
              </div>
              {{#if this.showSource}}
                <div
                  class="directory-table__column-header admin-users-list__source-header"
                >
                  {{i18n "admin.users.source"}}
                </div>
              {{/if}}
              <DTableHeaderToggle
                class={{if
                  this.showEmails
                  "directory-table__column-header--email"
                  "hidden"
                }}
                @asc={{this.asc}}
                @automatic={{true}}
                @field="email"
                @labelKey="email"
                @onToggle={{this.updateOrder}}
                @order={{this.order}}
              />
              {{#if this.showLastEmailed}}
                <DTableHeaderToggle
                  @asc={{this.asc}}
                  @automatic={{true}}
                  @field="last_emailed"
                  @labelKey="admin.users.last_emailed"
                  @onToggle={{this.updateOrder}}
                  @order={{this.order}}
                />
              {{/if}}
              <DTableHeaderToggle
                @asc={{this.asc}}
                @automatic={{true}}
                @field="seen"
                @labelKey="last_seen"
                @onToggle={{this.updateOrder}}
                @order={{this.order}}
              />
              {{#unless (or this.showSilenceReason this.showSuspendReason)}}
                <DTableHeaderToggle
                  @asc={{this.asc}}
                  @automatic={{true}}
                  @field="topics_viewed"
                  @labelKey="admin.user.topics_entered"
                  @onToggle={{this.updateOrder}}
                  @order={{this.order}}
                />
              {{/unless}}
              <DTableHeaderToggle
                @asc={{this.asc}}
                @automatic={{true}}
                @field="posts_read"
                @labelKey="admin.user.posts_read_count"
                @onToggle={{this.updateOrder}}
                @order={{this.order}}
              />
              {{#if this.showPostCount}}
                <DTableHeaderToggle
                  @asc={{this.asc}}
                  @automatic={{true}}
                  @field="posts"
                  @labelKey="admin.user.post_count"
                  @onToggle={{this.updateOrder}}
                  @order={{this.order}}
                />
              {{/if}}
              {{#if this.showInteractive}}
                <div
                  class="directory-table__column-header admin-users-list__interactive-header"
                >
                  {{i18n "admin.users.bots.interactive_column"}}
                </div>
              {{/if}}
              {{#if this.showReadTime}}
                <DTableHeaderToggle
                  @asc={{this.asc}}
                  @automatic={{true}}
                  @field="read_time"
                  @labelKey="admin.user.time_read"
                  @onToggle={{this.updateOrder}}
                  @order={{this.order}}
                />
              {{/if}}
              <DTableHeaderToggle
                @asc={{this.asc}}
                @automatic={{true}}
                @field="created"
                @labelKey="created"
                @onToggle={{this.updateOrder}}
                @order={{this.order}}
              />
              {{#if this.showSilenceReason}}
                <DTableHeaderToggle
                  class="directory-table__column-header--silence-reason"
                  @asc={{this.asc}}
                  @automatic={{true}}
                  @field="silence_reason"
                  @labelKey="admin.users.silence_reason"
                  @onToggle={{this.updateOrder}}
                  @order={{this.order}}
                />
              {{/if}}
              {{#if this.showSuspendReason}}
                <DTableHeaderToggle
                  class="directory-table__column-header--suspend-reason"
                  @asc={{this.asc}}
                  @automatic={{true}}
                  @field="suspend_reason"
                  @labelKey="admin.users.suspend_reason"
                  @onToggle={{this.updateOrder}}
                  @order={{this.order}}
                />
              {{/if}}
              <PluginOutlet
                @name="admin-users-list-thead-after"
                @outletArgs={{lazyHash order=this.order asc=this.asc}}
              />

              {{#if this.siteSettings.must_approve_users}}
                <div class="directory-table__column-header">{{i18n
                    "admin.users.approved"
                  }}</div>
              {{/if}}
              <div class="directory-table__column-header">&nbsp;</div>

            </:header>

            <:body>
              {{#each users as |user|}}
                <div
                  class="user
                    {{user.selected}}
                    {{unless user.active 'not-activated'}}
                    {{if user.bot_inactive 'not-activated'}}
                    directory-table__row"
                  data-user-id={{user.id}}
                >
                  <div class="directory-table__cell username">
                    {{#if this.bulkSelect}}
                      {{#if (or user.can_be_deleted user.can_be_suspended)}}
                        <input
                          checked={{get this.bulkSelectedUsersMap user.id}}
                          class="directory-table__cell-bulk-select"
                          data-user-id={{user.id}}
                          type="checkbox"
                          {{on "click" (fn this.bulkSelectItemToggle user.id)}}
                        />
                      {{else}}
                        <DTooltip
                          @identifier="bulk-action-unavailable-reason"
                          @placement="bottom-start"
                        >
                          <:trigger>
                            <input
                              class="directory-table__cell-bulk-select"
                              disabled={{true}}
                              type="checkbox"
                            />
                          </:trigger>
                          <:content>
                            {{i18n
                              "admin.users.bulk_actions.staff_cant_be_actioned"
                            }}
                          </:content>
                        </DTooltip>
                      {{/if}}
                    {{/if}}
                    <a
                      class="avatar"
                      data-user-card={{user.username}}
                      href={{user.path}}
                    >
                      {{dAvatar user imageSize="small"}}
                    </a>
                    <LinkTo
                      class="admin-users-list__username"
                      title={{user.username}}
                      @model={{user}}
                      @route="adminUser"
                    >
                      {{user.username}}
                    </LinkTo>
                    {{#if user.staged}}
                      {{dIcon "far-envelope" title="user.staged"}}
                    {{/if}}
                  </div>
                  {{#if this.showSource}}
                    <div class="directory-table__cell admin-users-list__source">
                      <span class="directory-table__label">
                        <span>{{i18n "admin.users.source"}}</span>
                      </span>
                      <div
                        class="directory-table__value admin-users-list__source-values"
                      >
                        {{#each user.sources as |source|}}
                          <AdminUserSource
                            class="admin-users-list__source-item"
                            @labelClass="admin-users-list__source-label"
                            @source={{source}}
                          />
                        {{else}}
                          {{#if user.bot_creator}}
                            <div
                              class="admin-users-list__source-item"
                              title={{i18n
                                "admin.users.bots.created_by"
                                username=user.bot_creator.username
                              }}
                            >
                              <a
                                aria-label={{i18n
                                  "admin.users.bots.created_by"
                                  username=user.bot_creator.username
                                }}
                                class="admin-users-list__source-label admin-users-list__source-user"
                                href={{user.bot_creator.url}}
                              >
                                {{dAvatar user.bot_creator imageSize="tiny"}}
                                {{user.bot_creator.username}}
                              </a>
                            </div>
                          {{else}}
                            &mdash;
                          {{/if}}
                        {{/each}}
                      </div>
                    </div>
                  {{/if}}
                  <div
                    class="directory-table__cell email
                      {{if this.showEmails '' 'hidden'}}"
                  >
                    <span class="directory-table__value">
                      {{~user.email~}}
                    </span>
                  </div>

                  {{#if this.showLastEmailed}}
                    {{#if user.last_emailed_at}}
                      <div
                        class="directory-table__cell last-emailed"
                        title={{rawDate user.last_emailed_at}}
                      >
                        <span class="directory-table__label">
                          <span>{{i18n "admin.users.last_emailed"}}</span>
                        </span>
                        <span class="directory-table__value">
                          {{dFormatDuration user.last_emailed_age}}
                        </span>
                      </div>
                    {{else}}
                      <div class="directory-table__cell last-emailed">
                        <span class="directory-table__label">
                          <span>{{i18n "admin.users.last_emailed"}}</span>
                        </span>
                        <span class="directory-table__value">
                          {{dFormatDuration user.last_emailed_age}}
                        </span>
                      </div>
                    {{/if}}
                  {{/if}}

                  <div
                    class="directory-table__cell last-seen"
                    title={{rawDate user.last_seen_at}}
                  >
                    <span class="directory-table__label">
                      <span>{{i18n "last_seen"}}</span>
                    </span>
                    <span class="directory-table__value">
                      {{dFormatDuration user.last_seen_age}}
                    </span>
                  </div>

                  {{#unless (or this.showSilenceReason this.showSuspendReason)}}
                    <div class="directory-table__cell topics-entered">
                      <span class="directory-table__label">
                        <span>{{i18n "admin.user.topics_entered"}}</span>
                      </span>
                      <span class="directory-table__value">
                        {{dNumber user.topics_entered}}
                      </span>
                    </div>
                  {{/unless}}
                  <div class="directory-table__cell posts-read">
                    <span class="directory-table__label">
                      <span>{{i18n "admin.user.posts_read_count"}}</span>
                    </span>
                    <span class="directory-table__value">
                      {{dNumber user.posts_read_count}}
                    </span>
                  </div>
                  {{#if this.showPostCount}}
                    <div
                      class="directory-table__cell admin-users-list__posts-created"
                    >
                      <span class="directory-table__label">
                        <span>{{i18n "admin.user.post_count"}}</span>
                      </span>
                      <span class="directory-table__value">
                        {{dNumber user.post_count}}
                      </span>
                    </div>
                  {{/if}}
                  {{#if this.showInteractive}}
                    <div
                      class="directory-table__cell admin-users-list__interactive"
                    >
                      <span class="directory-table__label">
                        <span>{{i18n
                            "admin.users.bots.interactive_column"
                          }}</span>
                      </span>
                      <span class="directory-table__value">
                        {{i18nYesNo user.interactive_bot}}
                      </span>
                    </div>
                  {{/if}}
                  {{#if this.showReadTime}}
                    <div class="directory-table__cell time-read">
                      <span class="directory-table__label">
                        <span>{{i18n "admin.user.time_read"}}</span>
                      </span>
                      <span class="directory-table__value">
                        {{dFormatDuration user.time_read}}
                      </span>
                    </div>
                  {{/if}}
                  <div
                    class="directory-table__cell created"
                    title={{rawDate user.created_at}}
                  >
                    <span class="directory-table__label">
                      <span>{{i18n "created"}}</span>
                    </span>
                    <span class="directory-table__value">
                      {{dFormatDuration user.created_at_age}}
                    </span>
                  </div>

                  {{#if this.showSilenceReason}}
                    <div
                      class="directory-table__cell silence_reason"
                      title={{this.stripHtml user.silence_reason}}
                    >
                      <span class="directory-table__label">
                        <span>{{i18n "admin.users.silence_reason"}}</span>
                      </span>
                      <span class="directory-table__value">
                        {{trustHTML user.silence_reason}}
                      </span>
                    </div>
                  {{/if}}

                  {{#if this.showSuspendReason}}
                    <div
                      class="directory-table__cell suspend_reason"
                      title={{this.stripHtml user.suspend_reason}}
                    >
                      <span class="directory-table__label">
                        <span>{{i18n "admin.users.suspend_reason"}}</span>
                      </span>
                      <span class="directory-table__value">
                        {{trustHTML user.suspend_reason}}
                      </span>
                    </div>
                  {{/if}}

                  <PluginOutlet
                    @name="admin-users-list-td-after"
                    @outletArgs={{lazyHash user=user query=this.query}}
                  />

                  {{#if this.siteSettings.must_approve_users}}
                    <div class="directory-table__cell">
                      <span class="directory-table__label">
                        <span>{{i18n "admin.users.approved"}}</span>
                      </span>
                      <span class="directory-table__value">
                        {{i18nYesNo user.approved}}
                      </span>
                    </div>
                  {{/if}}

                  <div
                    class={{dConcatClass
                      "directory-table__cell"
                      "user-role"
                      (if
                        (not
                          (or
                            user.admin user.moderator user.second_factor_enabled
                          )
                        )
                        "--empty"
                      )
                    }}
                  >
                    <span class="directory-table__label">
                      <span>{{i18n "admin.users.status"}}</span>
                    </span>
                    <span class="directory-table__value">
                      {{#if user.admin}}
                        {{dIcon "shield-halved" title="admin.title"}}
                      {{/if}}
                      {{#if user.moderator}}
                        {{dIcon "shield-halved" title="admin.moderator"}}
                      {{/if}}
                      {{#if user.second_factor_enabled}}
                        {{dIcon
                          "lock"
                          title="admin.user.second_factor_enabled"
                        }}
                      {{/if}}
                    </span>
                    <PluginOutlet
                      @name="admin-users-list-icon"
                      @outletArgs={{lazyHash user=user query=this.query}}
                    />
                  </div>
                </div>
              {{/each}}
            </:body>
          </DResponsiveTable>

          <DConditionalLoadingSpinner @condition={{this.refreshing}} />
        </DLoadMore>
      </:content>
    </DFilterControls>
  </template>
}
