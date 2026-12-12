import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import SectionLabel from "./section-label.gjs";
import SectionLinkPrefix from "./section-link-prefix.gjs";

const MoreSectionTrigger = <template>
  <button
    ...attributes
    aria-haspopup="menu"
    class="sidebar-section-link sidebar-row"
    role="treeitem"
    type="button"
  >
    <SectionLinkPrefix
      @prefixCSSClass={{@prefixCSSClass}}
      @prefixType={{or @prefixType "icon"}}
      @prefixValue={{or @prefixValue "ellipsis-vertical"}}
    />

    <SectionLabel>{{or @text (i18n "sidebar.more")}}</SectionLabel>

    {{#if @suffixValue}}
      <span
        class={{dConcatClass
          "sidebar-section-link-suffix"
          @suffixType
          @suffixCSSClass
        }}
      >
        {{#if (eq @suffixType "icon")}}
          {{dIcon @suffixValue}}
        {{/if}}
      </span>
    {{/if}}
  </button>
</template>;

export default MoreSectionTrigger;
