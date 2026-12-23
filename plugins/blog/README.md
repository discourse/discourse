# Discourse Blog

A lightweight, server-rendered blog backed by Discourse topics. Write and revise in
the community; read articles at `/blog` on the community or on a dedicated blog hostname; reply in
a deferred, interactive Discourse discussion below each article.

## Features

- Exactly one configured public Blog category; subcategories are not included.
- Separate editorial-only drafts category and native Discourse composer autosave.
- Editorial dashboard with server-side status filtering, title/path search, and
  pages of 20 that load as you scroll.
- An editor-only publication panel on the article's own topic: state, one-click
  publish or correction, an inline summary and diff of pending changes, inline
  article settings, and scheduling, approval, and withdrawal behind a menu.
  Public discussion topics show a thin banner pointing at the private working copy.
- Authenticated blog-layout preview.
- Explicit revision submission, approval, publication, scheduling, and withdrawal.
- Revocable seven-day draft review links with frozen article revisions and private,
  account-free FormKit feedback. Feedback is never published as topic replies; it
  is counted and readable inline in the working copy's publication panel.
- Private working topics, frozen approved revisions, and preserved public discussions.
- Durable paths, including historical date-based paths; automatic 301 aliases when
  changing an article path. Topic title edits never change the published path.
  Imported paths retain case, plus signs, underscores, dots, commas, encoded
  plus/comma characters, and percent-encoded UTF-8 such as `/%E6%97%A5%E6%9C%AC`
  (stored with upper-case hex, as requests arrive). Dated
  `/blog/archive/YYYY/MM/DD/...` paths are supported;
  other editorial and asset paths remain reserved. Paths cannot contain queries,
  fragments, traversal segments, or encoded separators.
- On a dedicated hostname, legacy `/posts` redirects permanently to `/`; `/posts.rss`,
  `/posts.atom`, `/rss` and `/feed` (the Ghost and WordPress feed URLs) redirect permanently to the
  RSS feed at `/feed.xml`, and Ghost's `/page/N` pagination redirects to `/?page=N`. Article
  discussions retain both the `#discussion` and `#comments` fragment targets.
- A blog path that is not an article falls back to core permalinks, so a migration can
  redirect old author, tag or page URLs. Permalinks match the request path (`/blog/...` under the
  community), and relative targets resolve against the community host.
- Excerpts, featured articles, author bylines, reading time, publication/updated
  dates, and an optional cover image with alt text, shown above the article and
  used for cards and social previews (otherwise the topic's first image upload).
- Paginated homepage, searchable archive (titles/excerpts), public tag pages, and
  Markdown About page. Templates get `site.tags` (`name`, `url`): up to 100 tags that
  readers can see on the blog's public articles, by name, for a tag menu.
- Related articles. Templates get `related_articles`: on an article page, up to three
  other articles from the same blog, with the same fields as the cards in `articles`.
  Articles that share a tag readers can see come first, newest first, and the latest
  other articles fill the remaining places. The list is empty on standalone pages and
  on every other page. The layout template gets it too, which is how a theme shows the
  list below the discussion. The articles are only looked up when a template reads the
  list, so a theme that doesn't show them costs nothing.
- Standalone pages, such as Contact or Privacy, marked in the article settings. They're
  served at their own path and listed in the sitemap, but left out of the homepage,
  archive, search, tag and author pages, and the feed. They render with the `page`
  template, which gets the same `article` variables as the article template; the
  built-in and bundled versions leave out the byline, dates, reading time and tags, and
  no discussion section is shown. Theme previews use the newest published page. Their
  structured data is `WebPage` rather than
  `BlogPosting`, and new pages get a `/<slug>` path whatever the path format. The About
  page stays the blog's About text, edited on its About tab. Topics in the blog and drafts categories skip
  the forum's minimum title length, so a page can be called "Contact".
- Author pages at `/author/<username>`, as on Ghost and WordPress, listing an author's
  articles under their name, avatar and bio. Bylines link to them. The bio follows the
  user's profile visibility, and a user with no public article gets a 404, so the URLs
  can't be used to check which usernames exist. Imported author URLs with a different
  slug can be redirected with permalinks. Articles owned by the system user or a bot,
  as imports with no known author are, show no byline and have no author page.
  Templates get `article.authors` (`name`, `url`, `avatar_url`, `separator`) for bylines,
  plus `article.author` (the names joined), `article.author_url` (the first author's
  page) and `article.author_avatar_url` (the first author's avatar), and, on author pages, `page.author` (`name`, `username`, `url`, `avatar_url`, `bio_html`).
- Co-authors, set in the article settings: up to 10 active users credited after the
  topic's owner in the byline and the structured data, staged until the next publish like
  other settings. Their author pages list the article too. Credit only: co-authors get no
  extra editing rights. Names are kept as they were when the article was published.
- A chosen author, set in the article settings: the Author field starts on the topic's
  owner, and searching it credits another person or a group made on the site, such as
  `team`, in the owner's place, ahead of any co-authors, staged until the next publish
  like other settings. The article moves from the owner's author page to the chosen
  author's. Credit only: the discussion topic still belongs to its owner, and a chosen
  author gets no extra editing rights. Neither the owner nor a chosen person can also be
  a co-author. Imports set `author`, a username or a group name, through the same
  metadata as other settings.
  - A person keeps the name they were published under, like the owner does. If their
    account is deleted, the article credits the topic's owner again.
  - A group shows its current full name, so renaming the group renames it on every
    article, and links to its author page at `/author/<group name>`, which lists its
    articles under the group's flair image and, when the group is public, its bio.
    Structured data describes the group as an organization. An editor can only choose
    a group they can see, and automatic groups, such as trust levels, can't be
    credited. If the group is deleted, its articles credit the topic's owner again.
- RSS with stable item identifiers, sitemap, robots, social metadata, and
  `BlogPosting` structured data. Item identifiers come from the article's topic, not
  its path, so after a migration, feed readers subscribed to the old blog's feed see
  each imported article as new once.
- Blog-primary canonical for the discussion landing page; later discussion pages
  keep their page-specific canonical.
- A configurable paper/ink/accent palette, graphic covers, and Liquid-based
  designs, with bundled Editorial-style and minimal-reference examples under
  `branding/`.
- Separate Blogs, Themes, and Settings pages, with a page for each blog (About, Settings, Theme) and focused FormKit editors for named theme drafts, Git imports,
  syntax-highlighted CSS/JavaScript editors, expiring blog-origin previews, and explicit
  activation of immutable snapshots. Editing or pulling a draft never changes readers.
- Automatic light/dark mode, responsive layouts, and a custom-code safe mode.
- The article requires no Ember boot. Full-app discussion loads near the comments.

## Hosting modes

By default the blog is served under `/blog` on the community, for example
`https://forum.example.com/blog/my-article`. It needs no extra hostname, and admins
can pick it as the site homepage.

A blog can instead have its own hostname, such as `https://blog.example.com`, set
as **Custom domain** on the blog's Settings tab (**Admin → Plugins → Blog → Blogs**).
The hostname needs DNS, TLS and routing set up outside Discourse first. A host that
offers custom domains only on some plans turns off the hidden
`blog_custom_domains_enabled` setting elsewhere: the field is then locked and a new
custom domain is refused, while a blog that already has one keeps it. While a dedicated
hostname is active,
`/blog` on the community redirects to it with a temporary (302) redirect, so
dropping the hostname later does not leave browsers stuck on the old one.

### Several blogs

A site can have more than one blog. **Add blog** on the **Blogs** tab asks for a name
and a slug. The main blog stays at `/blog`; another blog lives at `/blog/<slug>`
until it is given a custom domain. Each blog has its own name, address, discussion
category, article address format and theme. All blogs share the drafts category
and the three role groups, so a writer chooses the blog for each draft: from the
**New draft** menu in `/blog-editor`, or in the article's settings until it is
published.

- A new blog starts unpublished: it can be named, themed and written for, but
  readers get a not-found page and nothing can be published to it until
  **Publish blog** is used. The main blog is always published.
- A blog's slug is fixed once it has published articles, so their addresses keep
  working. A slug cannot match a reserved path or the start of a main-blog
  article address.
- A blog can be deleted only while it has no articles or drafts; its discussion
  category is kept. The main blog cannot be deleted.
- The hidden `blog_max_instances` setting (default 10) caps how many blogs a site
  may have, so a host can lower it per plan. Existing blogs keep working when a
  site is over its limit; only adding is refused.
- The hidden `blog_role_groups_enabled` setting (on by default) lets a site choose
  which groups hold the contributor, editor and publisher roles. A host can turn it
  off per plan: staff then hold all three roles whatever groups are saved, the drafts
  category is limited to staff within the hour, and the saved groups take effect
  again when the setting is turned back on.

Enabling the blog claims `/blog` in both modes. A theme or plugin that already
serves its own page under `/blog` stops receiving those requests.

Editorial pages and endpoints live under `/blog-editor` in both modes, and draft
review links under `/blog/review`.

## Installation

The plugin is bundled with Discourse as `plugins/blog`. Until launch its enabled
setting is hidden, so it can only be turned on from the Rails console (step 3).

1. Make sure migrations have run; they create the plugin's tables on every site.
2. For a dedicated hostname only: route both HTTPS hostnames to the same Discourse installation/database. Keep
   the community as the primary/canonical Discourse hostname. On multisite deployments,
   register the blog hostname as an alias in the database connection's `host_names`
   configuration so the correct database is selected before the plugin runs. The
   plugin preserves its configured hostname after database selection; single-site
   deployments do not need a database hostname alias. DNS/TLS/proxy configuration
   must still preserve the original `Host` header. Do not disable hostname checking
   or forward arbitrary untrusted host headers.
3. Enable the blog. The setting is hidden for now, so set it from the Rails
   console: `SiteSetting.blog_enabled = true`. The blog's own admin pages only
   load once it is enabled, so enable first and configure second.
4. Open **Admin → Plugins → Blog → Blogs** and edit the blog: its name, tagline
   and About text on the About tab; its custom domain (dedicated hostname only, no
   trailing slash or path), discussion category, articles per page and article
   address format on the Settings tab; its design on the Theme tab.
5. Leave the categories to the plugin. It creates a private drafts category when the
   first draft is started, shared by every blog and visible only to the blog role
   groups, and a public discussion category for a blog when its first article is
   published. The discussion category is named "Blog" for the main blog and after
   the blog for others ("Engineering Blog"). If that name is taken, the blog shows
   "Needs attention" until a category is chosen on its Settings tab. A chosen
   category must be public; the drafts category is refused. Use a different
   category from core's shared drafts feature.
6. Leave embedding to the plugin too. Publishing an article turns on `embed_full_app`
   and, for a blog on a dedicated hostname, adds that hostname as an embedding host, so
   each article can show its discussion. A blog's **Show discussion on articles** setting
   turns this off for that blog. `embed_full_app` applies to every embedding host, so the
   plugin leaves it off when the site has embedding hosts of its own or allows embedding
   from every origin, and after an admin turns it off. Articles then link to their
   discussion until an admin turns `embed_full_app` on, and the blog's Settings tab says
   so. Do not enable embedding from every origin merely to make this plugin work.
7. Visit `/blog-editor` on the community and create your first draft.

On a dedicated hostname, also make sure a proxy's existing `/robots.txt` or
`/sitemap.xml` handlers do not override the blog routes.

### Local hostnames

This only applies to a dedicated hostname; under `/blog` the blog needs no setup
beyond `bin/dev`. The blog and the community must be the same site: the same scheme and the same
registrable domain, such as `blog.example.com` and `forum.example.com`. Otherwise
the embedded discussion does not receive the community session cookie, and readers
appear signed out in the comments.

Locally, `*.localhost` names reach the Rails server without DNS or hosts-file
changes, and two of them are the same site when they share a parent, for example
`community.dev.localhost` and `blog.dev.localhost`. An environment override sets the
community's hostname for a single run without changing the database. The blog's
hostname is stored on the blog, and the admin form only accepts `https://`, so for
plain HTTP set it from the Rails console:

```ruby
Blog::Instance.find_by(is_default: true).update_columns(url: "http://blog.dev.localhost:3000")
Blog::Instance.clear_cache
```

Set `url` back to `nil` the same way to return to `/blog`.

The simplest setup uses plain HTTP on the Rails port:

```sh
DISCOURSE_FORCE_HOSTNAME=community.dev.localhost \
DISCOURSE_CONTENT_SECURITY_POLICY_FRAME_ANCESTORS=false \
bin/dev
```

Frame-ancestors
protection is turned off because core only allows `https://` embedding hosts to
frame the community, which would otherwise block the discussion. Sign in at
`http://community.dev.localhost:3000`.

To test closer to production, put a local TLS proxy such as Caddy in front of Rails
for both hostnames and run with `DISCOURSE_FORCE_HTTPS=1`, `DISCOURSE_PORT` set to
the proxy's HTTPS port, and an `https://` blog URL on that port. On macOS, use a
port above 1024 (for example 8443) if the proxy only listens on `127.0.0.1`;
unprivileged processes cannot bind ports below 1024 to a single interface. The
embedding host then includes that port, for example `blog.dev.localhost:8443`.

### Backups and hostname changes

Back up uploads as well as the database. Enable `include_thumbnails_in_backups`: a
restore without thumbnails regenerates them by rebaking posts, and articles only
follow within the hour.

A backup carries blog settings, themes, publications, and revisions, but not plugin
source, DNS, TLS, or reverse-proxy configuration. Restore onto a compatible
Discourse build with this plugin installed. Before exposing a restored site, set
the correct blog origin and exact embedding host, and verify both reader and
editorial permissions.

Published articles store their HTML in text columns, so hostname remaps (`discourse
remap` or a restore onto a new hostname) and upload migrations to S3 update them like
posts. Rebakes reach them within the hour: a scheduled job copies a rebaked discussion
post's HTML, such as a refetched onebox or regenerated thumbnails, into its article and
recounts its words for the reading time. It only does so while the post's text still
matches the published revision, so an article never shows text that was not approved.
A hostname remap rewrites the post's text but not the revision, so an article whose
text links to the old hostname stops following rebakes until it is published again.
`bin/rake blog:refresh_articles` copies every discussion post's current HTML into its
article whatever its text. Run it after rebaking posts on a new hostname, or to skip
the wait after rebaking in bulk, once Sidekiq has finished post-processing them.
Verify canonicals, feeds, sitemap, article images, and embedded discussions before
reopening traffic.

### Local demo provisioning

```sh
bin/rake blog:demo
```

Development only. Configures the local origin, categories, and embedding, then
adds three sample articles, a private draft, and labeled sample conversations from
the first admin and two random existing users. Articles and replies that already
exist are skipped, so it is safe to re-run; re-running resets the demo site
settings but does not replace existing article bodies. It never runs automatically
during plugin installation or migration.

## Appearance and custom code

Open **Admin → Plugins → Blog**. **Themes** lists the included designs, then the
saved drafts, and badges the one currently shown to readers; **Blogs** lists each blog, whose About tab holds its name, tagline, and About
content and whose Theme tab picks its design. A design owns its whole look: palette, CSS, JavaScript, and Liquid
templates. Design and color changes are blog-only; they do not restyle the community.

The hidden `blog_custom_themes_enabled` setting (on by default) lets a host offer
custom themes only on some plans. With it off, a site keeps to the included designs
as shipped: creating, customizing, importing, pulling and previewing unsaved edits
are refused, and so is activating a custom theme. A blog already showing a custom
theme keeps it, and existing themes can still be exported or deleted.

Included designs are the built-in **Default** and each folder under `branding/`
with a `blog-theme.json`. They are read-only: activating one stores only its id,
so readers pick up changes shipped with the plugin. **Customize** opens a new
draft prefilled from that design. A folder must pass the same checks as a saved draft
and must not be named `default`; otherwise it is skipped with a warning in the
log, and a spec fails, rather than breaking reader pages.

Included designs show light and dark screenshots from
`public/images/themes/<id>/`. After changing an included design, or adding one,
retake them with `node plugins/blog/script/capture-theme-screenshots.mjs` from
the repository root while the development server runs; the images show that
site's articles. A custom theme shows its own screenshots when it brings them among
its assets (see Theme assets); otherwise it has none.

Draft cards use a shared typographic specimen and the saved draft's paper, ink,
and accent colors. These covers are palette samples, not screenshots: they do not
load a draft's CSS, fonts, JavaScript, or templates into the admin page. Use the
card's **Preview** action to see the complete rendered design.

The template editor uses FormKit's custom-control slot with Ace bound directly to
`field.value` and `field.set`. Variable insertion changes the field programmatically;
the stock code control captures only its initial value. Keep this binding local to
the template editor rather than patching core or remounting Ace after insertion.
CSS and JavaScript fields use the stock code control.

Reader pages always load one built-in stylesheet, `blog.css`, which is a plain
reading layout, followed by the active design's CSS. The bundled design under
`branding/discourse-blog` shows a richer layout built on that base.

Each theme draft carries its palette, Liquid templates, and two
syntax-highlighted code editors:

- **Custom CSS** loads after the built-in theme. It applies to reader pages and
  authenticated blog-layout previews. Use plain CSS, not SCSS or style tags.
  It cannot cross the discussion iframe boundary; that surface is tinted with the
  design's palette instead. Further discussion styling belongs in a forum theme,
  scoped to `html.discourse-blog-discussion body.embed-mode`.
- **Custom JavaScript** runs deferred, after the document is parsed, on blog
  pages. Under `/blog` those pages share the community's origin, so the code has the same
  reach as forum theme JavaScript. It is served as a JavaScript file, so `<script>` markup would be a syntax
  error. To load another script, append the element instead:

  ```js
  const script = document.createElement("script");
  script.src = "https://example.com/widget.js";
  document.head.append(script);
  ```

  The file loads with a CSP nonce and the blog's policy uses `strict-dynamic`, so a
  script it appends runs without allowlisting that origin. The code deliberately does
  **not** run in authenticated previews, in normal community pages, or inside the
  discussion iframe.

Both are administrator-only and publicly downloadable. They are executable/trusted
customizations, not a place for secrets. Saves go through the theme editor and then
through explicit activation, and are audited in staff action logs.
Each code field is limited to 65,536 characters. Invalid CSS/JavaScript is not
silently repaired: test your code before deploying it to readers.

**Recovery:** open a blog URL with `?blog_safe_mode=1` to skip both custom snippets
for that view. A blog's About tab links to the blog and to that recovery view, and
stays usable even if a customization breaks the blog.
Clear the relevant code field in the theme editor, save the draft, and activate it
to remove a customization. The built-in theme still loads in safe mode. CSS and
JavaScript assets are uncached so a reload picks up saved changes.

Stable styling hooks include `.blog`, `.blog__header`, `.blog__brand`,
`.blog__intro`, `.blog-card`, `.blog-article`, `.blog-article__body`, and
`.blog-discussion`. The body exposes `data-blog-page`.
The palette exposes `--blog-accent-color`, `--blog-paper-color`, and
`--blog-ink-color`. Both themes also expose `--blog-canvas`,
`--blog-foreground`, `--blog-muted`, `--blog-rule`, and `--blog-link-color`.

```css
.blog-article__body {
  font-size: 1.2rem;
}
```

```js
const brand = document.querySelector(".blog__brand");
brand?.setAttribute("title", "Written in our community");
```

The unbranded demo setup includes small, editable CSS/JS examples to demonstrate that the
customization pipeline is active. Article cover uploads take precedence over a
design's decorative graphic covers.

## Reader templates

Reader pages use Liquid templates with optional per-theme overrides. Switch themes
through the normal preview/activation interface; no articles or editorial data need
to change. Article previews in the editor use the active theme's templates and CSS,
so they match the published page apart from its custom JavaScript.

## Editorial workflow

1. **New draft** opens the native composer in the private drafts category. Saving
   the topic does not publish it. Internal replies stay on this private topic.
2. Every draft topic shows an editor-only **publication panel** above the first
   post. It states whether the article is a draft, live, live with pending
   changes, scheduled, or unpublished, and offers one primary action.
3. For an existing public article, the public discussion topic shows a banner
   with **Edit privately**, which creates a private working copy and links to it.
   The existing public discussion and its replies keep their IDs.
4. **Settings** open from the panel in three tabs: General (article or page, URL,
   excerpt, cover image, featured), SEO (meta description, canonical URL) and
   Authors (author, co-authors; articles only). **Save settings** stages metadata
   without changing the live article.
5. **Publish** (or **Publish correction** once live) requires confirmation and
   freezes the current draft and settings as a revision, approves it, and copies
   only that frozen article into a separate public discussion (or updates its
   existing first post). It never moves an editorial topic or copies its replies.
   Contributors and editors see **Submit for approval** instead; a publisher then
   previews the submitted revision and chooses **Approve and publish**.
   Publishers may approve their own work.
6. When a live article's working copy drifts, the panel lists which fields
   changed and can show an inline diff against the live revision. While the
   working copy matches the live article there is nothing to publish, so the
   panel offers only **Options → Unpublish**.
7. The menu beside the primary action holds the rarer paths: **Schedule…**
   freezes the draft as it is now and releases it at a local date/time; later
   edits do not change that scheduled release. While a release is scheduled the
   menu offers **Reschedule…**, which freezes the draft again for the new time,
   and **Cancel schedule**. **Ask for approval** lets a publisher request a
   second sign-off. The menu beside **Preview** creates and manages the draft's
   preview links.
8. **Unpublish** withdraws the blog page and cancels scheduling but leaves the
   public discussion accessible. The legacy return-to-drafts endpoint now has the
   same withdrawal semantics and prepares a private working copy; it never moves
   an existing public discussion.

Old paths become redirects only when their replacement revision is published.
Configure the contributor, editor, and publisher group settings alongside native
category permissions: every group with access to the drafts category must also be
in one of the three group settings, or the drafts category is rejected.

## Privacy and security

- Editorial role, ownership where applicable, and topic visibility are checked server-side.
  Personal messages and topics outside the two configured categories cannot be
  published with this interface.
- The public blog always evaluates **anonymous** visibility, even when an editor
  is signed in. Publication alone cannot expose a restricted, unlisted, deleted,
  or hidden source. The first post must also be visible and regular.
- Articles, listings, feed, sitemap, redirects, and topic canonicals use the same
  publication visibility query. A topic moved out of the Blog category disappears
  from the blog; it can become available again if restored while still published.
- **Anonymous cache warning:** Public articles, listings, About and the feed use
  Discourse’s one-minute anonymous response cache when requested without a query
  string; the sitemap does not. The forum root (`/`) is
  excluded when it displays the blog as the site homepage. Content that was public
  may still appear to anonymous readers for up to one minute after a discussion
  is hidden, deleted, or moved to a restricted category. Publish, republish,
  and unpublish through the blog editor invalidate the blog cache automatically.
  Blog configuration and theme changes also invalidate it. To invalidate all
  anonymous blog entries immediately for the current site, run
  `Blog::AnonymousResponses.expire!` in the Rails console. On multisite, select
  the site by its configured database key:
  `RailsMultisite::ConnectionManagement.with_connection("site_db") { Blog::AnonymousResponses.expire! }`.
  This does not clear the forum’s anonymous cache. `_bypass_cache` skips the cache only for
  the request that sends the cookie. Responses still say `private, no-store`;
  do not cache them at a CDN. Already delivered copies cannot be recalled.
- Preview is authenticated on the community, `noindex` and `no-store`; it does not change
  Guardian permissions or enable anonymous share tokens.
- **Secure uploads, login-required sites, and sites that prohibit anonymous file
  downloads are unsupported in this version.**
  Draft text is private, but upload URLs are not access-controlled when secure
  uploads are disabled. Do not put confidential attachments into these drafts.
  Supporting private draft media needs an explicit media-publication design.
- Discourse authentication remains on the community. No API key is exposed to the blog
  browser and cookies are not broadened to the parent domain.

## Rendering and discussion scope

Ordinary cooked Markdown/HTML, images, links, tables, quotes, code blocks, native
`details`, and normal media are server rendered. Internal links and media URLs are
made absolute. The stylesheet intentionally does not import the entire Discourse
theme or application bundle.

Onebox layout lives in the shared `public/blog.css`, not in individual designs.
Keep avatars small, ordinary thumbnails beside the text, and explicitly full-size
media on their own row. When changing these rules, check bare `.thumbnail` images,
`.onebox-avatar`, `.aspect-image` wrappers, and `.aspect-image-full-size` wrappers
at narrow and desktop widths in both color modes. Article images outside oneboxes
must retain their normal sizing. Code oneboxes normalize whitespace around their
line lists, preserving it only inside each line. Check line numbering, indentation,
empty lines, and horizontal scrolling without applying article-list spacing.

Images inside `.blog-article__body` open in a lightbox, except emoji, avatars, site icons,
onebox images, video thumbnails, and images that link elsewhere. The article cover
and other images outside the body do not.

Syntax highlighting is progressive enhancement in the shared reader. Only articles
with eligible code blocks load the minified core module and the site's existing
language bundle, asynchronously during an idle period (with a timer fallback).
The core module is served locally from the installed frontend assets at a
content-addressed URL; no third-party CDN or Ember application is loaded.
`highlighted_languages` controls available grammars, and `autohighlight_all_code`
controls unlabelled blocks. Explicit `lang-auto` blocks use bounded detection.
Plain-text, opted-out, already highlighted, unknown-language, and oversized
blocks remain readable without decoration. Numbered code oneboxes retain their
line lists, blank lines, and multiline token context. Syntax colors reuse the
site's light/dark palette. Network failures leave the original code intact.

Run the standalone reader checks from the repository root with
`node --test plugins/blog/test/browser/*.test.mjs`. The highlighting
checks use the repository's Playwright Chromium installation and exercise actual
minified modules, CSP, cross-origin language loading, and DOM preservation.

Complex cooked-content widgets (poll interaction, client-side math, galleries,
and arbitrary plugin decorators) are not a complete match
for the full topic renderer yet. The article links to the community for that experience.
The full discussion does use the existing Discourse application and its features.

The embed is deferred, not weightless: interaction loads Discourse. It currently
waits for a trusted, post-render readiness message before revealing the iframe,
so the initial unstyled document does not flash against the blog. Script failures
or a 30-second readiness timeout show an accessible fallback instead of leaving
a blank frame. It uses a plugin-managed content-resizing iframe (280px minimum, no maximum height). The iframe expands with its content, including live changes, rather than
creating a second scrolling region. The embedded conversation uses the configured
paper, ink, and accent colors of the active design, which the blog sends to the
frame, with dark-mode support. Styles are scoped
to `html.discourse-blog-discussion body.embed-mode`; ordinary forum pages and
other embeds are unchanged. Historical small-action rows, the topic map, progress counters, redundant topic
footer actions, and development overlays are hidden in this reading view; the full history remains in the community.

Existing login, composer, live
updates, moderation, and closed-topic behavior are reused. An **Open in the community**
link always remains available. Same-site HTTPS subdomains are the intended v1
setup; unrelated domains and browser storage restrictions need separate testing.

The sitemap currently contains at most 50,000 article entries; very large archives
need a paginated sitemap index before deployment. There is no WordPress importer,
newsletter, subscription system, page builder, or multilingual publishing in this
iteration.

## Development and tests

```sh
bin/rake db:migrate
LOAD_PLUGINS=1 RAILS_ENV=test bin/rake db:migrate
bin/rspec plugins/blog/spec/
bin/qunit --target blog
pnpm exec playwright install chromium --only-shell
node --test plugins/blog/test/browser/*.test.mjs
```

The browser tests require the Chromium headless shell matching the installed
Playwright version. Re-run the install command after updating Playwright.
The reader's syntax-highlighting module and its license are packaged in
`vendor/highlightjs/` inside the plugin, so production does not require
`node_modules` or a modified core asset-copy script. The browser tests exercise
that packaged module against core's language registrations. See
[`vendor/highlightjs/README.md`](vendor/highlightjs/README.md) when updating it.

Core's linters cover the plugin (`bin/lint --fix plugins/blog`), with `vendor/`
excluded from ESLint. As a bundled plugin, its tables are part of core's
`db/structure.sql` and model annotations, so regenerate those after adding a
migration (`bin/rake db:dump_structure`, `bin/rake annotate:clean`).

### Runtime lifecycle safeguards

The plugin packages its reader highlighter independently of core runtime assets.
Regression request tests run without core's vendored asset directory, and browser
tests use the packaged module rather than a development dependency copy.

Review snapshots retain upload references independently of the working draft.
Revocation and hard deletion release those references immediately; an hourly job
releases references for expired reviews, even when the blog is disabled. The
upgrade migration backfills original, optimized, and short-URL upload references for
existing active snapshots. Run migrations before enabling upload cleanup after an upgrade.
Already-deleted uploads cannot be recovered by the migration.

Sites with `prevent_anons_from_downloading_files` enabled are unsupported, alongside
login-required sites and secure uploads. Public blog and review requests fail
closed, publication/review creation is blocked, and the editorial dashboard shows
an actionable configuration error. The plugin never bypasses upload permissions.

## Compact articles in the forum

Published articles of at least 250 words receive a compact first-post presentation
when viewed as forum topics: the editorial excerpt, a link to the blog, and an
**Expand article here** button. The same button can collapse the article again.
Expansion yields the original cooked-content renderer, preserving code, images,
links, decorators, and normal quoting behavior. Expansion state is retained in the
post's decorator state while its component lives.

The complete raw/cooked post is never replaced or truncated. Short announcements,
unpublished topics, private drafts, blog-layout previews, and embedded discussion
rendering are unchanged. Search/context URLs and article-heading fragment links
show the complete post directly. The existing blog-primary canonical is unchanged.
The presentation uses the `post-content-cooked-html` wrapper outlet; themes can
style `.blog-post-summary` without reaching into cooked article content.

## Finding articles in the editor

`/blog-editor` does not download the whole library. It fetches 20 results at a
time and loads the next page as you scroll near the end of the list, while another
page exists.

The All, Drafts, Published, Not on the blog, and Pages filters run on the server
before pagination. Not on the blog means discussions in the public publication
category which are not currently live articles; private drafts have their own
filter. Pages lists standalone pages, which are also marked with a Page badge.
Search matches titles, slugs, and stored article paths case-insensitively,
across the entire authorized editorial collection, not just downloaded entries.
Search and status apply to every page that loads and are kept in the URL, so a
filtered view survives a reload; changing either starts at the first page. Search input is bounded to 100 characters and SQL wildcards are
escaped. Ordering uses update time and ID, with duplicate rows suppressed when
appending pages if entries move between requests.

The publication panel's settings and schedule forms, theme editor, identity form, and editor search use FormKit. Article
path and excerpt use `@format="full"`, rather than custom input-width CSS. The
public archive's lightweight GET search remains semantic server-rendered HTML;
booting Ember/FormKit there would defeat the no-application-required reader page.

### Theme import and export

The Themes page supports importing a public HTTPS Git repository or a blog theme ZIP
(up to 10 MB and 1,000 archive entries). Both create a new, inactive draft. Export in
the theme editor downloads the **last saved draft**, not unsaved edits or the active
snapshot. Save changes before exporting.

Exports use the same version-2 source layout as Git imports:

- `blog-theme.json`: `version`, `name`, `accent_color`, `paper_color`, `ink_color`,
  and an optional `description` (up to 200 characters) shown on the theme's card
- `blog.css` and `blog.js`
- `templates/{layout,index,article,page,about,not_found}.liquid`
- `assets/`: the theme's own fonts and images (see below)

Empty template files retain the built-in fallback. Archives may contain these files
at the root or inside one enclosing directory. Import applies the same per-file size
and template validation as Git imports; archive contents are never extracted to disk.
Theme IDs, revisions, Git source metadata, activation state, and site identity settings
are not exported. An imported ZIP is an independent draft with no Git connection.
Core Discourse forum theme ZIPs use a different format and cannot be imported here.

### Theme assets

A theme can bring its own fonts and images in an `assets/` folder, in a ZIP or a Git
repository. Each file is stored on the site as a theme upload when the theme is
imported or pulled, so the theme needs nothing hosted elsewhere.

Refer to a file by its path:

```css
@font-face {
  font-family: "Brand";
  src: url("assets/fonts/brand.woff2");
}
```

```liquid
<img src="{{ assets["logo.svg"] }}" alt="">
```

In `blog.css`, every `url(assets/...)` is swapped for the stored file's address when
the stylesheet is served. In templates, `assets` maps each path under the folder to
that address. A path that matches no file is left as written in CSS and is empty in a
template, where the theme preview flags it.

- Allowed types: `woff2`, `woff`, `ttf`, `otf`, `png`, `jpg`, `jpeg`, `gif`, `webp`,
  `avif` and `svg`. The site's `theme_authorized_extensions` and upload size settings
  apply too.
- Screenshots: `assets/screenshots/light.*` and `assets/screenshots/dark.*` (`png`,
  `jpg`, `webp` or `avif`) are shown on the theme's card on the admin Themes page, in
  place of the palette sample. Either one alone works. Included designs use 800×600
  images.
- SVG files are cleaned as they are stored: scripts, event handlers and references
  to other files are removed, and only basic drawing elements (shapes, paths, text,
  gradients, clip paths, `style`, `use`) are kept. Masks, patterns and embedded
  images are dropped, so check such a file after importing it.
- Limits: 50 files, 4 MB each and 10 MB together, in folders up to three deep. Names
  use letters, numbers, dots, dashes and underscores. Hidden files are skipped.
- Files travel with the theme: an export includes them, an activated copy keeps the
  ones it was activated with, and a draft started from another draft keeps using that
  draft's files.
- Files change only through an import or a Git pull. The theme editor lists them but
  does not add or remove them, and included designs do not use this folder.
- Files are served from the site's upload storage, through its CDN when one is set.
  A blog on its own hostname loads fonts from another origin, which the standard
  Discourse web server configuration allows for font files.

<!-- Temporary change to test CI -->
