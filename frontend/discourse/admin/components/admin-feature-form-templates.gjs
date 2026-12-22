import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import FormTemplateList from "discourse/admin/components/form-template/list";
import FormTemplate from "discourse/admin/models/form-template";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

/**
 * Today's form templates list (/admin/customize/form-templates) in the Form
 * templates feature tab. Creating and editing a template open their pages
 * under the tab.
 */
export default class AdminFeatureFormTemplates extends Component {
  @tracked templates = null;

  @action
  async load() {
    this.templates = await FormTemplate.findAll();
  }

  <template>
    <DPageSubheader
      @descriptionLabel={{i18n "admin.form_templates.help"}}
      @titleLabel={{i18n "admin.form_templates.title"}}
    >
      <:actions as |actions|>
        <actions.Primary
          @icon="plus"
          @label="admin.form_templates.new_template"
          @route="adminFormTemplateNew"
        />
      </:actions>
    </DPageSubheader>
    <AdminLoadedContent
      @load={{this.load}}
      @loaded={{this.templates}}
      as |reload|
    >
      <div class="form-templates">
        <FormTemplateList @onRefresh={{reload}} @templates={{this.templates}} />
      </div>
    </AdminLoadedContent>
  </template>
}
