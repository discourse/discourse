import DHorizontalOverflowNav from "discourse/ui-kit/d-horizontal-overflow-nav";
import DNavItem from "discourse/ui-kit/d-nav-item";
import { i18n } from "discourse-i18n";

const ROUTE_PREFIX = "adminPlugins.show.discourse-workflows.edit";

const TABS = [
  {
    id: "workflow",
    label: "discourse_workflows.tabs.workflow",
    route: `${ROUTE_PREFIX}.index`,
    currentWhen: `${ROUTE_PREFIX}.index ${ROUTE_PREFIX}.node`,
  },
  {
    id: "executions",
    label: "discourse_workflows.tabs.executions",
    route: `${ROUTE_PREFIX}.executions`,
  },
  {
    id: "variables",
    label: "discourse_workflows.tabs.workflow_variables",
    route: `${ROUTE_PREFIX}.variables`,
  },
  {
    id: "versions",
    label: "discourse_workflows.tabs.versions",
    route: `${ROUTE_PREFIX}.versions`,
  },
  {
    id: "settings",
    label: "discourse_workflows.tabs.settings",
    route: `${ROUTE_PREFIX}.settings`,
  },
];

// A workflow that is not saved yet has no routes to link to, so its tabs
// switch local state through @activeTab and @onSelect instead.
export default <template>
  <div class="workflows-show-nav">
    <DHorizontalOverflowNav>
      {{#each TABS as |tab|}}
        {{#if @onSelect}}
          <li class={{if (eq tab.id @activeTab) "active"}}>
            <button
              class={{if (eq tab.id @activeTab) "active"}}
              type="button"
              {{on "click" (fn @onSelect tab.id)}}
            >{{i18n tab.label}}</button>
          </li>
        {{else}}
          <DNavItem
            @currentWhen={{tab.currentWhen}}
            @label={{tab.label}}
            @route={{tab.route}}
          />
        {{/if}}
      {{/each}}
    </DHorizontalOverflowNav>
  </div>
</template>
