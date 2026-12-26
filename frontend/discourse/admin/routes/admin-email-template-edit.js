import AdminNewNavigationRoute from "discourse/admin/lib/admin-new-navigation-route";
import { scrollTop } from "discourse/lib/scroll-top";
import { i18n } from "discourse-i18n";

export default class AdminEmailTemplateEditRoute extends AdminNewNavigationRoute {
  async model(params) {
    const all = await this.store.findAll("email-template");
    return all.content.find((value) => value.id === params.id);
  }

  setupController(controller, emailTemplate) {
    controller.resetTextarea();
    controller.setProperties({ emailTemplate, saved: false });
    scrollTop();
  }

  deactivate() {
    this.controller.set("emailTemplate", null);
  }

  titleToken() {
    return i18n("admin.config.email.title");
  }
}
