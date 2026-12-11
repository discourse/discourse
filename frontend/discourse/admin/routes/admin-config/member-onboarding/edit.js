import { service } from "@ember/service";
import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

export default class AdminConfigMemberOnboardingEditRoute extends DiscourseRoute {
  @service router;

  model(params) {
    const configuration = this.modelFor("adminConfig.memberOnboarding");
    const item = configuration.findItem(Number(params.item_id));
    if (!item) {
      return this.router.replaceWith("adminConfig.memberOnboarding");
    }
    return { configuration, item };
  }

  titleToken() {
    return i18n("admin.config.member_onboarding.edit_item");
  }
}
