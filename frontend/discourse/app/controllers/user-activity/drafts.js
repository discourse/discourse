import Controller from "@ember/controller";
import { service } from "@ember/service";

export default class UserActivityDraftsController extends Controller {
  @service siteSettings;

  get retentionDays() {
    const stream = this.model.stream;
    return stream.discarded || stream.retentionEnabled
      ? this.siteSettings.discarded_drafts_retention_days
      : 0;
  }
}
