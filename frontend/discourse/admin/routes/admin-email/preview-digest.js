import { service } from "@ember/service";
import { loadEmailPreview } from "discourse/admin/lib/email-preview-state";
import EmailPreview from "discourse/admin/models/email-preview";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminEmailPreviewDigestRoute extends DiscourseRoute {
  @service currentUser;

  model(params) {
    return loadEmailPreview(params, this.currentUser);
  }

  resetController(controller, isExiting) {
    if (isExiting) {
      controller.cancelPending();
    }
  }

  setupController(controller, { emailPreview, previewTypes, previewParams }) {
    super.setupController(controller, emailPreview ?? EmailPreview.create());
    controller.resetForPreview(
      previewParams,
      previewTypes,
      Boolean(emailPreview)
    );
  }
}
