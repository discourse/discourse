declare module "discourse/models/reviewable" {
  interface ReviewableFields {
    /** Legacy alias for `ai_assessment.action_name`; can become stale after inline edits. */
    ai_suggested_action_name?: string;
    /** Staff-only assessment of a pending review item, including incomplete scans. */
    ai_assessment?: {
      version: number;
      outcome: "spam" | "not_spam" | "other" | "uncertain" | "waiting";
      verdict?: "spam" | "not_spam" | null;
      confidence?: number | null;
      action_confidence?: number | null;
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

export {};
