import { i18n } from "discourse-i18n";
import AdminConfigWithSettingsRoute from "../admin-config-with-settings-route.js";

export default class AdminConfigVideoRoute extends AdminConfigWithSettingsRoute {
  titleToken() {
    return i18n("admin.config.video.title");
  }
}
