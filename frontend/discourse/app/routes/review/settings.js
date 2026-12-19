import { service } from "@ember/service";
import DiscourseRoute from "discourse/routes/discourse";

// Review settings live in Moderation › Review › Settings (admins only, like
// the endpoint behind them).
export const REVIEW_SETTINGS_TAB = "/admin/features/moderation/review/settings";

export default class ReviewSettings extends DiscourseRoute {
  @service router;

  beforeModel() {
    this.router.replaceWith(REVIEW_SETTINGS_TAB);
  }
}
