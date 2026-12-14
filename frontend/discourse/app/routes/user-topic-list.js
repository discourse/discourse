import { service } from "@ember/service";
import { setTopicList } from "discourse/lib/topic-list-tracker";
import { findTopicList } from "discourse/routes/build-topic-route";
import DiscourseRoute from "discourse/routes/discourse";

export const QUERY_PARAMS = {
  ascending: { replace: true, refreshModel: true, default: false },
  order: { replace: true, refreshModel: true },
};

export default class UserTopicsListRoute extends DiscourseRoute {
  @service historyStore;

  templateName = "user-topics-list";
  controllerName = "user-topics-list";
  queryParams = QUERY_PARAMS;

  // On back/forward, reuse the list we left (including infinitely scrolled
  // pages) so the restored scroll position isn't clamped by a shorter page.
  findTopicList(filter, params) {
    return findTopicList(this.store, null, filter, params, {
      cached: this.historyStore.isPoppedState,
    });
  }

  setupController(controller, model) {
    setTopicList(model);

    const userActionType = this.userActionType;
    this.controllerFor("user").set("userActionType", userActionType);
    this.controllerFor("user-activity").set("userActionType", userActionType);
    controller.setProperties({
      model,
      hideCategory: false,
      listContext: "user-activity",
    });
  }
}
