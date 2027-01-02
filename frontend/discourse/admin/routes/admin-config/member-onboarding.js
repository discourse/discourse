import MemberOnboardingConfiguration from "discourse/admin/lib/member-onboarding-configuration";
import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

export default class AdminConfigMemberOnboardingRoute extends DiscourseRoute {
  model() {
    return MemberOnboardingConfiguration.load();
  }

  titleToken() {
    return i18n("admin.config.member_onboarding.title");
  }
}
