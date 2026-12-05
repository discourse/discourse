# Select payload analysis

Measured on 2026-11-24 against integration commit
`22a124c4518fc5cc895b9335589b432029789de8` and its merge base with `origin/main`,
`640eb32102baa193601a119610ff231477b2f81b`. Later working-tree edits are outside these measurements.

The new select directory ships about twice the compressed own code of the old select-kit
directory. The branch adds 90.4 KiB to the initial JavaScript load; straightforward cleanup
prototypes recover 4.5 KiB. Material further reductions need a loading-boundary change or a
measured reduction in the new implementation, rather than relying on rollout cleanup alone.

## Production measurements

Builds used isolated copies, the frozen lockfile, installed dependencies, and
`EMBER_ENV=production CI=1 pnpm build`. Sizes below are bytes divided by 1024. The initial
load is the `discourse` entry plus the transitive closure of its static chunk imports, counted
once per chunk. Brotli files use the production build's quality 11 compression.

| Normal build | Minified JavaScript | Brotli JavaScript |
| --- | ---: | ---: |
| Merge base | 5,604.2 KiB | 1,100.1 KiB |
| Integration commit | 6,034.1 KiB | 1,190.5 KiB |
| Difference | +429.9 KiB | **+90.4 KiB / +8.2%** |

The [PR bot report](https://github.com/discourse/discourse/pull/41534#issuecomment-7117709614)
measured the earlier commit `fca49548b2cb969c3c817872a79395409fb10f42`: 1,126,548 →
1,218,805 bytes compressed, versus 1,219,089 bytes at the measured integration commit.
Its per-module additions are rendered lengths before minification, not compressed download
costs. For example, its 40 KiB `select-engine.ts` entry must not be interpreted as 40 KiB
of additional network traffic.

### Old and new own code

A second build extracted each directory into its own chunk, without recursively capturing
dependencies. The emitted chunks were checked to contain only modules from the intended
directory. This measures each directory's compiled code compressed together, including its
recipes or specialized controls, but excludes shared framework, ui-kit, model, search and
application registration code located elsewhere.

| Directory and revision | Minified own code | Brotli own code |
| --- | ---: | ---: |
| `select-kit/`, merge base | 142.0 KiB | **25.9 KiB** |
| `select-kit/`, integration commit | 148.5 KiB | **28.0 KiB** |
| `app/ui-kit/select/`, integration commit | 240.2 KiB | **49.8 KiB** |

New versus base select-kit: **+23.9 KiB, 1.92×**. New versus retained select-kit on the same
branch: **+21.7 KiB, 1.78×**. These compare code directories, not functionally identical APIs.

Chunk extraction changes compression and export overhead: the grouped integration build's
initial load is 1,222,891 bytes, versus 1,219,089 in the normal build. The grouped base is
1,124,905 bytes, versus 1,126,548 normally. These own-code figures therefore describe scale;
they are neither exact marginal deletion savings nor a decomposition of the 90.4 KiB delta.
Adding the new directory also changes consumers, supporting models, helpers and shared code.

**Completion does not currently delete select-kit.** [Rollout decisions and promotion](ROLLOUT.md)
and [Phase 5 exit criteria](PHASE-5.md) explicitly retain select-kit, its styles,
`compat-modules`, the `modifySelectKit` bridge and `DNativeSelect` for third parties. The
28.0 KiB cannot be subtracted from the finished payload under the accepted plan. Moving that
code off the initial load would be a separate compatibility/loading change.

### The 30 percent target and recipe loading

An earlier expectation was approximately 30% growth for the base package. The
revision and scope of that earlier measurement have not yet been identified. Using the
measured old-family size of 25.9 KiB as a provisional denominator gives a 33.7 KiB target.
The current new-family size of 49.8 KiB exceeds that by 16.1 KiB, requiring approximately
32% reduction in that directory's compressed own code to reach it.

A further attribution build separated the generic implementation from recipes and the
legacy adapter:

| Extracted group | Brotli own code |
| --- | ---: |
| Generic select implementation, excluding recipes and adapter | 38.5 KiB |
| Recipes and their internal helpers | 11.8 KiB |
| Legacy bridge and legacy-row adapter | 1.4 KiB |

These groups were compiled from the same measured revision. More chunk boundaries add
overhead, so their sum is not the earlier single 49.8 KiB chunk. Even the isolated generic
implementation is approximately 49% larger than the entire old-family denominator; that is
not a like-for-like comparison with an identified old generic base package.

**This split is attribution, not an initial-load saving.** The normal production graph
includes every recipe module in the initial static-import closure, including all 11 public
recipe components. Whether a particular page renders one does not affect the download.

A separate prototype excluded `ui-kit/select/recipes` from eager compatibility registration.
Initial load fell from 1,219,089 to 1,218,149 bytes: only 940 bytes / 0.9 KiB. Ten public
recipes remained in the initial load through eager consumer imports. The persistent topic
list recipe dropped out, but the remaining recipes did not acquire useful lazy boundaries.
This is not a shipping recommendation: excluding public recipe registration also changes
their availability to independently built plugin and theme consumers.

The payload target must include recipes wherever they remain eagerly shipped. Recipe-level
savings require both consumer loading boundaries and compatible public module exposure;
moving code into recipe directories or counting it separately does not achieve that.

## Measured cleanup opportunities

All prototypes below ran only in an isolated checkout. They establish build-size changes,
not browser behavior or a patch ready to merge. Each row starts from the normal integration
build unless it explicitly says otherwise; reductions must not be added as if independent.

| Prototype | Initial Brotli bytes | Reduction |
| --- | ---: | ---: |
| Normal integration build | 1,219,089 | — |
| Exclude root select internals from eager app registration | 1,217,753 | 1,336 bytes / **1.3 KiB** |
| Same exclusion plus diagnostic guards | 1,217,337 | 1,752 bytes / **1.7 KiB combined** |
| Remove direct rollout fallback template branches only | 1,216,140 | 2,949 bytes / **2.9 KiB** |
| All three cleanups together | 1,214,450 | 4,639 bytes / **4.5 KiB** |

### 1. Stop publishing private implementation modules eagerly

[`rolldown.config.mjs`](../../frontend/discourse/rolldown.config.mjs) exempts only `static`,
`admin` and `workers` through `staticAppPaths`. The installed resolver includes other app
files in its compatibility entrypoint with namespace imports and publishes every export.
Consequently, private select modules become independent eager roots, including otherwise
unused exports such as test reset helpers.

The measured change adds `ui-kit/select/-internals` to `staticAppPaths`. Public components,
`select-engine.ts` and recipes remain registered, and their ordinary imports still retain
the internal classes they use. This aligns with the select README's private-module boundary.
The experiment does not cover nested recipe `-internals` directories.

This is a small direct saving and a prerequisite for meaningful lazy loading. It cannot by
itself remove the engine or its rendering features. Validate public plugin/theme imports
and internal test imports before shipping the build configuration change.

### 2. Guard diagnostic preparation as well as warning bodies

Several production computations survive after their warning/assertion bodies disappear:

- [`select-texts.ts`](../../frontend/discourse/app/ui-kit/select/-internals/engine/select-texts.ts):
  `#evaluate` and `#translate` perform translation-key regex/locale lookups and construct
  warning strings before calling a warning helper that immediately returns in production.
- [`list-composer.ts`](../../frontend/discourse/app/ui-kit/select/-internals/engine/list-composer.ts):
  `buildRows` creates an `originals` map and prepares an array solely for
  `#assertDistinctExtras`; paged grouping maintains `#boundaryKinds` solely to diagnose a
  boundary changing kind. `#trackExtension` already returns false in production.
- [`customizations.ts`](../../frontend/discourse/app/ui-kit/select/-internals/engine/customizations.ts):
  the constructor's case-insensitive text-key collision scan remains after `assert` strips.

The prototype guards these preparations with `DEBUG`, including the diagnostic map
allocation. Both translation-warning strings were present in the normal production output
and absent in the prototype. The additional compressed reduction over opportunity 1 is
416 bytes, with the separate benefit of avoiding the diagnostic work at runtime.
Keep ordinary translation, grouping, fallback/error reporting and first-report state intact.

### 3. Remove core fallback branches when the flag becomes permanent

The prototype selects the new branch of direct template `if`/`unless` conditions whose path
is `enable_new_select_controls`. It transformed 140 direct `if` blocks in 94 app/admin files,
including one chained condition. Two compound conditions remained untouched. JavaScript,
unused imports, legacy helpers, bundled-plugin branches and legacy compatibility registration
were left in place. Parsing and template-range integrity checks ran before writing the copy.

For example, [`bread-crumbs.gjs`](../../frontend/discourse/app/components/bread-crumbs.gjs)
currently compiles both the new category filter and the old `CategoryDrop` branch. Removing
the fallback saves consumer code, but the old component implementation remains in the eager
compatibility registry. All 97 old select-kit module entries remained in the prototype's
initial-load report. The measured 2.9 KiB is a partial cleanup experiment, not a prediction
for the eventual fully migrated branch.

The combined build of opportunities 1–3 recovers **4.5 KiB**, leaving **85.8 KiB** of initial
growth over the merge base. Most of the current 90.4 KiB increase remains.

## Larger opportunities requiring a prototype

### 4. Separate closed-trigger code from open-panel code

[`d-select.gts`](../../frontend/discourse/app/ui-kit/select/d-select.gts) imports the panel and
windowed option list statically. The panel imports the selection strip, and the list imports
`DVirtualList`. [`select-host.ts`](../../frontend/discourse/app/ui-kit/select/-internals/coordinators/select-host.ts)
also constructs loading-feedback, windowing and announcement coordinators eagerly.
[`d-select-list.gts`](../../frontend/discourse/app/ui-kit/select/d-select-list.gts) is another
public eager root for the same panel/list implementation.

A cached import of an open-panel implementation could defer rendering, list-only coordination
and virtualization work until interaction, optionally prewarmed on focus or pointer intent.
Retain selected labels, accessible names and closed-state selection announcements in the
initial shell. Every static registration/import root, including `DSelectList`, must be
addressed together or the proposed split will save nothing.

This is the strongest architectural candidate for the new system's initial cost, but its
compressed saving is unmeasured. Verify first-open focus, keyboard navigation, mobile opening,
load failure/retry and screen-reader announcements. This defers bytes; it does not eliminate
total code, and an unconditional startup import would still charge every first page view.

### 5. Make retained legacy availability conditional on actual need

Keeping the old API available does not inherently require downloading it on sites that do
not use it. A separate legacy entry could preserve availability while a dependency-aware
loader skips it for fully migrated sites. This is a proposal beyond the current rollout plan,
not a recommendation to remove compatibility.

The roots that must be addressed include:

- [`app.js`](../../frontend/discourse/app/app.js) registers the eager
  [`select-kit/compat-modules.js`](../../frontend/discourse/select-kit/compat-modules.js) glob.
- [`select-kit-modify-class-deprecation.ts`](../../frontend/discourse/app/lib/select-kit-modify-class-deprecation.ts)
  independently imports that entire map for class identity checks.
- [`plugin-api.gjs`](../../frontend/discourse/app/lib/plugin-api.gjs) and
  [`register-reviewable-user-search-options.js`](../../frontend/discourse/app/initializers/register-reviewable-user-search-options.js)
  import `CUSTOM_USER_SEARCH_OPTIONS` from the old user chooser. Move the registry to a
  small shared module before attempting a legacy split.
- [`select-engine.ts`](../../frontend/discourse/app/ui-kit/select/select-engine.ts) imports
  the legacy bridge synchronously; `DSelectList` imports it and the old callback registry too.

Plugin/theme imports use synchronous module lookup. Any conditional loader must know legacy
requirements and make the exports available before evaluating consumers; replacing a
synchronous bridge callback with an async import changes its contract. Moving an unconditional
legacy import into awaited boot code only changes the analyzer's static boundary, not the
user's startup download. No compressed saving is claimed for this proposal.

### Smaller refactors to measure before adopting

[`SelectArgsView`](../../frontend/discourse/app/ui-kit/select/-internals/engine/select-args.ts)
copies many constructor options into separate private fields and then forwards them through
getters. Compacting capture could remove plumbing, but private field names already minify
well; an options object may retain longer names. Preserve snapshots, live callbacks, nullish
fallbacks and callback receivers. This has no measured size benefit yet.

`ListComposer.buildRows` and `pasteOptions` repeat source/extras normalization. A shared helper
could reduce it, but preserve callback order and memoized versus peek resolution. The held-option
pipeline has different authority/retention rules and is not established duplication.

The chip and selection-strip templates repeat their icon/unresolved/custom-label branch.
They already share icon and label parts; an extra content component needs a build measurement
to establish a benefit. Their focus and removal behavior differ, so merging whole controls
is not justified by the repeated markup.

Type declarations and comments do not explain the compressed cost. Neither option-resolution
caches nor accessibility behavior have been established as removable payload waste.

## Recommended investigation sequence

1. **Establish the budget and a stable comparison.** Recover the earlier 30% measurement's
   revision and scope if available. Track both new-family own code and the whole initial-load
   delta using the same production inputs. Include every eagerly shipped recipe in the
   budget. The 33.7 KiB figure above is provisional, not a verified historical contract.
2. **Locate the growth before choosing a redesign.** Build a few historical checkpoints
   around the earlier measurement and substantial engine changes, using each revision's
   compatible build inputs. Reconcile supporting model/helper changes, consumer migrations
   and chunk/compression effects with the full initial-load delta. The extracted 49.8 KiB
   group cannot be subtracted from 90.4 KiB to obtain an exact unexplained remainder.
3. **Take the small cleanup separately, then measure structural prototypes.** Root internal
   registration and diagnostic guards yielded 1.7 KiB combined in the prototype. Review
   option resolution, list composition and customization/text processing for simplification;
   the present review does not establish that their semantic layers are redundant. Try one
   change per isolated production build, preserve observable contracts, and keep a refactor
   only when its size benefit and behavior are demonstrated. Do not spend the entire pass
   on constructor or template deduplication without evidence of material savings.
4. **Prototype one genuine loading boundary if simplification leaves a material gap.** The
   open-panel implementation is the first candidate. Account for `DSelectList`, coordinators,
   registry roots and eager consumers together. Compare first-page and first-open network
   traffic, first-open latency, focus and announcements. For recipe deferral, the owning
   consumer's loading boundary and public module availability must be part of the design.
5. **Reassess scope against the measured result.** If the budget still cannot be met, make an
   explicit choice about optional features, their loading API, or the accepted budget before
   further feature expansion. Retaining third-party select-kit compatibility stays a separate
   constraint; do not silently trade it away for a smaller report.

The next deliverable should be a small set of measured prototypes and their behavioral
tradeoffs. A broad engine rewrite or an async-loading conversion needs a separate design once
those results identify the highest-value boundary. Planned permanent-rollout cleanup remains
separate from changes that can safely ship while the flag is reversible.

## Reproducing the comparison

For the ordinary branch comparison, use the repository's existing analyzer:

```sh
node script/bundle_analysis/analyze.mjs --base-ref origin/main --build-head
```

For revision-stable measurements, build isolated copies of the two SHAs above with the
frozen lockfile and `EMBER_ENV=production CI=1`. Read their
`dist/assets/js/bundle-analysis-*.digested.json`; sum `brotliSize` over the `discourse`
entry's static-import closure. A development build has no comparable Brotli measurements.

For own-code attribution, wrap each isolated checkout's normal Rolldown configuration with:

```js
import config from "./rolldown.config.mjs";

config.output.codeSplitting = {
  groups: [
    {
      name: "select-new",
      test: (id) => id.includes("/app/ui-kit/select/"),
      includeDependenciesRecursively: false,
    },
    {
      name: "select-old",
      test: (id) => id.includes("/discourse/select-kit/"),
      includeDependenciesRecursively: false,
    },
  ],
};

export default config;
```

Run `pnpm exec rolldown -c <wrapper-file>` under the same production environment. Locate the
chunks by their module membership, because the chunk-naming plugin renames shared chunks.
Verify their contents before reading the compressed sizes. This configuration is an attribution
experiment, not a proposed shipping change.

These measurements cover core JavaScript. CSS, translation assets, separately built plugins,
runtime CPU/memory and first-interaction latency require their own measurements.
