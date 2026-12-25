import type { PostFields } from "discourse/models/post";

declare const post: PostFields;
post.doc_editors?.users[0]?.id satisfies number | undefined;
post.doc_editors?.users[0]?.username satisfies string | undefined;
post.doc_editors?.users[0]?.name satisfies string | null | undefined;
post.doc_editors?.users[0]?.avatar_template satisfies string | undefined;
post.doc_editors?.total_count satisfies number | undefined;
// @ts-expect-error doc_editors is a structured editors payload or null.
post.doc_editors = "username";
