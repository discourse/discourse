import { on } from "@ember/modifier";
import DButton from "discourse/ui-kit/d-button";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import dScrollIntoView from "discourse/ui-kit/modifiers/d-scroll-into-view";
import { i18n } from "discourse-i18n";

const SidebarSectionHeader = <template>
  {{#if @href}}
    <a
      aria-current={{if @isCurrent "page"}}
      class={{dConcatClass
        "sidebar-section-header sidebar-section-header-link"
        (if @isActive "active")
      }}
      data-link-name={{@linkName}}
      href={{@href}}
      {{(if @onClick (modifier on "click" @onClick))}}
      {{dScrollIntoView
        (and @scrollIntoView @isCurrent)
        (hash behavior="auto")
      }}
    >
      {{yield}}
    </a>
    {{#if @collapsable}}
      <DButton
        aria-controls={{if @isExpanded @sidebarSectionContentId}}
        aria-expanded={{if @isExpanded "true" "false"}}
        class="sidebar-section-header-toggle btn-transparent"
        data-sidebar-keep-open
        @action={{@toggleSectionDisplay}}
        @forwardEvent={{true}}
        @translatedAriaLabel={{i18n "sidebar.toggle_named_section" name=@name}}
      >
        {{dIcon (if @isExpanded "angle-up" "angle-down")}}
      </DButton>
    {{/if}}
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
