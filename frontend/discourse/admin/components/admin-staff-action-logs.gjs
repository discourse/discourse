import { LinkTo } from "@ember/routing";
import { trustHTML } from "@ember/template";
import BotRoleKeyAuditLink from "discourse/admin/components/bot-role-key-audit-link";
import adminPageRouteName from "discourse/admin/helpers/admin-page-route-name";
import ComboBox from "discourse/select-kit/components/combo-box";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DDateTimeInputRange from "discourse/ui-kit/d-date-time-input-range";
import DLoadMore from "discourse/ui-kit/d-load-more";
import DPageHeaderActions from "discourse/ui-kit/d-page-header-actions";
import dAgeWithTooltip from "discourse/ui-kit/helpers/d-age-with-tooltip";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelect from "discourse/ui-kit/select/d-select";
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
    <LinkTo @model={{@user}} @route={{adminPageRouteName "adminUser"}}>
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

// The staff action logs list with its filters and date range, or with the
// `filters` block instead. `@state` holds the logs, filters and dates and
// their actions.
const AdminStaffActionLogs = <template>
  {{#if (has-block "filters")}}
    {{yield to="filters"}}
  {{else}}
    <div class="staff-action-logs-controls">
      {{#if @state.filtersExists}}
        <div
          class="staff-action-logs-controls__filters staff-action-logs-filters"
        >
          <DButton
            class="clear-filters filter btn-default"
            @action={{@state.resetFilters}}
            @label="admin.logs.staff_actions.clear_filters"
          />
          {{#each @state.activeFilters as |filter|}}
            <DButton
              class="filter btn-default"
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
      {{else}}
        <div class="staff-action-logs-controls__filters">
          {{i18n "admin.logs.staff_actions.filter"}}
          {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
          {{#if @state.siteSettings.enable_new_select_controls}}
            <DSelect
              class="staff-action-logs-action-filter"
              @id="staff-action-logs-action-filter"
              @noneOption={{true}}
              @onChange={{@state.filterActionIdChanged}}
              @options={{@state.userHistoryActions}}
              @texts={{hash
                ariaLabel=(i18n "admin.logs.staff_actions.action_filter")
                noneLabel=(i18n "admin.logs.staff_actions.all")
              }}
            />
          {{else}}
            <ComboBox
              @content={{@state.userHistoryActions}}
              @id="staff-action-logs-action-filter"
              @onChange={{@state.filterActionIdChanged}}
              @options={{hash none="admin.logs.staff_actions.all"}}
            />
          {{/if}}
        </div>
      {{/if}}

      <DDateTimeInputRange
        class="staff-action-logs-controls__dates"
        @from={{@state.startDate}}
        @onChange={{@state.onChangeDateRange}}
        @showFromTime={{false}}
        @showToTime={{false}}
        @to={{@state.endDate}}
      />

      <DPageHeaderActions>
        <:default as |actions|>
          <actions.Default
            class="export-staff-action-logs"
            @action={{@state.exportStaffActionLogs}}
            @icon="download"
            @label="admin.export_csv.button_text"
          />
        </:default>
        <:inPlace>
          <DButton
            class="btn-default export-staff-action-logs"
            @action={{@state.exportStaffActionLogs}}
            @icon="download"
            @label="admin.export_csv.button_text"
          />
        </:inPlace>
      </DPageHeaderActions>
    </div>
  {{/if}}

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
    {{i18n "search.no_results"}}
  {{/if}}
  <DConditionalLoadingSpinner @condition={{@state.model.loadingMore}} />
</template>;

export default AdminStaffActionLogs;
