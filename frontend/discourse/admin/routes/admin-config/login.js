import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

// Login & authentication's pages live in Login & security; the child routes
// open their tabs (or render a third-party login provider's settings).
export default class AdminConfigLoginAndAuthenticationRoute extends DiscourseRoute {
  titleToken() {
    return i18n("admin.config.login.title");
  }
}
