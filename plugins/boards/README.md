# Boards Plugin

A Discourse plugin that provides configurable Boards with:

- Global board definitions
- Board-level read/write ACLs via groups
- Optional topic-backed cards
- Optional lightweight floater cards
- Hybrid card membership (`auto`, `manual_in`, `manual_out`)

Boards source topics from `base_filter_query`, enforce topic visibility via guardian-secured queries, and persist card placement/order at the board level.

When Discourse Assign is enabled, cards reuse its assignment menu and editor. Topic cards show direct topic and visible post assignments with their notes and avatars. Floater cards support one user or group; their shared editor hides assignment notes and statuses because those fields are only stored for topic/post assignments. Floater card notes remain separate from assignment metadata.
