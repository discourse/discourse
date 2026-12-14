import Component from "@glimmer/component";
import { service } from "discourse/lib/service";
import { i18n } from "discourse-i18n";
import SidebarStateService from "discourse/services/sidebar-state";

export default class FilterNoResults extends Component {
  @service(() => SidebarStateService) sidebarState;

  get shouldDisplay() {
    if (this.args.sections?.length !== 0) {
      return false;
    }
    return this.sidebarState.currentPanel.filterable || !!this.args.emptyState;
  }

  get message() {
    const { currentPanel, filter } = this.sidebarState;
    if (this.args.emptyState) {
      return this.args.emptyState;
    }
    return {
      title: i18n("sidebar.no_results.title"),
      description: currentPanel.filterNoResultsDescription(filter),
    };
  }

  <template>
    {{#if this.shouldDisplay}}
      <div class="sidebar-no-results">
        {{#let this.message as |message|}}
          <h4 class="sidebar-no-results__title">{{message.title}}</h4>
          {{#if message.description}}
            <p
              class="sidebar-no-results__description"
            >{{message.description}}</p>
          {{/if}}
        {{/let}}
      </div>
    {{/if}}
  </template>
}
