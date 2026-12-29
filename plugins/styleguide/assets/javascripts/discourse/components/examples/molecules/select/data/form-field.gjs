import Component from "@glimmer/component";
import Form from "discourse/components/form";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import { MOUNTAINS } from "../../../../../lib/select-fixtures.js";

export default class FormFieldSelectExample extends Component {
  data = { mountain: "aconcagua", mountains: ["mont-blanc"] };

  <template>
    <Form class="select-examples__form" @data={{this.data}} as |form|>
      <form.Field
        @name="mountain"
        @title={{i18n "styleguide.sections.select.form_field_mountain"}}
        @type="custom"
        as |field|
      >
        <field.Control>
          <DSelect
            @describedBy={{field.describedBy}}
            @disabled={{field.disabled}}
            @id={{field.id}}
            @identifier="sg-form-mountain"
            @invalid={{if field.error true false}}
            @onChange={{field.set}}
            @options={{MOUNTAINS}}
            @value={{field.value}}
          />
        </field.Control>
      </form.Field>
      <form.Field
        @format="large"
        @name="mountains"
        @title={{i18n "styleguide.sections.select.form_field_mountains"}}
        @type="custom"
        as |field|
      >
        <field.Control>
          <DSelect
            @describedBy={{field.describedBy}}
            @disabled={{field.disabled}}
            @id={{field.id}}
            @identifier="sg-form-mountains"
            @invalid={{if field.error true false}}
            @multiple={{true}}
            @onChange={{field.set}}
            @options={{MOUNTAINS}}
            @value={{field.value}}
          />
        </field.Control>
      </form.Field>
    </Form>
  </template>
}
