import { service } from "@ember/service";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminPluginsShowDiscourseAiFeatures extends DiscourseRoute {
  @service store;

  async model() {
    const features = await this.store.findAll("ai-feature");
    return features.content;
  }

  resetController(controller, isExiting) {
    if (isExiting) {
      controller.expandModule = null;
    }
  }
}
