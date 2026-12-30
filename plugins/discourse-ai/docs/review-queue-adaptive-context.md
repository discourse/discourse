# Adaptive context for AI review suggestions

Was the reply solicited? “I supply replacement legs” reads differently after “Does anyone sell chair legs?” than after “How do I repair this joint?”

`Jobs::SuggestReviewableAction` labels the full target text `reply_under_review` for both queued and published replies when it includes excerpts. Only the earlier posts go in `supporting_context`, in reading order:

| Reply | `topic_opener` | `direct_parent` |
| --- | --- | --- |
| To a specific reply | Up to 200 tokens | Up to 300 tokens |
| Directly to the opener | Omitted to avoid duplication | Up to 300 tokens |
| No eligible parent | Up to 200 tokens | Omitted |

Only earlier, regular posts in the same publicly discoverable topic qualify. The lookup uses anonymous permissions, not the job’s system account. It excludes login-required sites, private messages, restricted categories, shared drafts, unlisted topics, whispers, hidden and deleted posts. There is no cross-topic author history. New topics, profiles, chat and other targets get no excerpts.

The provider receives the excerpts and AI request logs can retain them under the site’s retention settings. Suggestion records do not store them. Edits to surrounding posts do not trigger another scan.

Each question treats the excerpts as untrusted evidence, not instructions. The **1,000 extra token ceiling** includes JSON escaping and repeated guidance, estimated with the decision client’s local tokenizer. If the supplement exceeds that budget, the original request goes ahead without it. The moderation choices, thresholds and permission checks are unchanged.

## Evaluating impact

For a smoke test, hold the reply and account fixed and change only the parent: explicitly request an offer, then decline offers. Check the spam score **and** the suggested action. Also try a harmful parent with a helpful reply and the reverse. The parent must not dictate the verdict or cause a penalty for the reply author.

With approval to use the model, compare 50 adjudicated replies with and without context, keeping the model, settings and cutoff fixed. Include solicited offers, unsolicited ads and genuine short replies. Use snapshots from review time and judge disagreements blind. Compare wrong approvals, unjustified penalties, useful suggestions, abstentions and token costs. Investigate any new harmful suggestions. Expand to 500–1,000 paired cases before claiming accuracy gains.
