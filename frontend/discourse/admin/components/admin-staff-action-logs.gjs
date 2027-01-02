import { LinkTo } from "@ember/routing";
import { trustHTML } from "@ember/template";
import BotRoleKeyAuditLink from "discourse/admin/components/bot-role-key-audit-link";
import DashboardDateRange from "discourse/admin/components/dashboard/date-range";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DEmptyState from "discourse/ui-kit/d-empty-state";
import DFilterControls from "discourse/ui-kit/d-filter-controls";
import DLoadMore from "discourse/ui-kit/d-load-more";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import dAgeWithTooltip from "discourse/ui-kit/helpers/d-age-with-tooltip";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

function wrapParts(value) {
  return value.split(/(?<=_)(?=[^_])/);
}

const LogFilter = <template>
  <DButton
    class="staff-logs__filter"
    ...attributes
    @action={{fn @filter @value}}
    @display="link"
    @translatedTitle={{@value}}
  >
    <span>{{#each (wrapParts @value) as |part|}}{{part}}<wbr />{{/each}}</span>
  </DButton>
</template>;

const LogUser = <template>
  <div class="d-table__value-wrapper" ...attributes>
    <LinkTo @model={{@user}} @route="adminUser">
      {{#let
        (i18n "admin.user.show_admin_profile_for_user" username=@user.username)
        as |label|
      }}
        {{dAvatar @user imageSize="tiny" alt=label title=label loading="lazy"}}
      {{/let}}
    </LinkTo>
    <LogFilter @filter={{@filter}} @value={{@user.username}} />
  </div>
</template>;

const LogContext = <template>
  {{#if (or @item.context @item.bot_role_key_audit)}}
    <div class="context staff-logs__content" ...attributes>
      <b>{{i18n "admin.logs.staff_actions.context"}}:</b>
      {{#if @item.bot_role_key_audit}}
        <div class="staff-logs__key-audit">{{@item.context}}</div>
        {{#if @item.bot_role_key_audit.count}}
          <BotRoleKeyAuditLink @audit={{@item.bot_role_key_audit}}>{{i18n
              "admin.bot_roles.view_audited_keys"
            }}</BotRoleKeyAuditLink>
        {{/if}}
      {{else if (eq @item.action_name "upcoming_change_toggled")}}
        {{trustHTML @item.context}}
      {{else}}
        {{@item.context}}
      {{/if}}
    </div>
  {{/if}}
</template>;

// Today's staff action logs list, filters and date range. `@state` is a
// StaffActionLogsState.
const AdminStaffActionLogs = <template>
  <DPageSubheader @mobile="buttons">
    <:actions as |actions|>
      <actions.Default
        class="export-staff-action-logs"
        @action={{@state.exportStaffActionLogs}}
        @icon="download"
        @label="admin.export_csv.button_text"
      />
      <actions.Wrapped>
        <DashboardDateRange
          @compact={{true}}
          @endDate={{@state.shownDates.to}}
          @period={{@state.period}}
          @presets={{@state.periodPresets}}
          @setCustomDateRange={{@state.selectDates}}
          @setPeriod={{@state.selectPeriod}}
          @startDate={{@state.shownDates.from}}
        />
      </actions.Wrapped>
    </:actions>
  </DPageSubheader>
  <DFilterControls
    @additionalFiltersActive={{gt @state.rowFilters.length 0}}
    @dropdownOptions={{@state.actionOptions}}
    @dropdownValue={{@state.actionValue}}
    @dropdownVariant="typeahead"
    @initialTextFilter={{@state.initialSearch}}
    @inputPlaceholder={{@state.searchPlaceholder}}
    @onDropdownFilterChange={{@state.selectAction}}
    @onResetFilters={{@state.clearFilters}}
    @onTextFilterChange={{@state.changeSearch}}
    @showNoResults={{false}}
  >
    <:aboveContent>
      {{#if @state.rowFilters.length}}
        <div class="staff-action-logs-filters">
          {{#each @state.rowFilters as |filter|}}
            <DButton
              class="btn-default staff-action-logs-filter"
              @action={{fn @state.clearFilter filter.key}}
              @suffixIcon="xmark"
              @translatedLabel={{i18n
                "admin.logs.staff_actions.active_filter"
                label=(i18n filter.label)
                value=filter.value
              }}
              @translatedTitle={{filter.value}}
            />
          {{/each}}
        </div>
      {{/if}}
    </:aboveContent>
  </DFilterControls>

  {{#if @state.model.content}}
    <DLoadMore
      class="staff-logs__container"
      @action={{@state.model.loadMore}}
      @enabled={{@state.model.canLoadMore}}
      @isLoading={{@state.model.loadingMore}}
    >
      <table class="d-table staff-logs">
        <thead class="d-table__header">
          <tr class="d-table__row">
            <th class="d-table__header-cell --user" scope="col">{{i18n
                "admin.logs.staff_actions.staff_user"
              }}</th>
            <th class="d-table__header-cell --action" scope="col">{{i18n
                "admin.logs.action"
              }}</th>
            <th class="d-table__header-cell --subject" scope="col">{{i18n
                "admin.logs.staff_actions.subject"
              }}</th>
            <th class="d-table__header-cell" scope="col">{{i18n
                "admin.logs.staff_actions.details"
              }}</th>
            <th class="d-table__header-cell --when" scope="col">{{i18n
                "admin.logs.staff_actions.when"
              }}</th>
          </tr>
        </thead>
        <tbody class="d-table__body">
          {{#each @state.model.content as |item|}}
            <tr class="d-table__row" data-user-history-id={{item.id}}>
              <td class="d-table__cell --overview staff-user">
                {{#if item.acting_user}}
                  <LogUser
                    @filter={{fn @state.filterBy "acting_user"}}
                    @user={{item.acting_user}}
                  />
                {{else}}
                  <span title={{i18n "admin.user.deleted"}}>
                    {{dIcon "trash-can"}}
                    <span class="sr-only">{{i18n "admin.user.deleted"}}</span>
                  </span>
                {{/if}}
              </td>
              <td class="d-table__cell --detail">
                <span class="d-table__mobile-label">{{i18n
                    "admin.logs.action"
                  }}</span>
                <DButton
                  class="staff-logs__filter"
                  @action={{fn @state.filterByAction item}}
                  @display="link"
                  @translatedLabel={{item.actionName}}
                />
              </td>
              {{#if (or item.target_user item.subject)}}
                <td class="d-table__cell --detail">
                  <span class="d-table__mobile-label">{{i18n
                      "admin.logs.staff_actions.subject"
                    }}</span>
                  <div class="staff-logs__content">
                    {{#if item.target_user}}
                      <LogUser
                        @filter={{fn @state.filterBy "target_user"}}
                        @user={{item.target_user}}
                      />
                    {{/if}}
                    {{#if item.subject}}
                      <LogFilter
                        @filter={{fn @state.filterBy "subject"}}
                        @value={{item.subject}}
                      />
                    {{/if}}
                  </div>
                </td>
              {{else}}
                <td class="d-table__cell --empty"></td>
              {{/if}}
              {{#if
                (or
                  item.formattedDetails
                  item.useCustomModalForDetails
                  item.useModalForDetails
                  item.context
                  item.bot_role_key_audit
                )
              }}
                <td class="d-table__cell --detail details">
                  <span class="d-table__mobile-label">{{i18n
                      "admin.logs.staff_actions.details"
                    }}</span>
                  <div>
                    {{#if item.formattedDetails}}
                      <div class="staff-logs__content">{{trustHTML
                          item.formattedDetails
                        }}</div>
                    {{/if}}
                    {{#if item.useCustomModalForDetails}}
                      <DButton
                        class="staff-logs__show"
                        @action={{fn @state.showCustomDetailsModal item}}
                        @display="link"
                        @icon="circle-info"
                        @label="admin.logs.staff_actions.show_changes"
                      />
                    {{/if}}
                    {{#if item.useModalForDetails}}
                      <DButton
                        class="staff-logs__show"
                        @action={{fn @state.showDetailsModal item}}
                        @display="link"
                        @icon="circle-info"
                        @label="admin.logs.staff_actions.show"
                      />
                    {{/if}}
                    <LogContext @item={{item}} />
                  </div>
                </td>
              {{else}}
                <td class="d-table__cell --empty"></td>
              {{/if}}
              <td class="d-table__cell --when">
                <span class="sr-only">{{i18n
                    "admin.logs.staff_actions.when"
                  }}</span>
                {{dAgeWithTooltip item.created_at}}
              </td>
            </tr>
          {{/each}}
        </tbody>
      </table>
    </DLoadMore>
  {{else if (not @state.model.loadingMore)}}
    <DEmptyState
      class="staff-action-logs__empty"
      @icon="magnifying-glass"
      @identifier="staff-action-logs-empty"
      @title={{i18n "search.no_results"}}
    />
  {{/if}}
  <DConditionalLoadingSpinner @condition={{@state.model.loadingMore}} />
</template>;

export default AdminStaffActionLogs;
