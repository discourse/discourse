import { service } from "@ember/service";
import EmailPreview, { oneWeekAgo } from "discourse/admin/models/email-preview";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminEmailPreviewDigestRoute extends DiscourseRoute {
  @service currentUser;

  async model(params) {
    const previewParams = {
      username: params.username || this.currentUser.username,
      lastSeen: params.lastSeen || oneWeekAgo(),
      emailType: params.emailType || "digest",
      locale: params.locale || null,
      themeId: params.themeId ? String(params.themeId) : "",
    };
    const [emailPreview, previewTypes] = await Promise.all([
      // A link whose user, theme or locale no longer exists still opens the page.
      EmailPreview.findPreview(previewParams).catch((error) => {
        popupAjaxError(error);
        return null;
      }),
      EmailPreview.findTypes(),
    ]);
    return { emailPreview, previewTypes, previewParams };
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
