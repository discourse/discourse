import DButton from "discourse/ui-kit/d-button";

const SidebarSectionHeader = <template>
  {{#if @collapsable}}
    <DButton
      aria-controls={{@sidebarSectionContentId}}
      aria-expanded={{if @isExpanded "true" "false"}}
      aria-owns={{@sidebarSectionContentId}}
      class="sidebar-section-header sidebar-section-header-collapsable btn-transparent"
      data-sidebar-keep-open
      role="treeitem"
      @action={{@toggleSectionDisplay}}
      @forwardEvent={{true}}
      @title="sidebar.toggle_section"
    >
      {{yield}}
    </DButton>
  {{else}}
    <span
      aria-owns={{@sidebarSectionContentId}}
      class="sidebar-section-header"
      role="treeitem"
    >
      {{yield}}
    </span>
  {{/if}}
</template>;

export default SidebarSectionHeader;
