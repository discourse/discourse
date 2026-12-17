import { service } from "@ember/service";
import { loadEmailPreview } from "discourse/admin/lib/email-preview-state";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminEmailPreviewDigestRoute extends DiscourseRoute {
  @service currentUser;

  model(params) {
    return loadEmailPreview(params, this.currentUser);
  }

  resetController(controller, isExiting) {
    if (isExiting) {
      controller.state.cancelPending();
    }
  }

  setupController(controller, preview) {
    super.setupController(controller, preview.emailPreview);
    controller.state.resetForPreview(preview);
  }
}
