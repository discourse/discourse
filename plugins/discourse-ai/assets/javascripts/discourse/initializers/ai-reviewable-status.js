import { withPluginApi } from "discourse/lib/plugin-api";
import {
  currentAiAssessment,
  formatConfidence,
  resetAttemptedSuggestionIds,
} from "../components/ai-review-assessment.gjs";

function rankBundle(bundle, scores) {
  if (bundle.actions.length < 2) {
    return bundle;
  }
  const score = (action) => scores[action.action_name];
  return {
    ...bundle,
    dropdownActions: bundle.actions
      .toSorted((a, b) => (score(b) ?? -1) - (score(a) ?? -1))
      .map((action) => ({
        ...action,
        suffix: formatConfidence(score(action), true),
      })),
  };
}

export default {
  name: "ai-reviewable-status",

  initialize() {
    withPluginApi((api) => {
      api.registerValueTransformer(
        "reviewable-primary-bundles",
        ({ value, context: { reviewable } }) => {
          const { assessment, action } = currentAiAssessment(reviewable);
          const scores = assessment?.action_probabilities;
          if (scores) {
            return value.map((bundle) => rankBundle(bundle, scores));
          }
          const name = action?.action_name;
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

  teardown() {
    resetAttemptedSuggestionIds();
  },
};
