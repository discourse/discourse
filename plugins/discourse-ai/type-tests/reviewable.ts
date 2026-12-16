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
  confidence: null,
  version: 1,
};
reviewable.ai_assessment = {
  outcome: "spam",
  action_name: "post-agree_and_hide",
  suggestion_id: 42,
  destructive: true,
  version: 2,
};
// @ts-expect-error Native reviewable assessments carry a version.
reviewable.ai_assessment = { outcome: "waiting" };
reviewable.ai_assessment?.suggestion_id satisfies number | undefined;
reviewable.ai_assessment?.destructive satisfies boolean | undefined;
reviewable.ai_assessment?.action_confidence satisfies number | null | undefined;
