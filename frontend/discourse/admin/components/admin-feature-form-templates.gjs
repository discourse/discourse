import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import FormTemplateList from "discourse/admin/components/form-template/list";
import FormTemplate from "discourse/admin/models/form-template";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

// Spike: Writing › Composer › Form templates is today's form templates list.
export default class AdminFeatureFormTemplates extends Component {
  @tracked templates = null;

  constructor() {
    super(...arguments);
    this.load();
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
          @route="adminCustomizeFormTemplates.new"
        />
      </:actions>
    </DPageSubheader>
    <DConditionalLoadingSpinner @condition={{eq this.templates null}}>
      <div class="form-templates">
        <FormTemplateList
          @onRefresh={{this.load}}
          @templates={{this.templates}}
        />
      </div>
    </DConditionalLoadingSpinner>
  </template>
}
