# Discourse Blog

A standalone version-2 reader theme inspired by https://blog.discourse.org/ as
observed on September 9, 2026. It reproduces the lavender background, rounded
white cards, prominent lead story, three-column desktop listing, purple links,
and bold sans-serif headings paired with serif summaries and article text.

The header and footer follow the reference's layout: the brand, a centered menu and a
call-to-action button above, and a brand column beside link columns below, with a
menu button on small screens. They are filled with this site's own links (Home,
About, Archive, RSS, its tags and the community), not the reference's. The listing
has the reference's Tags menu, built from `site.tags`, and each card shows its first
tag above the title. A blog with no tagged articles shows an "All articles" link in
the menu's place.

Below an article's discussion, a row of up to three cards links to more articles,
built from `related_articles` in the layout template. Like the reference's, the cards
have no heading and no images.

The theme keeps this site's identity, approved articles, author names, archive
search, feeds, and native discussion section. It does not copy the reference's
marketing links, logo, article images, analytics, or scripts. Article bylines
show the first author's avatar.
A title-based graphic supplies the lead cover when the article has no image.
System fonts avoid additional font downloads and font-related layout shifts.

## Install and edit

This folder ships as an included theme, listed under **Admin → Plugins → Blog →
Themes**. It is not activated automatically. Preview or activate it from its card,
or use **Customize** to create an editable draft from it.

To start your own Git theme from it, copy `blog-theme.json`, `blog.css`, and
`templates/` to the root of a public Git repository and use **Import from Git**. No build step or JavaScript
is required: the menus are `details` elements and a checkbox. Palette fields remain configurable, and the stylesheet uses the
reader's light/dark palette. Layout, homepage/archive, article, About, and
not-found templates are included.

The listing uses real archive search instead of the reference's external search.
Preview search forms retain the signed capability. All page templates preserve
normal pagination, accessible navigation, and the core-owned content/discussion
slot; no publication or permission behavior changes.

## Checks

Request coverage is in `spec/integration/themes_spec.rb` under
"Discourse Blog reference theme". It renders each page through a signed preview,
checks for Liquid diagnostics and the discussion slot, confirms activation is
unchanged, and verifies empty listings and preview-aware search fields.
