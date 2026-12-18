import type Reviewable from "discourse/models/reviewable";

declare const reviewable: Reviewable;
reviewable.ai_suggested_action_name satisfies string | undefined;
reviewable.ai_suggested_action_name = "post-agree_and_hide";
reviewable.ai_suggested_action_name = undefined;
// @ts-expect-error Suggestions identify actions by name.
reviewable.ai_suggested_action_name = 1;

reviewable.ai_assessment = { outcome: "waiting", version: 0 };
reviewable.ai_assessment = {
  outcome: "uncertain",
  verdict: "inappropriate",
  confidence: null,
  version: 1,
};
reviewable.ai_assessment = {
  outcome: "spam",
  verdict: "spam",
  action_name: "post-agree_and_hide",
  suggestion_id: 42,
  destructive: true,
  version: 2,
};
reviewable.ai_assessment = {
  outcome: "other",
  verdict: "on_topic",
  version: 3,
};
// @ts-expect-error An action is not a detection verdict.
reviewable.ai_assessment.verdict = "approve_post";
// @ts-expect-error Native reviewable assessments carry a version.
reviewable.ai_assessment = { outcome: "waiting" };
reviewable.ai_assessment?.suggestion_id satisfies number | undefined;
reviewable.ai_assessment?.destructive satisfies boolean | undefined;
reviewable.ai_assessment?.action_confidence satisfies number | null | undefined;
reviewable.ai_assessment?.action_probabilities satisfies
  | Record<string, number>
  | undefined;
reviewable.ai_assessment?.ranked_action_label satisfies string | undefined;
