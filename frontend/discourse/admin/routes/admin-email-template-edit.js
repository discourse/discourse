import Route from "@ember/routing/route";
import { scrollTop } from "discourse/lib/scroll-top";

export default class AdminEmailTemplateEditRoute extends Route {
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
}
