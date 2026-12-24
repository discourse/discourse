import { concat, get } from "@ember/helper";
import { LinkTo } from "@ember/routing";
import { trustHTML } from "@ember/template";
import AdminNewBotButton from "discourse/admin/components/admin-new-bot-button";
import AdminUserSource from "discourse/admin/components/admin-user-source";
import { USER_ACCOUNT_TYPES } from "discourse/admin/lib/user-account-types";
import PluginOutlet from "discourse/components/plugin-outlet";
import DMenu from "discourse/float-kit/components/d-menu";
import DTooltip from "discourse/float-kit/components/d-tooltip";
import i18nYesNo from "discourse/helpers/i18n-yes-no";
import lazyHash from "discourse/helpers/lazy-hash";
import rawDate from "discourse/helpers/raw-date";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import DFilterControls from "discourse/ui-kit/d-filter-controls";
import DLoadMore from "discourse/ui-kit/d-load-more";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import DResponsiveTable from "discourse/ui-kit/d-responsive-table";
import DTableHeaderToggle from "discourse/ui-kit/d-table-header-toggle";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dFormatDuration from "discourse/ui-kit/helpers/d-format-duration";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import dNumber from "discourse/ui-kit/helpers/d-number";
import { i18n } from "discourse-i18n";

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

// The admin users list with its filters, sorting and bulk actions. `@state`
// holds the users, the filters and sort order and their actions. A `header`
// block replaces the title and buttons, and a `lists` block goes beside the
// search (`@isOtherList`: it isn't the list a reset opens, `@onResetList`).
const AdminUsersList = <template>
  {{#if (has-block "header")}}
    {{yield to="header"}}
  {{else}}
    <DPageSubheader @actionsInPlace={{true}} @titleLabel={{@state.title}}>
      <:actions as |actions|>
        {{#if (and (eq @state.query "bots") @state.currentUser.admin)}}
          <AdminNewBotButton @actions={{actions}} />
        {{/if}}
        {{#if @state.canCheckEmails}}
          {{#if @state.showEmails}}
            <actions.Default
              class="admin-users__subheader-hide-emails"
              @action={{@state.toggleEmailVisibility}}
              @label="admin.users.hide_emails"
            />
          {{else}}
            <actions.Default
              class="admin-users__subheader-show-emails"
              @action={{@state.toggleEmailVisibility}}
              @label="admin.users.show_emails"
            />
          {{/if}}
        {{/if}}
      </:actions>
    </DPageSubheader>
  {{/if}}

  <PluginOutlet @name="admin-users-list-show-before" />

  <DFilterControls
    @additionalFiltersActive={{@isOtherList}}
    @array={{@state.users}}
    @defaultDropdownValue={{if
      @state.showAccountTypeFilter
      USER_ACCOUNT_TYPES.HUMAN
      "all"
    }}
    @dropdownFilterQueryParam={{if
      @state.showAccountTypeFilter
      "account_type"
      (if @state.showActivationFilter "activation")
    }}
    @dropdownOptions={{if
      @state.showAccountTypeFilter
      ACCOUNT_TYPE_FILTER_OPTIONS
      (if @state.showActivationFilter ACTIVATION_FILTER_OPTIONS)
    }}
    @dropdownValue={{if
      @state.showAccountTypeFilter
      @state.accountType
      (or @state.activation "all")
    }}
    @initialTextFilter={{@state.initialFilter}}
    @inputPlaceholder={{i18n "search_hint"}}
    @loading={{@state.refreshing}}
    @noResultsMessage={{i18n "search.no_results"}}
    @onDropdownFilterChange={{if
      @state.showAccountTypeFilter
      @state.onAccountTypeChange
      @state.onActivationChange
    }}
    @onResetFilters={{if @isOtherList @onResetList @state.onResetFilters}}
    @onTextFilterChange={{@state.onListFilterChange}}
    @textFilterQueryParam="filter"
  >
    <:inlineFilters>{{yield to="lists"}}</:inlineFilters>

    <:actions>
      {{#if @state.displayBulkActions}}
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
                    @action={{@state.openBulkSuspendConfirmation}}
                    @icon="ban"
                    @translatedLabel={{i18n
                      "admin.users.bulk_actions.suspend.label"
                    }}
                  />
                </dropdown.item>
                <dropdown.item>
                  <DButton
                    class="bulk-delete btn-danger"
                    @action={{@state.openBulkDeleteConfirmation}}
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
      {{#unless @state.users.length}}
        <DConditionalLoadingSpinner @condition={{@state.refreshing}} />
      {{/unless}}

      {{#if @state.showEmptyState}}
        <p class="admin-users-list__no-results">{{i18n "search.no_results"}}</p>
      {{/if}}
    </:aboveContent>

    <:content as |users|>
      <DLoadMore class="users-list-container" @action={{@state.loadMore}}>
        <DResponsiveTable
          @ariaLabel={{@state.title}}
          @className={{dConcatClass "users-list" @state.query}}
          @style={{trustHTML
            (concat
              "grid-template-columns: minmax(min-content, 2fr) repeat("
              (trustHTML @state.columnCount)
              ", minmax(min-content, 1fr))"
            )
          }}
        >
          <:header>
            <div class="directory-table__column-header-wrapper">
              <DButton
                class="btn-flat bulk-select"
                @action={{@state.toggleBulkSelect}}
                @icon="list-check"
              />
              {{#if @state.bulkSelect}}
                <DButton
                  class="btn-flat bulk-select-all"
                  @action={{@state.bulkSelectAll}}
                  @label="admin.users.bulk_actions.select_all"
                />
                <DButton
                  class="btn-flat bulk-clear-all"
                  @action={{@state.bulkClearAll}}
                  @label="admin.users.bulk_actions.clear_all"
                />
              {{/if}}
              <DTableHeaderToggle
                class="directory-table__column-header--username"
                @asc={{@state.asc}}
                @automatic={{true}}
                @field="username"
                @labelKey="username"
                @onToggle={{@state.updateOrder}}
                @order={{@state.order}}
              />
            </div>
            {{#if @state.showSource}}
              <div
                class="directory-table__column-header admin-users-list__source-header"
              >
                {{i18n "admin.users.source"}}
              </div>
            {{/if}}
            <DTableHeaderToggle
              class={{if
                @state.showEmails
                "directory-table__column-header--email"
                "hidden"
              }}
              @asc={{@state.asc}}
              @automatic={{true}}
              @field="email"
              @labelKey="email"
              @onToggle={{@state.updateOrder}}
              @order={{@state.order}}
            />
            {{#if @state.showLastEmailed}}
              <DTableHeaderToggle
                @asc={{@state.asc}}
                @automatic={{true}}
                @field="last_emailed"
                @labelKey="admin.users.last_emailed"
                @onToggle={{@state.updateOrder}}
                @order={{@state.order}}
              />
            {{/if}}
            <DTableHeaderToggle
              @asc={{@state.asc}}
              @automatic={{true}}
              @field="seen"
              @labelKey="last_seen"
              @onToggle={{@state.updateOrder}}
              @order={{@state.order}}
            />
            {{#unless (or @state.showSilenceReason @state.showSuspendReason)}}
              <DTableHeaderToggle
                @asc={{@state.asc}}
                @automatic={{true}}
                @field="topics_viewed"
                @labelKey="admin.user.topics_entered"
                @onToggle={{@state.updateOrder}}
                @order={{@state.order}}
              />
            {{/unless}}
            <DTableHeaderToggle
              @asc={{@state.asc}}
              @automatic={{true}}
              @field="posts_read"
              @labelKey="admin.user.posts_read_count"
              @onToggle={{@state.updateOrder}}
              @order={{@state.order}}
            />
            {{#if @state.showPostCount}}
              <DTableHeaderToggle
                @asc={{@state.asc}}
                @automatic={{true}}
                @field="posts"
                @labelKey="admin.user.post_count"
                @onToggle={{@state.updateOrder}}
                @order={{@state.order}}
              />
            {{/if}}
            {{#if @state.showInteractive}}
              <div
                class="directory-table__column-header admin-users-list__interactive-header"
              >
                {{i18n "admin.users.bots.interactive_column"}}
              </div>
            {{/if}}
            {{#if @state.showReadTime}}
              <DTableHeaderToggle
                @asc={{@state.asc}}
                @automatic={{true}}
                @field="read_time"
                @labelKey="admin.user.time_read"
                @onToggle={{@state.updateOrder}}
                @order={{@state.order}}
              />
            {{/if}}
            <DTableHeaderToggle
              @asc={{@state.asc}}
              @automatic={{true}}
              @field="created"
              @labelKey="created"
              @onToggle={{@state.updateOrder}}
              @order={{@state.order}}
            />
            {{#if @state.showSilenceReason}}
              <DTableHeaderToggle
                class="directory-table__column-header--silence-reason"
                @asc={{@state.asc}}
                @automatic={{true}}
                @field="silence_reason"
                @labelKey="admin.users.silence_reason"
                @onToggle={{@state.updateOrder}}
                @order={{@state.order}}
              />
            {{/if}}
            {{#if @state.showSuspendReason}}
              <DTableHeaderToggle
                class="directory-table__column-header--suspend-reason"
                @asc={{@state.asc}}
                @automatic={{true}}
                @field="suspend_reason"
                @labelKey="admin.users.suspend_reason"
                @onToggle={{@state.updateOrder}}
                @order={{@state.order}}
              />
            {{/if}}
            <PluginOutlet
              @name="admin-users-list-thead-after"
              @outletArgs={{lazyHash order=@state.order asc=@state.asc}}
            />

            {{#if @state.siteSettings.must_approve_users}}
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
                  {{#if @state.bulkSelect}}
                    {{#if (or user.can_be_deleted user.can_be_suspended)}}
                      <input
                        checked={{get @state.bulkSelectedUsersMap user.id}}
                        class="directory-table__cell-bulk-select"
                        data-user-id={{user.id}}
                        type="checkbox"
                        {{on "click" (fn @state.bulkSelectItemToggle user.id)}}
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
                    @route={{@state.userRoute}}
                  >
                    {{user.username}}
                  </LinkTo>
                  {{#if user.staged}}
                    {{dIcon "far-envelope" title="user.staged"}}
                  {{/if}}
                </div>
                {{#if @state.showSource}}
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
                    {{if @state.showEmails '' 'hidden'}}"
                >
                  <span class="directory-table__value">
                    {{~user.email~}}
                  </span>
                </div>

                {{#if @state.showLastEmailed}}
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

                {{#unless
                  (or @state.showSilenceReason @state.showSuspendReason)
                }}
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
                {{#if @state.showPostCount}}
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
                {{#if @state.showInteractive}}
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
                {{#if @state.showReadTime}}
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

                {{#if @state.showSilenceReason}}
                  <div
                    class="directory-table__cell silence_reason"
                    title={{@state.stripHtml user.silence_reason}}
                  >
                    <span class="directory-table__label">
                      <span>{{i18n "admin.users.silence_reason"}}</span>
                    </span>
                    <span class="directory-table__value">
                      {{trustHTML user.silence_reason}}
                    </span>
                  </div>
                {{/if}}

                {{#if @state.showSuspendReason}}
                  <div
                    class="directory-table__cell suspend_reason"
                    title={{@state.stripHtml user.suspend_reason}}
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
                  @outletArgs={{lazyHash user=user query=@state.query}}
                />

                {{#if @state.siteSettings.must_approve_users}}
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
                      {{dIcon "lock" title="admin.user.second_factor_enabled"}}
                    {{/if}}
                  </span>
                  <PluginOutlet
                    @name="admin-users-list-icon"
                    @outletArgs={{lazyHash user=user query=@state.query}}
                  />
                </div>
              </div>
            {{/each}}
          </:body>
        </DResponsiveTable>

        <DConditionalLoadingSpinner @condition={{@state.refreshing}} />
      </DLoadMore>
    </:content>
  </DFilterControls>
</template>;

export default AdminUsersList;
