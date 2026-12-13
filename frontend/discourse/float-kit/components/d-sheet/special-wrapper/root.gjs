import Component from "@glimmer/component";
import { capabilities } from "discourse/services/capabilities";
import mergeSheetAttributes from "../../../modifiers/merge-sheet-attributes.js";
import { scrollTrapModifier } from "../scroll-trap-modifier.js";

const DefaultTag = <template>
  <div ...attributes>{{yield}}</div>
</template>;

export default class DSheetSpecialWrapperRoot extends Component {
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
