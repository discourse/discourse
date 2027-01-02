import { withPluginApi } from "discourse/lib/plugin-api";
import MemberOnboardingChannelDestination from "../components/member-onboarding-channel-destination.gjs";

export default {
  name: "chat-member-onboarding",

  initialize(container) {
    if (!container.lookup("service:site-settings").chat_enabled) {
      return;
    }

    withPluginApi((api) => {
      api.registerMemberOnboardingLinkType({
        type: "chat",
        label: "chat.member_onboarding.link_type",
        component: MemberOnboardingChannelDestination,
      });
    });
  },
};
