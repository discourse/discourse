import DButton from "discourse/ui-kit/d-button";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";

const SidebarSectionHeader = <template>
  {{#if @href}}
    <a
      aria-controls={{if @isExpanded @sidebarSectionContentId}}
      aria-expanded={{if @isExpanded "true" "false"}}
      class={{dConcatClass
        "sidebar-section-header"
        "sidebar-section-header-link"
        (if @isActive "active")
      }}
      data-link-name={{@linkName}}
      data-sidebar-keep-open={{if @keepOpen "true"}}
      href={{@href}}
      {{on "click" @onLinkClick}}
    >
      {{yield}}
    </a>
  {{else if @collapsable}}
    <DButton
      aria-controls={{@sidebarSectionContentId}}
      aria-expanded={{if @isExpanded "true" "false"}}
      class="sidebar-section-header sidebar-section-header-collapsable btn-transparent"
      data-sidebar-keep-open
      @action={{@toggleSectionDisplay}}
      @forwardEvent={{true}}
      @title="sidebar.toggle_section"
    >
      {{yield}}
    </DButton>
  {{else}}
    <span class="sidebar-section-header">
      {{yield}}
    </span>
  {{/if}}
</template>;

export default SidebarSectionHeader;
