---
title: Editing submitted forms
short_title: Submitted forms
id: submitted-forms
---

A post created from a form template keeps the template definition and the typed
answers in `Post#form_data`. The saved definition is independent of later
template edits, so the form can be reopened after the template changes or is
deleted.

`raw` remains the source of truth for the post. `form_data` is a hint for the
editor: `Post#form_submission` returns the saved submission only while its
rendered output still equals the post's `raw`. Anything that rewrites `raw`
without updating `form_data` (an edit through the markdown composer, a staff
revert, a content remap) makes the post fall back to ordinary markdown editing.

## Updating a form

To change answers through Ruby, render the new submission and revise both
fields together:

```ruby
submission = post.form_submission.with_answers(answers)
PostRevisor.new(post).revise!(
  user,
  { raw: submission.render, form_data: submission.to_h },
)
```

`PUT /posts/:id` accepts `post[form_template_data]` (`{ "answers": { ... } }`);
clients cannot supply a definition. `original_text` detects concurrent edits to
the rendered post. Edit drafts keep a digest of the original answers. The
composer sends it as `post[original_form_digest]` to detect concurrent changes,
including edits to answers omitted from the post. Choosing "overwrite" skips
the conflict checks and renders `raw` from the saved definition.

`form_data` is a tracked field in `PostRevisor`, so revisions record it next to
`raw` and a revert restores both, including the original snapshot cached during
the editing grace period.

A rewrite that should keep the form editable applies the same transformation to
the answers with `Submission#rewrite_answers`, as the hotlinked-image job does;
other rewrites rely on the fallback.

## Lifecycle and access

- Saved answers can use up to 64 KiB beyond the JSON-encoded size of the rendered
  post, up to 1 MiB total. This limit applies to answers only.
- Include uploaded files in the output template to keep them attached to the post.
  Files referenced only by saved answers are eligible for orphan cleanup.
- Changing post ownership clears the saved form. The new owner can edit the
  published Markdown. Reverting an earlier edit keeps the saved form cleared.
- The editor payload (`PostSerializer#form_submission`) is included only for
  users who can edit the post. Webhooks never include it. Account exports
  include the author's saved and queued form state.
- Queued posts carry `form_data` in their payload; reviewers can edit metadata
  but not the rendered text, which is recreated from the form after approval.
