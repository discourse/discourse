import { service } from "@ember/service";
import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

export default class DiscourseWorkflowsNewRoute extends DiscourseRoute {
  @service store;

  model() {
    return this.store.createRecord("discourse-workflows-workflow", {
      name: i18n("discourse_workflows.default_workflow_name"),
      nodes: [],
      connections: [],
    });
  }
}
