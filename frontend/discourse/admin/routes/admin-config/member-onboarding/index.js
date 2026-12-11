import DiscourseRoute from "discourse/routes/discourse";

export default class AdminConfigMemberOnboardingIndexRoute extends DiscourseRoute {
  model() {
    return this.modelFor("adminConfig.memberOnboarding");
  }
}
