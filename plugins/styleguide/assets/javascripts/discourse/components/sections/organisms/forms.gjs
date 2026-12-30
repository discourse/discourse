import Component from "@glimmer/component";
import { i18n } from "discourse-i18n";
import AlertExample from "../../examples/organisms/forms/alert.gjs";
import alertSource from "../../examples/organisms/forms/alert?source=file";
import HorizontalExample from "../../examples/organisms/forms/horizontal.gjs";
import horizontalSource from "../../examples/organisms/forms/horizontal?source=file";
import MultilineExample from "../../examples/organisms/forms/multiline.gjs";
import multilineSource from "../../examples/organisms/forms/multiline?source=file";
import RowColExample from "../../examples/organisms/forms/row-col.gjs";
import rowColSource from "../../examples/organisms/forms/row-col?source=file";
import SectionExample from "../../examples/organisms/forms/section.gjs";
import sectionSource from "../../examples/organisms/forms/section?source=file";
import CustomExample from "../../examples/organisms/forms/validation/custom.gjs";
import customSource from "../../examples/organisms/forms/validation/custom?source=file";
import DateExample from "../../examples/organisms/forms/validation/date.gjs";
import dateSource from "../../examples/organisms/forms/validation/date?source=file";
import LengthExample from "../../examples/organisms/forms/validation/length.gjs";
import lengthSource from "../../examples/organisms/forms/validation/length?source=file";
import NumberExample from "../../examples/organisms/forms/validation/number.gjs";
import numberSource from "../../examples/organisms/forms/validation/number?source=file";
import RequiredExample from "../../examples/organisms/forms/validation/required.gjs";
import requiredSource from "../../examples/organisms/forms/validation/required?source=file";
import UrlExample from "../../examples/organisms/forms/validation/url.gjs";
import urlSource from "../../examples/organisms/forms/validation/url?source=file";
import StyleguideExample from "../../styleguide-example.gjs";
import StyleguideSubnav from "../../styleguide-subnav.gjs";
import FormsGuide from "./forms-guide.gjs";
import FormsInputs from "./forms-inputs.gjs";

const VIEWS = ["guide", "inputs", "layout", "validation"];

export default class Forms extends Component {
  get view() {
    return VIEWS.includes(this.args.group) ? this.args.group : VIEWS[0];
  }

  get views() {
    return VIEWS.map((id) => ({
      id,
      title: i18n(`styleguide.sections.forms.views.${id}`),
    }));
  }

  <template>
    <StyleguideSubnav
      class="--views"
      @activeId={{this.view}}
      @ariaLabel={{i18n "styleguide.sections.forms.views.aria_label"}}
      @groups={{this.views}}
      @section={{@section}}
    />

    {{#if (eq this.view "layout")}}
      <StyleguideExample @code={{sectionSource}} @title="Section">
        <SectionExample />
      </StyleguideExample>

      <StyleguideExample @code={{horizontalSource}} @title="Horizontal layout">
        <HorizontalExample />
      </StyleguideExample>

      <StyleguideExample @code={{alertSource}} @title="Alert">
        <AlertExample />
      </StyleguideExample>

      <StyleguideExample @code={{rowColSource}} @title="Row/Col">
        <RowColExample />
      </StyleguideExample>

      <StyleguideExample @code={{multilineSource}} @title="Multiline">
        <MultilineExample />
      </StyleguideExample>
    {{else if (eq this.view "validation")}}
      <StyleguideExample @code={{requiredSource}} @title="Required">
        <RequiredExample />
      </StyleguideExample>

      <StyleguideExample @code={{lengthSource}} @title="Length">
        <LengthExample />
      </StyleguideExample>

      <StyleguideExample @code={{numberSource}} @title="Number range">
        <NumberExample />
      </StyleguideExample>

      <StyleguideExample @code={{urlSource}} @title="URL">
        <UrlExample />
      </StyleguideExample>

      <StyleguideExample @code={{dateSource}} @title="Date range">
        <DateExample />
      </StyleguideExample>

      <StyleguideExample @code={{customSource}} @title="Custom rule">
        <CustomExample />
      </StyleguideExample>

    {{else if (eq this.view "inputs")}}
      <FormsInputs @siteSettings={{@siteSettings}} />
    {{else}}
      <FormsGuide />
    {{/if}}
  </template>
}
