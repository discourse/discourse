import Component from "@glimmer/component";
import Form from "discourse/components/form";
import { i18n } from "discourse-i18n";
import { OBSERVATORIES } from "../../../../../lib/select-fixtures.js";

export default class RequiredSelectExample extends Component {
  data = { observatory: null };

  <template>
    <Form class="select-examples__form" @data={{this.data}} as |form|>
      <form.Field
        @name="observatory"
        @title={{i18n "styleguide.sections.select.required_label"}}
        @type="select"
        @validation="required"
        as |field|
      >
        <field.Control @options={{OBSERVATORIES}} />
      </form.Field>
      <form.Submit />
    </Form>
  </template>
}
