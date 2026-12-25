import DiscourseRoute from "discourse/routes/discourse";

const WORKFLOW_ROUTE = "adminPlugins.show.discourse-workflows.edit";

export default class DiscourseWorkflowsEditNodeRoute extends DiscourseRoute {
  model(params) {
    return {
      ...this.modelFor(WORKFLOW_ROUTE),
      initialNodeId: params.node_id,
    };
  }
}
