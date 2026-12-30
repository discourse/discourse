import { i18n } from "discourse-i18n";
import HeldMarkSelectExample from "../../examples/molecules/select/extensions/held-mark.gjs";
import heldMarkSelectSource from "../../examples/molecules/select/extensions/held-mark?source=file";
import heldMarkExtensionSource from "../../examples/molecules/select/extensions/held-mark-extension?source=file";
import OptionAttributesExtensionExample from "../../examples/molecules/select/extensions/option-attributes.gjs";
import optionAttributesSelectSource from "../../examples/molecules/select/extensions/option-attributes?source=file";
import optionAttributesExtensionSource from "../../examples/molecules/select/extensions/option-attributes-extension?source=file";
import TextsExtensionExample from "../../examples/molecules/select/extensions/texts.gjs";
import textsSelectSource from "../../examples/molecules/select/extensions/texts?source=file";
import textsExtensionSource from "../../examples/molecules/select/extensions/texts-extension?source=file";
import StyleguideExample from "../../styleguide-example.gjs";

/**
 * The extension first, then the select it reaches.
 *
 * @param {string} extension - the extension module's source.
 * @param {string} callSite - the example component's source.
 * @returns {Array<{label: string, code: string}>}
 */
const codeParts = (extension, callSite) => [
  {
    label: i18n("styleguide.sections.select.extensions.code_extension"),
    code: extension,
  },
  {
    label: i18n("styleguide.sections.select.extensions.code_call_site"),
    code: callSite,
  },
];

/** Selects changed by `d-select-extensions` registrations that the styleguide makes at boot. */
const SelectExtensions = <template>
  <StyleguideExample
    @code={{codeParts heldMarkExtensionSource heldMarkSelectSource}}
    @description={{i18n
      "styleguide.sections.select.content.held_mark_description"
    }}
    @title={{i18n "styleguide.sections.select.content.held_mark_example"}}
    @tryThis={{i18n "styleguide.sections.select.content.held_mark_try_this"}}
  >
    <div class="select-examples__control"><HeldMarkSelectExample /></div>
  </StyleguideExample>

  <StyleguideExample
    @code={{codeParts textsExtensionSource textsSelectSource}}
    @description={{i18n
      "styleguide.sections.select.extensions.texts_description"
    }}
    @title={{i18n "styleguide.sections.select.extensions.texts_example"}}
    @tryThis={{i18n "styleguide.sections.select.extensions.texts_try_this"}}
  >
    <div class="select-examples__control"><TextsExtensionExample /></div>
  </StyleguideExample>

  <StyleguideExample
    @code={{codeParts
      optionAttributesExtensionSource
      optionAttributesSelectSource
    }}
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
