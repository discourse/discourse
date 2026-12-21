import AdminFeatureShell from "discourse/admin/components/admin-feature-shell";
import AdminReport from "discourse/admin/components/admin-report";
import BackButton from "discourse/components/back-button";
import routeAction from "discourse/helpers/route-action";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";

export default <template>
  <div class="admin-container admin-config-page__main-area">
    <AdminFeatureShell as |inFeature|>
      {{#let
        (or (not inFeature) @controller.returnsToDashboard)
        as |showBackButton|
      }}
        {{#if showBackButton}}
          <BackButton
            @label={{@controller.backLink.label}}
            @models={{@controller.backLink.models}}
            @query={{@controller.backLink.query}}
            @route={{@controller.backLink.route}}
          />
        {{/if}}
        {{! Spaced from the back button; in a feature tab without one, the
          tab's layout owns the space above the report. }}
        <div
          class={{dConcatClass
            "admin-config-page__main-area"
            (if showBackButton "admin-container")
          }}
        >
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
      {{/let}}
    </AdminFeatureShell>
  </div>
</template>
