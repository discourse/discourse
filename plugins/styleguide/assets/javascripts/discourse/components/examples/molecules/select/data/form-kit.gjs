import Component from "@glimmer/component";
import Form from "discourse/components/form";
import DSelectLocale from "discourse/ui-kit/select/recipes/locales/d-select-locale";
import { i18n } from "discourse-i18n";
import { MOUNTAINS } from "../../../../../lib/select-fixtures.js";

export default class FormKitSelectExample extends Component {
  data = { mountain: "matterhorn", locale: "en" };

  <template>
    <Form class="select-examples__form" @data={{this.data}} as |form|>
      <form.Field
        @name="mountain"
        @title={{i18n "styleguide.sections.select.form_kit_mountain"}}
        @type="select"
        as |field|
      >
        <field.Control @options={{MOUNTAINS}} />
      </form.Field>
      <form.Field
        @name="locale"
        @title={{i18n "styleguide.sections.select.form_kit_locale"}}
        @type="select"
        as |field|
      >
        <field.Control @recipe={{DSelectLocale}} />
      </form.Field>
    </Form>
  </template>
}
