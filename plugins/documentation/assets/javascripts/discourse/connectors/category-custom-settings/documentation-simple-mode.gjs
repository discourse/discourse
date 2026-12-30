import Component from "@glimmer/component";
import { i18n } from "discourse-i18n";

export default class DocumentationSimpleMode extends Component {
  static shouldRender({ category }, { currentUser, siteSettings }) {
    return (
      currentUser?.admin &&
      siteSettings.documentation_simple_mode &&
      category.getType("documentation")
    );
  }

  get documentationType() {
    return this.args.outletArgs.category.getType("documentation");
  }

  <template>
    <@outletArgs.form.Section
      class="category-custom-settings-outlet"
      @title={{this.documentationType.name}}
    >
      <@outletArgs.form.Object @name="custom_fields" as |fields|>
        <fields.Field
          @format="max"
          @name="doc_simple_mode"
          @title={{i18n "documentation.simple_mode.label"}}
          @type="checkbox"
          as |field|
        >
          <field.Control checked={{not (eq field.value false)}} />
        </fields.Field>
      </@outletArgs.form.Object>
    </@outletArgs.form.Section>
  </template>
}
