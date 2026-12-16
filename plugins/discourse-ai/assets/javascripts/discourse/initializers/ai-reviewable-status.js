import { withPluginApi } from "discourse/lib/plugin-api";
import { currentAiAssessment } from "../components/ai-review-assessment.gjs";

export default {
  name: "ai-reviewable-status",

  initialize() {
    withPluginApi((api) => {
      api.registerValueTransformer(
        "reviewable-primary-bundles",
        ({ value, context: { reviewable } }) => {
          const name = currentAiAssessment(reviewable).action?.action_name;
          if (!name) {
            return value;
          }
          // The suggestion already renders this button. Preserve every dropdown.
          return value.filter(
            ({ actions }) =>
              actions.length !== 1 || actions[0].action_name !== name
          );
        }
      );

      api.registerReviewableStatusName(
        "ReviewableAiToolAction",
        "approved_tool_action",
        "rejected_tool_action"
      );

      api.registerReviewableComponent(
        "ReviewableAiChatMessage",
        async () =>
          (await import("../components/reviewable/ai-chat-message.gjs")).default
      );
      api.registerReviewableComponent(
        "ReviewableAiPost",
        async () =>
          (await import("../components/reviewable/ai-post.gjs")).default
      );
      api.registerReviewableComponent(
        "ReviewableAiToolAction",
        async () =>
          (await import("../components/reviewable/ai-tool-action.gjs")).default
      );
    });
  },
};
