import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import FormTemplateList from "discourse/admin/components/form-template/list";
import FormTemplate from "discourse/admin/models/form-template";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

/**
 * Today's form templates list (/admin/customize/form-templates) in the Form
 * templates feature tab. Creating and editing a template open their pages
 * under the tab.
 */
export default class AdminFeatureFormTemplates extends Component {
  @tracked templates = null;

  constructor() {
    super(...arguments);
    this.load();
  }

  get loading() {
    return this.templates === null;
  }

  @action
  async load() {
    try {
      this.templates = await FormTemplate.findAll();
    } catch (error) {
      popupAjaxError(error);
    }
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
    <DConditionalLoadingSpinner @condition={{this.loading}}>
      <div class="form-templates">
        <FormTemplateList
          @onRefresh={{this.load}}
          @templates={{this.templates}}
        />
      </div>
    </DConditionalLoadingSpinner>
  </template>
}
