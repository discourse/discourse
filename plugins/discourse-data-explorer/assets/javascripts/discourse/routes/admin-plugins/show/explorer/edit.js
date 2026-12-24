import DiscourseRoute from "discourse/routes/discourse";

export default class AdminPluginsExplorerEdit extends DiscourseRoute {
  model(params) {
    return params.query_id;
  }
}
