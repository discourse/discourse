import { apiInitializer } from "discourse/lib/api";
import AiSharingActivityTabs from "../components/ai-sharing-activity-tabs.gjs";

export default apiInitializer((api) => {
  api.renderInOutlet("user-activity-bottom", AiSharingActivityTabs);

  const displayed = ({ siteSettings, currentUser }) =>
    siteSettings.discourse_ai_enabled &&
    Number.isInteger(currentUser.id) &&
    currentUser.id > 0;

  api.registerCommandCenterUserLink("activity", {
    name: "activity-shared-ai-artifacts",
    route: "userActivity.sharedAiArtifacts",
    label: "discourse_ai.ai_artifact.shared_artifacts",
    icon: "code",
    displayed,
  });

  api.registerCommandCenterUserLink("activity", {
    name: "activity-shared-ai-conversations",
    route: "userActivity.sharedAiConversations",
    label: "discourse_ai.shared_ai_conversations.title",
    icon: "comment",
    displayed,
  });
});
