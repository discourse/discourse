import { concat } from "@ember/helper";
import { LinkTo } from "@ember/routing";
import { trustHTML } from "@ember/template";
import BotRoleKeyAuditLink from "discourse/admin/components/bot-role-key-audit-link";
import StaffActions from "discourse/admin/components/staff-actions";
import ComboBox from "discourse/select-kit/components/combo-box";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DDateTimeInputRange from "discourse/ui-kit/d-date-time-input-range";
import DLoadMore from "discourse/ui-kit/d-load-more";
import dAgeWithTooltip from "discourse/ui-kit/helpers/d-age-with-tooltip";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

export default <template>
  <div class="staff-action-logs-controls">
    <div class="staff-action-logs-controls__left">
      {{#if @controller.filtersExists}}
        <div class="staff-action-logs-filters">
          <DButton
            class="clear-filters filter btn-default"
            @action={{@controller.clearAllFilters}}
            @label="admin.logs.staff_actions.clear_filters"
          />
          {{#if @controller.actionFilter}}
            <DButton
              class="filter btn-default"
              @action={{fn @controller.clearFilter "actionFilter"}}
              @suffixIcon="xmark"
              @translatedLabel={{concat
                (i18n "admin.logs.action")
                ": "
                @controller.actionFilter
              }}
            />
          {{/if}}
          {{#if @controller.filters.acting_user}}
            <DButton
              class="filter btn-default staff-action-logs-filters__staff-user"
              @action={{fn @controller.clearFilter "acting_user"}}
              @suffixIcon="xmark"
              @translatedLabel={{concat
                (i18n "admin.logs.staff_actions.staff_user")
                ": "
                @controller.filters.acting_user
              }}
              @translatedTitle={{@controller.filters.acting_user}}
            />
          {{/if}}
          {{#if @controller.filters.target_user}}
            <DButton
              class="filter btn-default"
              @action={{fn @controller.clearFilter "target_user"}}
              @suffixIcon="xmark"
              @translatedLabel={{concat
                (i18n "admin.logs.staff_actions.target_user")
                ": "
                @controller.filters.target_user
              }}
            />
          {{/if}}
          {{#if @controller.filters.subject}}
            <DButton
              class="filter btn-default"
              @action={{fn @controller.clearFilter "subject"}}
              @suffixIcon="xmark"
              @translatedLabel={{concat
                (i18n "admin.logs.staff_actions.subject")
                ": "
                @controller.filters.subject
              }}
            />
          {{/if}}
        </div>
      {{else}}
        {{i18n "admin.logs.staff_actions.filter"}}
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if @controller.siteSettings.enable_new_select_controls}}
          <DSelect
            class="staff-action-logs-action-filter"
            @id="staff-action-logs-action-filter"
            @noneOption={{true}}
            @onChange={{@controller.filterActionIdChanged}}
            @options={{@controller.userHistoryActions}}
            @texts={{hash
              ariaLabel=(i18n "admin.logs.staff_actions.action_filter")
              noneLabel=(i18n "admin.logs.staff_actions.all")
            }}
            @value={{@controller.filterActionId}}
          />
        {{else}}
          <ComboBox
            @content={{@controller.userHistoryActions}}
            @id="staff-action-logs-action-filter"
            @onChange={{@controller.filterActionIdChanged}}
            @options={{hash none="admin.logs.staff_actions.all"}}
            @value={{@controller.filterActionId}}
          />
        {{/if}}
      {{/if}}

      <div class="date-filter-container">
        <DDateTimeInputRange
          @from={{@controller.startDate}}
          @onChange={{@controller.onChangeDateRange}}
          @showFromTime={{false}}
          @showToTime={{false}}
          @to={{@controller.endDate}}
        />
      </div>
    </div>

    <div class="staff-action-logs-controls__right">
      <DButton
        class="btn-default export-staff-action-logs"
        @action={{@controller.exportStaffActionLogs}}
        @icon="download"
        @label="admin.export_csv.button_text"
      />
    </div>
  </div>

  <div class="clearfix"></div>

  <StaffActions>
    <DLoadMore
      @action={{@controller.loadMore}}
      @isLoading={{@controller.initialModelLoading}}
    >
      {{#if @controller.model.content}}
        <table class="table staff-logs grid">
          <thead>
            <th>{{i18n "admin.logs.staff_actions.staff_user"}}</th>
            <th>{{i18n "admin.logs.action"}}</th>
            <th>{{i18n "admin.logs.staff_actions.subject"}}</th>
            <th>{{i18n "admin.logs.staff_actions.when"}}</th>
            <th>{{i18n "admin.logs.staff_actions.details"}}</th>
            <th>{{i18n "admin.logs.staff_actions.context"}}</th>
          </thead>
          <tbody>
            {{#each @controller.model.content as |item|}}
              <tr class="admin-list-item" data-user-history-id={{item.id}}>
                <td class="staff-users">
                  <div class="staff-user">
                    {{#if item.acting_user}}
                      <LinkTo @model={{item.acting_user}} @route="adminUser">
                        {{dAvatar item.acting_user imageSize="tiny"}}
                      </LinkTo>
                      <DButton
                        class="staff-user__filter"
                        @action={{fn
                          @controller.filterByStaffUser
                          item.acting_user
                        }}
                        @display="link"
                        @translatedLabel={{item.acting_user.username}}
                        @translatedTitle={{item.acting_user.username}}
                      />
                    {{else}}
                      <span
                        class="deleted-user"
                        title={{i18n "admin.user.deleted"}}
                      >
                        {{dIcon "trash-can"}}
                      </span>
                    {{/if}}
                  </div>
                </td>
                <td class="col value action">
                  <a
                    href
                    {{on "click" (fn @controller.filterByAction item)}}
                  >{{item.actionName}}</a>
                </td>
                <td class="col value subject">
                  <div class="subject">
                    {{#if item.target_user}}
                      <LinkTo
                        @model={{item.target_user}}
                        @route="adminUser"
                      >{{dAvatar item.target_user imageSize="tiny"}}</LinkTo>
                      <a
                        href
                        {{on
                          "click"
                          (fn @controller.filterByTargetUser item.target_user)
                        }}
                      >{{item.target_user.username}}</a>
                    {{/if}}
                    {{#if item.subject}}
                      <a
                        href
                        title={{item.subject}}
                        {{on
                          "click"
                          (fn @controller.filterBySubject item.subject)
                        }}
                      >{{item.subject}}</a>
                    {{/if}}
                  </div>
                </td>
                <td class="col value created-at">{{dAgeWithTooltip
                    item.created_at
                  }}</td>
                <td
                  class="col value details
                    {{if
                      (eq item.action_name 'api_key_update')
                      '--api-key-update'
                    }}"
                >
                  <div>
                    {{trustHTML item.formattedDetails}}
                    {{#if item.useCustomModalForDetails}}
                      <a
                        href
                        {{on
                          "click"
                          (fn @controller.showCustomDetailsModal item)
                        }}
                      >{{dIcon "circle-info"}}
                        {{i18n "admin.logs.staff_actions.show"}}</a>
                    {{/if}}
                    {{#if item.useModalForDetails}}
                      <a
                        href
                        {{on "click" (fn @controller.showDetailsModal item)}}
                      >{{dIcon "circle-info"}}
                        {{i18n "admin.logs.staff_actions.show"}}</a>
                    {{/if}}
                  </div>
                </td>
                <td class="col value context">
                  {{#if item.bot_role_key_audit}}
                    <div class="staff-actions__key-audit">{{item.context}}</div>
                    {{#if item.bot_role_key_audit.count}}
                      <BotRoleKeyAuditLink
                        @audit={{item.bot_role_key_audit}}
                      >{{i18n
                          "admin.bot_roles.view_audited_keys"
                        }}</BotRoleKeyAuditLink>
                    {{/if}}
                  {{else if (@controller.showHtmlSafeContext item)}}
                    {{trustHTML item.context}}
                  {{else}}
                    {{item.context}}
                  {{/if}}
                </td>
              </tr>
            {{/each}}
          </tbody>
        </table>
      {{else if (not @controller.model.loadingMore)}}
        {{i18n "search.no_results"}}
      {{/if}}
      <DConditionalLoadingSpinner
        @condition={{@controller.model.loadingMore}}
      />
    </DLoadMore>
  </StaffActions>
</template>
