import Component from "@glimmer/component";
import { service } from "@ember/service";
import BackToForum from "discourse/components/sidebar/back-to-forum";
import Search from "discourse/components/sidebar/search";
import Filter from "./filter.gjs";
import FilterNoResults from "./filter-no-results.gjs";
import ToggleAllSections from "./toggle-all-sections.gjs";

function visibleSections(sections) {
  return sections.flatMap((section) =>
    section.displaySection === false
      ? []
      : [section, ...visibleSections(section.childSections)]
  );
}

export default class PanelHeader extends Component {
  @service sidebarState;

  get panel() {
    return this.args.panel ?? this.sidebarState.currentPanel;
  }

  get shouldDisplay() {
    return this.panel.displayHeader;
  }

  get sections() {
    return visibleSections(this.args.sections);
  }

  get emptyState() {
    if (
      this.args.filteredSections?.length === 0 &&
      !this.sidebarState.filter?.trim()
    ) {
      return this.panel.emptyState;
    }
  }

  <template>
    {{#if this.shouldDisplay}}
      <div class="sidebar-panel-header">
        {{#unless this.emptyState}}
          <div class="sidebar-panel-header__row">
            <BackToForum />
            {{#if this.panel.canToggleAllSections}}
              <ToggleAllSections @sections={{this.sections}} />
            {{/if}}
          </div>
          <div class="sidebar-panel-header__row">
            <Search />
            <Filter />
          </div>
        {{/unless}}
        <FilterNoResults
          @emptyState={{this.emptyState}}
          @sections={{@filteredSections}}
        />
      </div>
    {{/if}}
  </template>
}
