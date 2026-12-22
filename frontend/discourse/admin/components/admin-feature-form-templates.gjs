import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import FormTemplateList from "discourse/admin/components/form-template/list";
import FormTemplate from "discourse/admin/models/form-template";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";

// Spike: Composer › Form templates is today's form templates list.
export default class AdminFeatureFormTemplates extends Component {
  @tracked templates = null;

  @action
  async load() {
    this.templates = await FormTemplate.findAll();
  }

  <template>
    <DPageSubheader>
      <:actions as |actions|>
        <actions.Primary
          @icon="plus"
          @label="admin.new_navigation.actions.add_form_template"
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
