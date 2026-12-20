import AdminFeatureShell from "discourse/admin/components/admin-feature-shell";
import AdminReport from "discourse/admin/components/admin-report";
import BackButton from "discourse/components/back-button";
import routeAction from "discourse/helpers/route-action";

export default <template>
  <div class="admin-container admin-config-page__main-area">
    <AdminFeatureShell as |inFeature|>
      {{#if (or (not inFeature) @controller.returnsToDashboard)}}
        <BackButton
          @label={{@controller.backLink.label}}
          @models={{@controller.backLink.models}}
          @query={{@controller.backLink.query}}
          @route={{@controller.backLink.route}}
        />
      {{/if}}
      <div class="admin-container admin-config-page__main-area">
        <div class="admin-config-area">
          <AdminReport
            @dataSourceName={{@controller.model.type}}
            @filters={{@controller.model}}
            @onRefresh={{routeAction "onParamsChange"}}
            @reportOptions={{@controller.reportOptions}}
            @showDashboardToggle={{@controller.currentUser.admin}}
            @showDescriptionInTooltip={{false}}
            @showFilteringUI={{true}}
            @showRelatedItems={{@controller.currentUser.admin}}
          />
        </div>
      </div>
    </AdminFeatureShell>
  </div>
</template>
