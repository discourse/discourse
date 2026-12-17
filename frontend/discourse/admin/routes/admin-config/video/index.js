import { ajax } from "discourse/lib/ajax";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminConfigVideoIndexRoute extends DiscourseRoute {
  model() {
    return ajax("/admin/config/video/providers.json");
  }
}
