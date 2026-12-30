import GroupManageLogsRow from "discourse/components/group-manage-logs-row";
import hideApplicationFooter from "discourse/helpers/hide-application-footer";
import legacyPickOne from "discourse/lib/legacy-pick-one";
import UserChooser from "discourse/select-kit/components/user-chooser";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DDateTimeInputRange from "discourse/ui-kit/d-date-time-input-range";
import DFilterControls from "discourse/ui-kit/d-filter-controls";
import DLoadMore from "discourse/ui-kit/d-load-more";
import DSelectUser from "discourse/ui-kit/select/recipes/users/d-select-user";
import { i18n } from "discourse-i18n";

export default <template>
  {{#unless @controller.model.all_loaded}}
    {{hideApplicationFooter}}
  {{/unless}}

  <DFilterControls
    @additionalFiltersActive={{@controller.additionalFiltersActive}}
    @array={{@controller.model.logs}}
    @dropdownOptions={{@controller.actionOptions}}
    @filterDropdownsExpanded={{true}}
    @forceShowDropdownFilterToggle={{true}}
    @inputPlaceholder={{i18n "groups.manage.logs.filter_subject"}}
    @loading={{@controller.loading}}
    @noResultsMessage={{i18n "groups.manage.logs.no_results"}}
    @onDropdownFilterChange={{@controller.changeAction}}
    @onResetFilters={{@controller.resetFilters}}
    @onTextFilterChange={{@controller.changeSubject}}
  >
    <:additionalFilters>
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if @controller.siteSettings.enable_new_select_controls}}
        <DSelectUser
          class="group-manage-logs__user-filter"
          @clearMode="button"
          @id="group-logs-acting-user"
          @onChange={{legacyPickOne (fn @controller.changeUser "acting_user")}}
          @texts={{hash
            ariaLabel=(i18n "groups.manage.logs.acting_user")
            placeholder=(i18n "groups.manage.logs.acting_user")
          }}
          @value={{@controller.filters.acting_user}}
        />
        <DSelectUser
          class="group-manage-logs__user-filter"
          @clearMode="button"
          @id="group-logs-target-user"
          @onChange={{legacyPickOne (fn @controller.changeUser "target_user")}}
          @texts={{hash
            ariaLabel=(i18n "groups.manage.logs.target_user")
            placeholder=(i18n "groups.manage.logs.target_user")
          }}
          @value={{@controller.filters.target_user}}
        />
      {{else}}
        <UserChooser
          class="group-manage-logs__user-filter"
          @id="group-logs-acting-user"
          @onChange={{fn @controller.changeUser "acting_user"}}
          @options={{hash
            maximum=1
            closeOnChange=true
            headerAriaLabel=(i18n "groups.manage.logs.acting_user")
            none="groups.manage.logs.acting_user"
          }}
          @value={{@controller.filters.acting_user}}
        />
        <UserChooser
          class="group-manage-logs__user-filter"
          @id="group-logs-target-user"
          @onChange={{fn @controller.changeUser "target_user"}}
          @options={{hash
            maximum=1
            closeOnChange=true
            headerAriaLabel=(i18n "groups.manage.logs.target_user")
            none="groups.manage.logs.target_user"
          }}
          @value={{@controller.filters.target_user}}
        />
      {{/if}}
      <DDateTimeInputRange
        @from={{@controller.filters.from}}
        @onChange={{@controller.changeDateRange}}
        @showFromTime={{false}}
        @showToTime={{false}}
        @to={{@controller.filters.to}}
      />
    </:additionalFilters>

    <:content as |logs|>
      <DLoadMore
        @action={{@controller.loadMore}}
        @enabled={{not @controller.model.all_loaded}}
        @isLoading={{@controller.loading}}
      >
        <table class="d-table group-manage-logs">
          <thead class="d-table__header">
            <tr class="d-table__row">
              <th class="d-table__header-cell">{{i18n
                  "groups.manage.logs.action"
                }}</th>
              <th class="d-table__header-cell">{{i18n
                  "groups.manage.logs.acting_user"
                }}</th>
              <th class="d-table__header-cell">{{i18n
                  "groups.manage.logs.target_user"
                }}</th>
              <th class="d-table__header-cell">{{i18n
                  "groups.manage.logs.subject"
                }}</th>
              <th class="d-table__header-cell">{{i18n
                  "groups.manage.logs.when"
                }}</th>
              <th class="d-table__header-cell"><span class="sr-only">{{i18n
                    "groups.manage.logs.details"
                  }}</span></th>
            </tr>
          </thead>
          <tbody class="d-table__body">
            {{#each logs as |entry|}}
              <GroupManageLogsRow @log={{entry}} />
            {{/each}}
          </tbody>
        </table>
      </DLoadMore>
    </:content>
  </DFilterControls>

  <DConditionalLoadingSpinner @condition={{@controller.loading}} />
  {{#if @controller.showEmptyState}}
    <p>{{i18n "groups.empty.logs"}}</p>
  {{/if}}
</template>
