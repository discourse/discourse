# Forward bookmarks from the old forum

Point the old hostname's CNAME to the managed redirect service (or use its supported apex DNS record) and provision TLS for the old hostname. Configure a path-preserving redirect with the merge namespace for reviewed ordinary links. Configure the lookup exceptions below on the same service or in a reverse proxy in front of it. DNS selects the service. Its HTTP rules set the Location header.

For example, with namespace `archive`, the old URL `https://old.example.test/t/stale/42/7` forwards to `https://new.example.test/archive/t/stale/42/7`. Discourse normalizes the namespaced path and looks up the verified post. Forwarding directly to `https://new.example.test/t/stale/42/7` would perform a destination-native lookup on the old topic ID and could open another discussion.

Give the private directory and its matching backup to the old-domain operator. The operator chooses the destination host, exceptions and activation time.

## Check the handoff

Keep the backup one directory above this file, under its original filename. From this directory run `sha256sum -c SHA256SUMS` and compare `sha256sum SHA256SUMS` with the digest printed at export. `handoff.json` identifies the verified run, frozen plan, backup and redirect evidence. Restore this backup on an isolated site before testing redirects.

`redirects.json` contains the private evidence, including skipped records, conflicts and decisions under `review`. `routes.json` contains the exact source paths accepted by this run, their short post IDs and tag names, exact exceptions, eligible topic IDs for the dynamic last-post rule, and the source and destination origins. Inspect any `manual_review` entries for aliases needing an encoding decision or files that moved within the old host. Keep both JSON files, checksums, backups and member or category names out of public web directories. Give the forwarding service private, read-only access to the routing data it uses.

## Install on the old host

1. Configure the hosted HTTP rule for the old hostname. Choose GET and HEAD, set the destination origin, prefix the path with the namespace from `routes.json`, and preserve the rest of the path. For instance, a provider exposing a “preserve path” option would use destination base `https://new.example.test/archive` in the example above. Use a temporary redirect during rehearsal.
2. Apply that rule to the reviewed ordinary content routes. Keep conflicting or skipped keys, auth and admin endpoints, filters and unreviewed sections out of the rule. Where a name or ID conflict is marked “keep destination,” forwarding that old key could reach a retained destination alias. The private `paths` list identifies the approved canonical keys.
3. Give short post links, name-only tag links, case variants of user and group names, selected landings, retained legacy aliases, media and the dynamic `/last` rule priority over the ordinary prefix rule. A plain prefix rule can serve the remaining reviewed paths. Keep retained media available at its original host. Use the route table below to configure the service or an old-host reverse proxy. For an unmatched request use the reviewed fallback, such as serving the old site, 404 or 410.
4. Restore-test examples for both public and restricted content. Switch to permanent redirects only after approval. Keep the previous routing configuration for rollback. Rebuild the handoff from the final verified cutover run, as IDs can change between runs.

For a service that needs an explicit lookup, `resolve.py` provides a provider-neutral reference handler that sends ordinary paths to their verified canonical keys. An adapter can load `routes.json` once, construct `RedirectRouter(routes, destination)`, and call `router.resolve(absolute_request_url)`. Send the returned URL in the HTTP Location header. For `keep-origin` or `unmapped`, invoke the old-host fallback instead of setting a Location header. The local tester also works without deploying a handler.

### Lookup order

| Old request | Rule |
| --- | --- |
| Exact alias, selected landing or media URL | Look up path and query together in `exact`. A leading slash in the result uses the chosen destination origin. An absolute result uses the recorded media host. `keep-origin` requires the old origin to continue serving that file. |
| Namespaced permalink | The resolver removes supported slugs, trailing slashes and share attribution, then checks the canonical path against `paths`. Send accepted requests to `/<namespace><canonical-path>` at the destination. Discourse looks up the reviewed record and checks access to native targets. |
| `/p/<old-post-id>` with optional numeric sharer | Use `short_posts` to find the source topic ID and reply number. Send the request to its canonical namespaced post permalink. |
| `/tag/<slug>/<id>` or `/tag/<name>` | Slug/ID links look up the source ID. For one-component links, use the source ID when it exists in `occupied_tag_ids`, then check it is in `paths`. Otherwise look up the escaped name in `tag_names`. This preserves numeric names and avoids forwarding omitted source IDs to a different tag. |
| `/u/<name>`, `/users/<name>`, `/g/<name>`, or `/groups/<name>` | Match the reviewed spelling, or match the decoded name case-insensitively when it identifies one reviewed user or group. Forward to the stored spelling of its canonical permalink. |
| Topic permalink with an old slug | Strip the slug using the resolver's topic parser, preserving the source topic ID and any numeric post number. Forward only when that exact numeric path is in `paths`. |
| `/t/<old-id>/last` or `/t/<old-slug>/<old-id>/last` | Look up the old topic ID in `last_topics`. If present, send to `/t/<mapped-id>/last` at the chosen destination. Discourse selects the current last post when the link is opened. Restricted topics are omitted from this direct map. |
| Query strings, filters, RSS and sections | Exact query aliases take precedence. Ordinary topic and short-post links accept a single share attribution parameter (`?u=name`), which is removed before lookup. Other query strings require an explicit reviewed match. Treat unmapped category or tag filters, RSS feeds, user and group subsections, combined listings and site landing pages as operator decisions. A selected section or landing matches only its exact path. |

Apply the rule to the request path in its original escaped form. The resolver emits a fragment-free Location. Browsers keep an original `#fragment` across redirects when Location has no fragment. The HTTP request never contains that fragment.

## Test before cutover

Use original URLs from this run's `redirects.json`. Substitute the old hostname, examples and restored destination. The local resolver prints the Location or the fallback action and makes no network requests.

```sh
python3 resolve.py 'https://old.example.test/t/an-old-slug/42/7#reply' --destination 'https://restored.example.test'
python3 resolve.py 'https://old.example.test/t/42/last' --destination 'https://restored.example.test'
python3 resolve.py 'https://old.example.test/p/81' --destination 'https://restored.example.test'
python3 resolve.py 'https://old.example.test/tag/support' --destination 'https://restored.example.test'
```

Exercise the installed staging rule with a browser. Check a topic whose old numeric ID is already occupied on the destination, a numbered reply, a short post link, a renamed user, a category, a tag, a reused legacy alias and a missing URL. Follow the entire redirect chain. Test restricted and private examples both signed out and as an authorized member. Open a migrated attachment and a retained-origin file. Verify query, fragment and last-post behavior, including after adding a rehearsal reply. Record the old URL, access state, final URL and result in the run's private restore review.
