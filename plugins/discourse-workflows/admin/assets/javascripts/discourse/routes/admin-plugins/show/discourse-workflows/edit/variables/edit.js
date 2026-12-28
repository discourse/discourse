import DiscourseRoute from "discourse/routes/discourse";

const WORKFLOW_ROUTE = "adminPlugins.show.discourse-workflows.edit";

export default class DiscourseWorkflowsEditVariablesEditRoute extends DiscourseRoute {
  model(params) {
    return {
      ...this.modelFor(WORKFLOW_ROUTE),
      variableId: params.variable_id,
    };
  }
}
