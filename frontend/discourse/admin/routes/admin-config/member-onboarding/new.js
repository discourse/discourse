import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

export default class AdminConfigMemberOnboardingNewRoute extends DiscourseRoute {
  model() {
    return this.modelFor("adminConfig.memberOnboarding");
  }

  titleToken() {
    return i18n("admin.config.member_onboarding.add_item");
  }
}
