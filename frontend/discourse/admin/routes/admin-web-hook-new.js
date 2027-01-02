import DiscourseRoute from "discourse/routes/discourse";

export default class AdminWebHookNewRoute extends DiscourseRoute {
  model() {
    return this.store.createRecord("web-hook");
  }
}
