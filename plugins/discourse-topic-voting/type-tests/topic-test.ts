import type { TopicFields } from "discourse/models/topic";

declare const topic: Pick<TopicFields, "vote_count" | "user_voted">;
declare const response: { vote_count?: number; user_voted?: boolean | null };

topic satisfies typeof response;
response satisfies typeof topic;
