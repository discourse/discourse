import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import BackButton from "discourse/components/back-button";
import htmlClass from "discourse/helpers/html-class";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import { i18n } from "discourse-i18n";
import WorkflowEditableTitle from "discourse/plugins/discourse-workflows/admin/components/workflows/editable-title";
import WorkflowsEditor from "discourse/plugins/discourse-workflows/admin/components/workflows/editor";

export default class WorkflowNewPage extends Component {
  @service router;

  get workflow() {
    return this.args.controller.model;
  }

  @action
  async updateName(name) {
    const previousName = this.workflow.name;
    this.workflow.set("name", name);

    try {
      await this.workflow.save({ name });
      this.router.replaceWith(
        "adminPlugins.show.discourse-workflows.show",
        this.workflow.id
      );
    } catch (e) {
      this.workflow.set("name", previousName);
      popupAjaxError(e);
    }
  }

  <template>
    {{htmlClass "workflows-page"}}
    <DBreadcrumbsItem @label={{i18n "discourse_workflows.new_workflow"}} />

    <BackButton
      @label="discourse_workflows.back_to_workflows"
      @route="adminPlugins.show.discourse-workflows.index"
    />

    <div class="admin-config-page__main-area">
      <div class="workflows-header">
        <div class="workflows-header__title-area">
          <WorkflowEditableTitle
            @onSave={{this.updateName}}
            @value={{this.workflow.name}}
          />
        </div>
      </div>

      <WorkflowsEditor @isNew={{true}} @workflow={{this.workflow}} />
    </div>
  </template>
}
