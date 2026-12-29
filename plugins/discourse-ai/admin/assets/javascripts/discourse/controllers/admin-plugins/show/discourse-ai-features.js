import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";

export default class AdminPluginsShowDiscourseAiFeatures extends Controller {
  @tracked expandModule = null;

  queryParams = [{ expandModule: "expand" }];
}
