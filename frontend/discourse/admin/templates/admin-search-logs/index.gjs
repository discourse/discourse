import { fn, hash } from "@ember/helper";
import { LinkTo } from "@ember/routing";
import ComboBox from "discourse/select-kit/components/combo-box";
import PeriodChooser from "discourse/select-kit/components/period-chooser";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DSelect from "discourse/ui-kit/select/d-select";
import DSelectPeriod from "discourse/ui-kit/select/recipes/periods/d-select-period";
import { i18n } from "discourse-i18n";

export default <template>
  <div class="admin-title search-logs-title">
    {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
    {{#if @controller.siteSettings.enable_new_select_controls}}
      <DSelectPeriod
        @onChange={{fn (mut @controller.period)}}
        @value={{@controller.period}}
      />
    {{else}}
      <PeriodChooser
        @onChange={{fn (mut @controller.period)}}
        @period={{@controller.period}}
      />
    {{/if}}
    {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
    {{#if @controller.siteSettings.enable_new_select_controls}}
      <DSelect
        class="search-logs-filter"
        @clearMode="never"
        @onChange={{fn (mut @controller.searchType)}}
        @options={{@controller.searchTypeOptions}}
        @texts={{hash ariaLabel=(i18n "admin.logs.search_logs.search_type")}}
        @value={{@controller.searchType}}
        @variant="static"
      />
    {{else}}
      <ComboBox
        class="search-logs-filter"
        @content={{@controller.searchTypeOptions}}
        @onChange={{fn (mut @controller.searchType)}}
        @value={{@controller.searchType}}
      />
    {{/if}}
  </div>

  <DConditionalLoadingSpinner @condition={{@controller.loading}}>
    {{#if @controller.model.length}}

      <table class="search-logs-list grid">
        <thead>
          <th class="col heading term">{{i18n
              "admin.logs.search_logs.term"
            }}</th>
          <th class="col heading">{{i18n
              "admin.logs.search_logs.searches"
            }}</th>
          <th class="col heading">{{i18n
              "admin.logs.search_logs.click_through_rate"
            }}</th>
        </thead>
        <tbody>
          {{#each @controller.model as |item|}}
            <tr class="admin-list-item">
              <td class="col term">
                <LinkTo
                  class="test"
                  @query={{hash term=item.term period=@controller.period}}
                  @route="adminSearchLogs.term"
                >
                  {{item.term}}
                </LinkTo>
              </td>
              <td class="col"><div class="label">{{i18n
                    "admin.logs.search_logs.searches"
                  }}</div>{{item.searches}}</td>
              <td class="col"><div class="label">{{i18n
                    "admin.logs.search_logs.click_through_rate"
                  }}</div>{{item.ctr}}%</td>
            </tr>
          {{/each}}
        </tbody>
      </table>

    {{else}}
      {{i18n "search.no_results"}}
    {{/if}}
  </DConditionalLoadingSpinner>
</template>
