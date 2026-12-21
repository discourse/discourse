import AdminReport from "discourse/admin/components/admin-report";
import BackButton from "discourse/components/back-button";
import routeAction from "discourse/helpers/route-action";

export default <template>
  {{#unless @hideBackButton}}
    <BackButton
      @label={{@controller.backLink.label}}
      @models={{@controller.backLink.models}}
      @query={{@controller.backLink.query}}
      @route={{@controller.backLink.route}}
    />
  {{/unless}}
  <div class="admin-container admin-config-page__main-area">
    <div class="admin-config-area">
      <AdminReport
        @dataSourceName={{@controller.model.type}}
        @filters={{@controller.model}}
        @onRefresh={{routeAction "onParamsChange"}}
        @reportOptions={{@controller.reportOptions}}
        @showDashboardToggle={{@showDashboardToggle}}
        @showDescriptionInTooltip={{false}}
        @showFilteringUI={{true}}
        @showRelatedItems={{@controller.currentUser.admin}}
      />
    </div>
  </div>
</template>
