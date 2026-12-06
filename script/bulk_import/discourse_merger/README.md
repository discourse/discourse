# Merge two Discourse sites

The **source** contributes incoming members and discussions. The **destination** keeps its settings, appearance and existing community. The merger works on restored backups. Posts made after those snapshots will be missing from the rehearsal. For cutover, freeze writes on both live sites and repeat the reviewed workflow with final backups and the intended destination URL.

```mermaid
flowchart TD
    inputs["Source and destination backups"] --> auto["Automated Docker setup"]
    inputs --> own["Prepare your own environment"]
    auto --> ready["Both sites migrated on one build"]
    own --> ready
    ready --> review["Review the mapping workbook"]
    review -->|copy or preserve_remote| plan["Generate and review the plan"]
    review -->|preuploaded| s3["Prepare and verify hosted files"]
    s3 --> plan
    plan --> snapshot["Take a recovery snapshot"]
    snapshot --> apply["Apply the approved plan and verify the merge"]
    apply --> export["Export and hand off the verified site backup"]
```

## What happens to the content?

| Incoming data | What happens | What to review |
| --- | --- | --- |
| Members, profiles and avatars | The source primary email identifies a matching destination account. That account keeps its credentials, profile and roles. Other members get new accounts, with a suffix if a username is taken. A matched member using a default avatar can inherit the source’s public avatar. | Check account matches, renamed users and whether new accounts should keep source staff roles. |
| Categories, topics and posts | Category rules create, reuse or exclude categories and route discussions. Replies, authors, revisions and likes follow the retained topics. Topics with similar titles stay separate. | Check category paths, exclusions and individual topic exceptions in the workbook. |
| Groups, private messages and restricted content | Custom groups can be copied or combined. Included private messages keep their mapped participants. Restricted categories carry access rules for the mapped groups. | Combining memberships can give people new access. Review those changes explicitly. Private messages are included by default. |
| Tags and activity | Tags and topic associations can be imported. For matched members the merger combines visit history, accounts for overlapping days and updates activity summaries. | Decide whether to import tags. Check a matched member’s Summary on the restored site. |
| Attachments and thumbnails | Upload references follow the mapped posts and files. The upload mode determines where the bytes are served. | Test an incoming image and thumbnail, a retained download and access to private media. |
| Profile fields, translations, emoji and published pages | Compatible fields and translations are carried over. A custom emoji name collision keeps the destination artwork. Published pages can keep available paths. | Review skipped values and path conflicts in the plan. |
| Links and plugin data | Supported links are rewritten for the destination. The merger installs reviewed, namespaced Discourse permalinks and exports forwarding rules for bookmarks on the old host. Features with explicit support, such as solved answers and polls, follow their discussions. | Review skipped paths, collisions and section landings in the preview. The old-domain operator activates forwarding after testing. Read the preview for omitted content. Preflight stops on known unsupported active data that needs an adapter. |

For a reviewed merge, set `preserve_source_plus_ones_as_likes: true` in `merge.yml` if the decision is to retain source `+1` reactions as ordinary likes. Each reacting user must already have exactly one active ordinary like on that post. The merger verifies that like, does not copy the emoji record, and reports inactive reaction rows separately. Other active reactions and inconsistent records still block planning. The setting defaults to `false` and does not change destination reactions.

## Where will uploads live?

| Mode | When files move | What must remain available |
| --- | --- | --- |
| `copy` | Apply copies incoming local files into destination storage. | Supply the source originals and writable local destination storage. Export a full backup for restore. |
| `preserve_remote` | The merger keeps remote references and leaves the files on their existing hosts. | Keep those origins serving the files. Planning checks references and metadata. Test actual downloads on restore. |
| `preuploaded` | A preparation step verifies hosted files and writes missing objects to S3 before planning. It can stage both sites’ files or stage incoming files while retaining the destination’s current prefix. | The SQL-only export depends on the configured media locations, CDN and access policy. Test both incoming and retained files. |

## What you get

The **workbook** records your choices. The **preview** shows what those choices will do before you approve a plan. After a verified apply, the **reports** summarize the merge and account outcomes. Restoring the **exported backup** lets you check what members will see before deciding on production cutover.

The **private redirect handoff** pairs the backup with its verified run, route maps, checksums and a local URL tester. Use it to rehearse old bookmarks against the restored site. The handoff looks up short post links by the original post ID and tag links by the original name or ID. Each lookup leads to the single stored permalink for that post or tag. [Old-domain forwarding instructions](REDIRECTS.md)

Start with [automated Docker setup](MERGE-DOCKER.md#1-set-up-the-merge-environment) or [bring your own environment](MERGE-DOCKER.md#bring-your-own-environment). Both paths use the same workbook and merger CLI.

**Developer testing.** From the checkout root, `script/bulk_import/discourse_merger/review-fixture IMAGE` runs a synthetic merge, report and restore test in a disposable container using the pinned local all-in-one image.
