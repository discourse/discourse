import Component from "@glimmer/component";
import { action } from "@ember/object";
import BackButton from "discourse/components/back-button";
import htmlClass from "discourse/helpers/html-class";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import WorkflowEditableTitle from "discourse/plugins/discourse-workflows/admin/components/workflows/editable-title";
import Stats from "discourse/plugins/discourse-workflows/admin/components/workflows/stats";
import WorkflowTagsEditor from "discourse/plugins/discourse-workflows/admin/components/workflows/tags-editor";
import WorkflowNav from "discourse/plugins/discourse-workflows/admin/components/workflows/workflow-nav";

class WorkflowEditPage extends Component {
  get workflow() {
    return this.args.controller.model.workflow;
  }

  get stats() {
    return this.args.controller.model.stats;
  }

  @action
  async updateName(name) {
    try {
      await ajax(
        `/admin/plugins/discourse-workflows/workflows/${this.workflow.id}.json`,
        { type: "PUT", data: { workflow: { name } } }
      );
      this.workflow.set("name", name);
    } catch (e) {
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

          <WorkflowTagsEditor @workflow={{this.workflow}} />
        </div>

        <Stats @stats={{this.stats}} @workflow={{this.workflow}} />
      </div>

      <WorkflowNav />

      {{outlet}}
    </div>
  </template>
}

export default WorkflowEditPage;
