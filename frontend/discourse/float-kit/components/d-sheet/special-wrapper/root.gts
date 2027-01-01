import Component from "@glimmer/component";
import type { TemplateOnlyComponent } from "@ember/component/template-only";
import type { ComponentLike } from "@glint/template";
import { capabilities } from "discourse/services/capabilities";
import mergeSheetAttributes from "../../../modifiers/merge-sheet-attributes.ts";
import type Controller from "../controller.ts";
import { scrollTrapModifier } from "../scroll-trap-modifier.ts";

interface TagSignature {
  Element: HTMLDivElement;
  Blocks: { default: [] };
}

const DefaultTag: TemplateOnlyComponent<TagSignature> = <template>
  <div ...attributes>{{yield}}</div>
</template>;

export default class DSheetSpecialWrapperRoot extends Component<
  TagSignature & {
    Args: {
      /** Use the sheet content tag in place of a plain div. */
      tag?: ComponentLike<TagSignature>;
      /** Select the scroll trap axis for this sheet. */
      sheet: Controller;
    };
  }
> {
  active = capabilities.isWebKit;

  get tag() {
    return this.args.tag ?? DefaultTag;
  }

  get scrollAxisClass() {
    const tracks = this.args.sheet?.tracks;
    return tracks === "left" || tracks === "right" || tracks === "horizontal"
      ? "scroll-vertical"
      : "scroll-horizontal";
  }

  <template>
    <this.tag
      ...attributes
      {{scrollTrapModifier this.active}}
      {{mergeSheetAttributes
        "scroll-trap-root"
        "special-wrapper-root"
        "scroll-trap-marker"
        "scroll-trap-end"
        this.scrollAxisClass
        (if this.active "scroll-trap-active" "scroll-trap-inactive")
        "scroll-trap-optimised"
      }}
    >
      {{yield}}
    </this.tag>
  </template>
}
