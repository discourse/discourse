import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import Form from "discourse/components/form";
import DSelectTag from "discourse/ui-kit/select/recipes/tags/d-select-tag";
import { i18n } from "discourse-i18n";
import CheckboxGroupExample from "../../examples/organisms/forms/checkbox-group.gjs";
import checkboxGroupSource from "../../examples/organisms/forms/checkbox-group?source=file";
import CodeExample from "../../examples/organisms/forms/code.gjs";
import codeSource from "../../examples/organisms/forms/code?source=file";
import CollectionExample from "../../examples/organisms/forms/collection.gjs";
import collectionSource from "../../examples/organisms/forms/collection?source=file";
import ColorExample from "../../examples/organisms/forms/color.gjs";
import colorSource from "../../examples/organisms/forms/color?source=file";
import ColorNamedExample from "../../examples/organisms/forms/color-named.gjs";
import colorNamedSource from "../../examples/organisms/forms/color-named?source=file";
import ColorPrefixHexExample from "../../examples/organisms/forms/color-prefix-hex.gjs";
import colorPrefixHexSource from "../../examples/organisms/forms/color-prefix-hex?source=file";
import ColorSwatchesExample from "../../examples/organisms/forms/color-swatches.gjs";
import colorSwatchesSource from "../../examples/organisms/forms/color-swatches?source=file";
import ComposerExample from "../../examples/organisms/forms/composer.gjs";
import composerSource from "../../examples/organisms/forms/composer?source=file";
import IconExample from "../../examples/organisms/forms/icon.gjs";
import iconSource from "../../examples/organisms/forms/icon?source=file";
import ImageExample from "../../examples/organisms/forms/image.gjs";
import imageSource from "../../examples/organisms/forms/image?source=file";
import InputExample from "../../examples/organisms/forms/input.gjs";
import inputSource from "../../examples/organisms/forms/input?source=file";
import InputGroupExample from "../../examples/organisms/forms/input-group.gjs";
import inputGroupSource from "../../examples/organisms/forms/input-group?source=file";
import QuestionExample from "../../examples/organisms/forms/question.gjs";
import questionSource from "../../examples/organisms/forms/question?source=file";
import RadioGroupExample from "../../examples/organisms/forms/radio-group.gjs";
import radioGroupSource from "../../examples/organisms/forms/radio-group?source=file";
import SelectExample from "../../examples/organisms/forms/select.gjs";
import selectSource from "../../examples/organisms/forms/select?source=file";
import TagChooserExample from "../../examples/organisms/forms/tag-chooser.gjs";
import tagChooserSource from "../../examples/organisms/forms/tag-chooser?source=file";
import TextareaExample from "../../examples/organisms/forms/textarea.gjs";
import textareaSource from "../../examples/organisms/forms/textarea?source=file";
import ToggleExample from "../../examples/organisms/forms/toggle.gjs";
import toggleSource from "../../examples/organisms/forms/toggle?source=file";
import StyleguideExample from "../../styleguide-example.gjs";
import StyleguideFilterChips from "../../styleguide-filter-chips.gjs";

const TagChooser = <template>
  {{! TODO (select-kit-replacement-cleanup) }}
  {{#if @siteSettings.enable_new_select_controls}}
    <Form as |form|>
      <form.Field
        @name="tags"
        @showOptional={{false}}
        @title={{i18n "tagging.tags"}}
        @type="custom"
        as |field|
      >
        <field.Control>
          <DSelectTag
            @describedBy={{field.describedBy}}
            @disabled={{field.disabled}}
            @id={{field.id}}
            @invalid={{if field.error true false}}
            @multiple={{true}}
            @onChange={{field.set}}
            @value={{field.value}}
          />
        </field.Control>
      </form.Field>
    </Form>
  {{else}}
    {{! TODO (select-kit-replacement-cleanup) }}
    <TagChooserExample />
  {{/if}}
</template>;

const INPUTS = [
  ["text", "Input", InputExample, inputSource],
  ["choice", "Question", QuestionExample, questionSource],
  ["choice", "Toggle", ToggleExample, toggleSource],
  ["text", "Composer", ComposerExample, composerSource],
  ["text", "Code", CodeExample, codeSource],
  ["text", "Textarea", TextareaExample, textareaSource],
  ["choice", "Select", SelectExample, selectSource],
  ["choice", "CheckboxGroup", CheckboxGroupExample, checkboxGroupSource],
  ["media", "Image", ImageExample, imageSource],
  ["media", "Icon", IconExample, iconSource],
  ["choice", "TagChooser", TagChooser, tagChooserSource],
  ["choice", "RadioGroup", RadioGroupExample, radioGroupSource],
  ["color", "Color", ColorExample, colorSource],
  ["color", "Color with swatches", ColorSwatchesExample, colorSwatchesSource],
  ["color", "Color with named colors", ColorNamedExample, colorNamedSource],
  [
    "color",
    "Color with # prefix in value",
    ColorPrefixHexExample,
    colorPrefixHexSource,
  ],
  ["group", "InputGroup", InputGroupExample, inputGroupSource],
  ["group", "Collection", CollectionExample, collectionSource],
].map(([type, title, component, code]) => ({ type, title, component, code }));

const TYPES = [...new Set(INPUTS.map(({ type }) => type))];

export default class FormsInputs extends Component {
  @tracked type = "all";

  get types() {
    return ["all", ...TYPES].map((id) => ({
      id,
      label: i18n(`styleguide.sections.forms.inputs.types.${id}`),
      count: this.inputsOfType(id).length,
    }));
  }

  get inputs() {
    return this.inputsOfType(this.type);
  }

  inputsOfType(type) {
    return INPUTS.filter((input) => type === "all" || input.type === type);
  }

  @action
  filter(type) {
    this.type = type;
  }

  <template>
    <StyleguideFilterChips
      @active={{this.type}}
      @ariaLabel={{i18n "styleguide.sections.forms.inputs.filter_label"}}
      @onChange={{this.filter}}
      @options={{this.types}}
    />

    {{#each this.inputs key="title" as |input|}}
      <StyleguideExample @code={{input.code}} @title={{input.title}}>
        <input.component @siteSettings={{@siteSettings}} />
      </StyleguideExample>
    {{/each}}
  </template>
}
