import type { TopicFields } from "discourse/models/topic";

declare const topic: Pick<TopicFields, "is_external_bot_pm">;
declare const response: { is_external_bot_pm?: true };

topic satisfies typeof response;
response satisfies typeof topic;
