import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

export default class AdminFeaturesIndexRoute extends DiscourseRoute {
  titleToken() {
    return i18n("admin.new_navigation.features.title");
  }
}
