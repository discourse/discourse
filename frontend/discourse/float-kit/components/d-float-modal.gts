import type { TemplateOnlyComponent } from "@ember/component/template-only";
import { concat } from "@ember/helper";
import type FloatKitInstance from "discourse/float-kit/lib/float-kit-instance";
import FloatKitNotifyPositioned from "discourse/float-kit/modifiers/notify-positioned";
import DModal from "discourse/ui-kit/d-modal";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";

interface DFloatModalSignature {
  Args: {
    /** The float instance to render. */
    instance: FloatKitInstance;

    /** Whether to focus the content when the modal opens. Defaults to `true`. */
    autofocus?: boolean;

    /** A class added to the modal element. */
    mainClass?: string;

    /** Whether to render in place instead of into the modal container. */
    inline?: boolean;
  };
  Blocks: {
    /** The float content. */
    default: [];
  };
}

/**
 * The mobile counterpart of `DFloatBody`: renders a float's content in a modal
 * sheet, with the grip that hints at swiping down to close. It is shared by
 * `DMenu` and `DInlineFloat`, so a menu looks the same on mobile however it was
 * opened.
 */
const DFloatModal: TemplateOnlyComponent<DFloatModalSignature> = <template>
  <DModal
    aria-label={{unless
      @instance.options.ariaLabelledBy
      @instance.options.ariaLabel
    }}
    aria-labelledby={{@instance.options.ariaLabelledBy}}
    class={{dConcatClass
      "fk-d-menu-modal"
      (concat @instance.options.identifier "-content")
      @mainClass
    }}
    data-content
    data-identifier={{@instance.options.identifier}}
    @autofocus={{@autofocus}}
    @closeModal={{@instance.close}}
    @hideHeader={{true}}
    @inline={{@inline}}
    {{FloatKitNotifyPositioned @instance}}
  >
    <div aria-hidden="true" class="fk-d-menu-modal__grip"></div>
    {{yield}}
  </DModal>
</template>;

export default DFloatModal;
