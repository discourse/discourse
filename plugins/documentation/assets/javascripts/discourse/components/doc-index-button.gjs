import Component from "@glimmer/component";
import { service } from "@ember/service";
import DButton from "discourse/ui-kit/d-button";
import { SIDEBAR_DOCS_PANEL } from "../services/doc-category-sidebar.js";

export default class DocIndexButton extends Component {
  @service docCategorySidebar;
  @service mobileTabBar;

  <template>
    {{#if this.docCategorySidebar.isEnabled}}
      <DButton
        class="btn-default doc-index-button"
        @action={{this.mobileTabBar.toggleMenu}}
        @actionParam={{SIDEBAR_DOCS_PANEL}}
        @ariaExpanded={{eq this.mobileTabBar.openMenuPanelKey SIDEBAR_DOCS_PANEL}}
        @ariaLabel="documentation.sidebar.index_label"
        @icon="book"
        @label="documentation.sidebar.index"
      />
    {{/if}}
  </template>
}
