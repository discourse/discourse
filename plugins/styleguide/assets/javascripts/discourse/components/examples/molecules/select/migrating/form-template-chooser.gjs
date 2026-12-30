import Component from "@glimmer/component";
import FormTemplateChooserControl from "discourse/select-kit/components/form-template-chooser";
import DSelectFormTemplate from "discourse/ui-kit/select/recipes/form-templates/d-select-form-template";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection } from "./support.js";

const FormTemplateChooser = comparisonControl(FormTemplateChooserControl);

export default class FormTemplateChooserPair extends Component {
  legacy = new DemoSelection([]);
  current = new DemoSelection([]);

  <template>
    <StyleguideSelectPair
      @legacyName="FormTemplateChooser"
      @legacyValue={{this.legacy.value}}
      @name="DSelectFormTemplate"
      @value={{this.current.value}}
    >
      <:legacy>
        <FormTemplateChooser
          @onChange={{this.legacy.update}}
          @value={{this.legacy.value}}
        />
      </:legacy>
      <:current>
        <DSelectFormTemplate
          @multiple={{true}}
          @onChange={{this.current.update}}
          @value={{this.current.value}}
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
