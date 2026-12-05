# To do

The one list of open work for the Wireframe editor. If something needs doing, it goes here, even when its design lives in another document. Tick an item in the commit that finishes it, and delete ticked items once a section is done.

The first version is deliberately small: an editor for the homepage, where every edit is saved to a named layout (a theme component) and never to the theme itself. [#45341](https://github.com/discourse/discourse/pull/45341) brings that model. Unless an item says otherwise, the bugs below were found while reviewing it and their file names refer to its code.

"Reproduced" means the bug was seen happening. "From reading" means it was only found in the code, so confirm it before fixing it. Every fix starts with a failing test.

## 1. Get the branch moving

- [x] Merge [#45341](https://github.com/discourse/discourse/pull/45341) into `feature-wireframe-plugin`. Do this before merging `main`, so the conflicts are solved once.
- [x] Merge `main` (merge, never rebase). Done on 2026-12-05.
- [ ] Get CI past its setup step. It stops there because its image has a newer Ruby than the branch accepts. The `main` merge should fix this.
- [ ] Get `pnpm lint:types` passing. `main` now checks everything in strict mode, which took the branch from 9 errors to 645, all in files this branch adds or changes. About 390 of them have one cause outside the branch: the generated `@glimmer/component` types import their base class from a file that isn't in the bundle (`frontend/discourse-types/process-package-json.js`, `dts-generator.ts`), so `this.args` is unknown in every plugin component. Fix that on `main` first.
- [ ] Convert `d-fit-swap.gjs`, `marked-text.gjs` and `modifiers/d-fit.js` in `frontend/discourse/app/ui-kit` to TypeScript. `main` now requires it there, so lint fails.

## 2. Bugs to fix before anyone relies on the editor

Until these are fixed, don't use the branch on a site whose homepage matters.

- [ ] **Discard after Save goes back too far.** The canvas returns to the layout from when the editor opened and shows no unsaved changes, so the next save can overwrite the good version. Saving never updates the version that Discard returns to. The same gap is in the path that overwrites after a conflict. Older than #45341. Reproduced. `wireframe-staging.ts` (`#processPublishResult`, `#resolvePublishConflict`), `wireframe-mutation-engine.ts` (`captureBaseline`)
- [ ] **Edit in the admin list can publish to the wrong theme.** The link has no `preview_theme_id`, so the layout is installed on whichever theme the admin is using. Reproduced. `designs-list.gts`
- [ ] **Renaming an unpublished layout marks it Published.** It isn't live, and choosing Published afterwards does nothing. Reproduced. `wireframe-staging.ts` (`registerDesign` is called without `inUse`)
- [ ] **The gear on an unselected block opens the selected block's settings.** Reproduced. "Select parent" and "Detach" in the same strip also act on the selected block (from reading). `block-toolbar.gts`
- [ ] **Deleting a theme hides the layouts made on it** from both admin lists, even while another theme uses them. Reproduced. `block_layout_companion.rb`, `plugin_setup/theme_components.rb`
- [ ] **Grids can't be resized when the canvas is narrower than 40rem**, for example in a 1400px window with the sidebar and both panels open. The grid collapses to one column and hides its handles. The collapse is older; #45341 removed the two ways around it, "Expand for editing" and the "never collapse" setting. Reproduced. `wireframe-chrome.scss`, `_layout.scss`

## 3. Smaller bugs

- [ ] Three 1/3 columns wrap onto a second line. The width calculation takes off one gap whatever the number of columns. Reproduced. `blocks/builtin/layout.gts` (`--d-block-row-basis`)
- [ ] Leaving the editor on an unused layout keeps it on screen as if it were live. Reproduced. `wireframe-workspace.ts`
- [ ] The layout switcher never marks the current layout for screen readers. Reproduced. `design-title.gts` (`aria-current` uses `isEditing` instead of `isCurrentDesign`)
- [ ] Preview links ignore the subfolder on sites installed in one. From reading. `wireframe-draft-preview.ts`
- [ ] Arrow keys in a carousel inside another carousel move both. From reading. `ui-kit/d-carousel.gts`
- [ ] After resizing a grid cell by dragging, the inspector's Column and Row fields keep the old values. Older than #45341 and not rechecked since. [GRID_RESIZE_VERIFICATION.md](GRID_RESIZE_VERIFICATION.md)

## 4. Tests

- [ ] Update the three `upcoming-events-block-test.gjs` tests in `discourse-events`. They look for the block's own heading, but #45341 made the panel frame the default, so the title is now in the frame's header.
- [ ] Update the four system specs that look for old palette names or markup: three in `wireframe_drag_and_drop_spec.rb` and one in `wireframe_drop_preview_alignment_spec.rb`.
- [ ] Find out why the Card system specs time out with "waiting for client to settle". 11 failed this way with #45341, and five of those also fail without it. They were only run in one environment, so check them in CI first.
- [ ] Recheck `edit_wireframe_images_spec.rb` "keeps composition controls grouped across inspector widths". It failed before #45341 and not with it.
- [ ] Replace the spec that reloads and publishes a private Card draft, since the editor no longer has private drafts.

## 5. Before merging into `main`

These reach sites that don't use Wireframe.

- [ ] **The header search disappears while a Welcome banner block is below the fold.** Core's logic assumes that the banner is at the top of the page. Reproduced. `welcome-banner-search.gjs`
- [ ] **Bring back the message for admins on an empty custom homepage.** Without Wireframe, admins now see a blank page. From reading. `templates/discovery/custom.gjs`
- [ ] Decide whether the new markup of the post image carousel ships with Wireframe or in its own pull request.
- [ ] Decide how to land the branch: in one piece, or as a series of smaller pull requests with the core parts first.

## 6. Decisions

- [ ] Should `custom_homepage` be on by default? With Wireframe enabled and no published layout, members keep the normal homepage but admins get an empty "Start building" page at `/`.
- [ ] What happens to the private drafts code? The editor no longer saves or opens drafts, but the table, endpoints and cleanup job are still there. Either remove them or plan their return.
- [ ] Which hidden parts come back, and when? Layers, Issues, Conditions, raw JSON and viewer simulation are switched off in `panel-switcher.gts`, `inspector-panel.gts` and `view-drawer.gts`.
- [ ] When does the editor open up beyond the homepage? The list of outlets is in `lib/editor-outlets.ts`.

## 7. After the first version

The designs are in these documents. Their status is what each document says, and wasn't checked against the code.

- [ ] Blocks hidden from the palette, and what each one needs: [BLOCK_EDITOR_READINESS.md](BLOCK_EDITOR_READINESS.md)
- [ ] Inspector controls, including theme colors: [COMING-NEXT-INSPECTOR-CONTROLS.md](COMING-NEXT-INSPECTOR-CONTROLS.md)
- [ ] Carousel slide manager, Accordion, Table cells and recent posts: [COMING-NEXT-LAYOUT-BLOCKS-P4-P6.md](COMING-NEXT-LAYOUT-BLOCKS-P4-P6.md)
- [ ] Resizing grid rows: [COMING-NEXT-GRID_ROW_RESIZE.md](COMING-NEXT-GRID_ROW_RESIZE.md)
- [ ] Translating the text in layouts: [COMING-NEXT-BLOCK-LAYOUT-I18N.md](COMING-NEXT-BLOCK-LAYOUT-I18N.md)
- [ ] A replacement for data blocks with nothing to show: [COMING-NEXT-FALLBACK-BLOCK.md](COMING-NEXT-FALLBACK-BLOCK.md)
- [ ] Patterns, per-size content, and keyboard gaps on the canvas: [REVISIT.md](REVISIT.md)

## 8. Documentation

- [ ] Update the README. It still says the editor is read-only.
- [ ] Update `PLAN.md` and `COMING-NEXT-LAYOUT-PERSISTENCE-OVERVIEW.md` for named layouts.
- [ ] Remove plans that are finished or replaced: `COMING-NEXT-KERNEL-DISSOLUTION.md` (the services it plans exist), `COMING-NEXT-QUNIT-FILTER-PIPE.md` (`bin/qunit --filter` now takes plain text), `REMAINING_WORK_PLAN.md` (carried into the P4-P6 document) and, after #45341, `COMING-NEXT-TOOLBAR-OVERFLOW.md`.
