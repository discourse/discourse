declare module "discourse/models/reviewable" {
  interface ReviewableFields {
    /** Legacy alias for `ai_assessment.action_name`; can become stale after inline edits. */
    ai_suggested_action_name?: string;
    /** Assessment of a pending item in the viewer’s review queue, including incomplete scans. */
    ai_assessment?: {
      version: number;
      outcome: "spam" | "not_spam" | "other" | "uncertain" | "waiting";
      verdict?:
        | "spam"
        | "not_spam"
        | "inappropriate"
        | "appropriate"
        | "off_topic"
        | "on_topic"
        | "issue"
        | "no_issue"
        | null;
      confidence?: number | null;
      action_confidence?: number | null;
      action_probabilities?: Record<string, number>;
      ranked_action_label?: string;
      action_name?: string | null;
      suggestion_id?: number;
      label?: string;
      destructive?: boolean;
      detail?: string | null;
      lifts_silence?: boolean;
      custom_instructions_used?: boolean;
    };
  }
}

declare module "discourse/models/topic" {
  interface TopicFields {
    /** Present on external bot PMs, regardless of the viewer's agent access. */
    is_external_bot_pm?: true;
  }
}

export {};
