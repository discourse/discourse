import { i18n } from "discourse-i18n";
import HeldMarkSelectExample from "../../examples/molecules/select/extensions/held-mark.gjs";
import heldMarkSelectSource from "../../examples/molecules/select/extensions/held-mark?source=file";
import OptionAttributesExtensionExample from "../../examples/molecules/select/extensions/option-attributes.gjs";
import optionAttributesExtensionSource from "../../examples/molecules/select/extensions/option-attributes?source=file";
import TextsExtensionExample from "../../examples/molecules/select/extensions/texts.gjs";
import textsExtensionSource from "../../examples/molecules/select/extensions/texts?source=file";
import StyleguideExample from "../../styleguide-example.gjs";

/** Selects changed by `d-select-extensions` registrations that the styleguide makes at boot. */
const SelectExtensions = <template>
  <StyleguideExample
    @code={{heldMarkSelectSource}}
    @description={{i18n
      "styleguide.sections.select.content.held_mark_description"
    }}
    @title={{i18n "styleguide.sections.select.content.held_mark_example"}}
    @tryThis={{i18n "styleguide.sections.select.content.held_mark_try_this"}}
  >
    <div class="select-examples__control"><HeldMarkSelectExample /></div>
  </StyleguideExample>

  <StyleguideExample
    @code={{textsExtensionSource}}
    @description={{i18n
      "styleguide.sections.select.extensions.texts_description"
    }}
    @title={{i18n "styleguide.sections.select.extensions.texts_example"}}
    @tryThis={{i18n "styleguide.sections.select.extensions.texts_try_this"}}
  >
    <div class="select-examples__control"><TextsExtensionExample /></div>
  </StyleguideExample>

  <StyleguideExample
    @code={{optionAttributesExtensionSource}}
    @description={{i18n
      "styleguide.sections.select.extensions.attributes_description"
    }}
    @title={{i18n "styleguide.sections.select.extensions.attributes_example"}}
    @tryThis={{i18n
      "styleguide.sections.select.extensions.attributes_try_this"
    }}
  >
    <div class="select-examples__control"><OptionAttributesExtensionExample
      /></div>
  </StyleguideExample>
</template>;

export default SelectExtensions;
