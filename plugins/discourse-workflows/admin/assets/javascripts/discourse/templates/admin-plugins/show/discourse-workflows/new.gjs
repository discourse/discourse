import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import BackButton from "discourse/components/back-button";
import htmlClass from "discourse/helpers/html-class";
import { popupAjaxError } from "discourse/lib/ajax-error";
import WorkflowEditableTitle from "discourse/plugins/discourse-workflows/admin/components/workflows/editable-title";
import WorkflowsEditor from "discourse/plugins/discourse-workflows/admin/components/workflows/editor";
import WorkflowNav from "discourse/plugins/discourse-workflows/admin/components/workflows/workflow-nav";

export default class WorkflowNewPage extends Component {
  @service router;

  @tracked activeTab = "workflow";

  get workflow() {
    return this.args.controller.model;
  }

  @action
  selectTab(tab) {
    this.activeTab = tab;
  }

  @action
  async updateName(name) {
    const previousName = this.workflow.name;
    this.workflow.set("name", name);

    try {
      await this.workflow.save({ name });
      this.router.replaceWith(
        "adminPlugins.show.discourse-workflows.edit",
        this.workflow.id
      );
    } catch (e) {
      this.workflow.set("name", previousName);
      popupAjaxError(e);
    }
  }

  <template>
    {{htmlClass "workflows-page"}}

    <div class="admin-config-page__main-area">
      <BackButton
        @label="discourse_workflows.back_to_workflows"
        @route="adminPlugins.show.discourse-workflows.index"
      />

      <div class="workflows-header">
        <div class="workflows-header__title-area">
          <WorkflowEditableTitle
            @onSave={{this.updateName}}
            @value={{this.workflow.name}}
          />
        </div>
      </div>

      <WorkflowNav @activeTab={{this.activeTab}} @onSelect={{this.selectTab}} />

      {{#if (eq this.activeTab "workflow")}}
        <WorkflowsEditor @isNew={{true}} @workflow={{this.workflow}} />
      {{/if}}
    </div>
  </template>
}
