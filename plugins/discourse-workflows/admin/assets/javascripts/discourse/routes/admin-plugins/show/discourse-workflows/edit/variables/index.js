import DiscourseRoute from "discourse/routes/discourse";

export default class DiscourseWorkflowsEditVariablesIndexRoute extends DiscourseRoute {
  model() {
    return this.modelFor("adminPlugins.show.discourse-workflows.edit");
  }
}
