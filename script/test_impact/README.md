# Test impact analysis

Runs only the specs a change can affect, from a map of what each spec file
depends on. Experimental.

## Recording a map

`TEST_IMPACT_RECORD=1` makes every RSpec process record, per spec file:

- the methods it ran, and the lines it ran outside methods (class-level
  blocks: scopes, callbacks, event handlers);
- the site settings it read;
- the translation keys and locales it looked up;
- the non-Ruby files in the repository it read (fixtures, templates, data);
- the tables its queries named;
- the gems whose methods it ran (and, for the suite, the gems that loaded,
  ran at boot, or have native extensions);
- what it read and looked up as it loaded, such as a data file it generates
  examples from;
- for system specs, the browser JavaScript functions it ran.

Ruby coverage runs through boot and the first suite hooks, then pauses after
each top-level RSpec group until the next group begins. Each group takes one
snapshot. This keeps work between groups out of the map without collecting
and discarding another snapshot of the whole process.

QUnit records the same JavaScript per test file, through testem
(`frontend/discourse/patch-testem-test-impact.js`): the page waits at each
new top-level module while coverage of the one before is taken.

Theme QUnit (`bin/rake themes:qunit_all_official`) records the same way.
Themes are compiled by the server, so the recorder saves their source maps
(inline for a theme's tests) to `tmp/test_impact/js-maps/`, and the rake task
writes each theme's directory by id to `tmp/test_impact/themes.json`;
`resolve_js` then maps a theme's `theme-<id>/` sources to its files, in
`themes/<name>` or `tmp/themes/<name>`.

Settings and translations are loaded once at boot, so the lookups are what
tell specs apart. Recordings go to `tmp/test_impact/recording-*.jsonl.gz`.
Then merge them:

```sh
TEST_IMPACT_RECORD=1 bin/turbo_rspec spec/models spec/requests spec/system
TEST_IMPACT_RECORD=1 bin/qunit --standalone
script/test_impact/resolve_js           # bundle ranges -> source files
script/test_impact/build_map            # -> tmp/test_impact/map.json.gz
```

JavaScript coverage comes from Chrome's profiler, taken by
`script/test_impact/cdp_coverage` over a DevTools port of its own (each
browser gets one while recording): a page's coverage through the test's
Playwright client takes minutes. It is recorded as bundle line/column ranges;
`resolve_js` maps them to source files through the build's source maps, so it
must run where that build is. After that, a `.js`, `.gjs` or `.ts` file is in
the map like a Ruby file.

Recording costs about a third more time for backend specs and a quarter for
system specs. It can't run together with `COVERAGE=1`, since both use Ruby's
`Coverage`.

In CI, a pull request labeled `test-impact-record` records in the backend,
system and frontend jobs and uploads `test-impact-recordings-*`
artifacts. The label takes effect on the next push. `build_map` merges
recordings from several jobs when they are in one directory; the run's
`Test impact map` job does that and uploads the map as `test-impact-map`.

### Browser assets and plugin dependencies

Each job's `build_map` writes `recording-plugins.jsonl.gz` alongside the test
recordings. The combined map unions those records so dependencies from
separately checked out plugins survive the final build. The scan looks for
plugin paths, literal `requires_plugin` calls, Ruby namespace references and
reads of a plugin's enable setting. Backend changes follow the whole graph.
Each consumer contributes its backend and system specs and recorded system callers.
For plugin app and library Ruby changes and client locale changes, QUnit
follows the browser graph and recorded integration callers. Registration
and other configuration changes keep the broader consumer suites.
For other backend specs the map includes whole-file readers and callers
that executed a reference to the provider. Non-Ruby references use the
entire file because recorded line numbers may differ from the source.
Maps built with older plugin recordings keep all callers of each consumer.

In shadow mode only, the same app, library and client locale edits predict
system specs using direct consumer ownership, browser imports and references,
whole-file reads and recorded Ruby integration calls at any depth. If only
RSpec files reference a provider, those specs are included individually.
Loading an unrelated module from a consumer or a browser file that references an
indirect dependency no longer selects a system spec by itself. Shadow jobs
still run the full suite.

A direct consumer normally contributes all its system specs. In shadow
mode, if every integration file has recorded coverage and at least one
of the consumer's system specs ran or read an integration file, keep
those system specs instead. Calling any method in the file counts, even
if it is outside the reference's line range. Explicit spec references
and other selection paths still contribute independently.

For plugin backend predictions, shadow mode keeps every backend spec of a
direct consumer with a non-spec reference. For indirect consumers and
spec-only references, it keeps the referencing specs, recorded callers and
whole-file readers. A plugin can still be reached through another edge.
Missing reference locations keep the broader selection. This can miss
effects of registration or callbacks that the recording did not observe,
so regular selection still includes the consumer suites.

For transitive Ruby references, system recordings use the line counters
for the enclosing statement directly inside a method. A zero on the first
line and no hits in that statement let the shadow prediction omit that
reference only when all groups in the spec agree. Older maps, ambiguous
counters and direct edits keep method coverage.

The shadow prediction also checks whether a system spec ran Ruby code
in the plugin named by an indirect reference. For example, if C checks
a constant from B and B references A, an edit to A can reach C through
that check. If other system specs ran B but this one never did, omit
that route. Keep the previous prediction when B has no system coverage
or the map predates statement tracking. Direct references, explicit
spec dependencies and whole-file reads still select independently.
Boot-time effects and constants can matter without a recorded call,
so this remains an experiment against full runs.

Browser changes follow transitive plugin module imports and stylesheet
references. Each importing plugin contributes its own browser tests and
recorded callers of the importing files. A reference inside a test selects
that test. Settings and endpoint references select recorded callers of the
referencing file, falling back to its plugin's browser tests if the file has
no recorded ranges. Older maps retain the broader plugin graph until rebuilt.

Shared styles and application JavaScript without recorded ranges select
all recorded browser tests. For plugin assets the fallback includes the
owner's browser tests and tests observed executing that plugin. Whole-file
readers still run. Missing browser coverage for the owner and its callers
triggers full selection. New initializers, connectors and route maps still
trigger full selection. Recorded JavaScript keeps function-level selection
alongside the browser dependencies.

CI shares one Rails server, build and Ember Exam invocation across selected
plugins. Each plugin has its own test page and path filter. The budget applies
per page. When a plugin exceeds that budget, its test directory
replaces its file list. Other plugins keep their selected paths.

CSS selection uses plugin ownership. It does not measure selector usage. Global
selectors can affect unrelated plugins. Computed imports and integrations
through unnamed hooks can escape the scan, and a shared dependency cycle can
select many tests. Use `test-impact-full` for changes with those risks.

## Selecting specs

```sh
specs=$(script/test_impact/select --base origin/main)
bin/rspec $(grep '_spec\.rb$' <<< "$specs")
bin/qunit $(grep -v '_spec\.rb$' <<< "$specs")
```

`select` diffs the working tree against the merge base with `--base`:

- a changed spec or QUnit test file is selected;
- a changed method or function selects the specs that ran it (for nested
  JavaScript functions, the innermost one the change is in);
- a change outside any method selects the specs that ran that code, or, when
  nothing ran it (constants, associations, validations, which only run at
  load), every spec that ran the file;
- a rename selects every spec that ran the file, under either path; a
  JavaScript file deleted and added back as TypeScript (or the reverse) is a
  rename;
- a new file selects the specs that read files in its directory, and
  otherwise nothing: it runs through the changed code or new specs that load
  it, which select their own. Initializers, plugin outlet connectors and
  route maps, which run without being named, are outside the map;
- a change in `config/site_settings.yml` or a plugin's `settings.yml` selects
  the specs that read the setting it is in, and those that read the file;
- a change in a server locale file selects the specs that looked up its key,
  or a key above or below it; outside English, only those that used that
  locale, plus those that read the file;
- any other changed file selects the specs that read it, except QUnit tests,
  type tests, documentation and what the Tests workflow ignores or never runs
  (the migrations tooling, import and benchmark scripts, linter and editor
  configuration), which select nothing when no spec ran or read them;
- a migration selects the specs that queried a table it names, in its schema
  calls, its SQL, or as a model class (`Chat::Message` for `chat_messages`);
- `db/structure.sql` selects nothing: the test database is migrated, and CI
  checks the dump in a step of its own;
- deleting an unreferenced file outside the browser asset paths selects nothing;
- a `Gemfile.lock` change selects the specs that ran the gems whose entries
  it changes (a dependency line belongs to the gem above it), plus the specs
  that read the lockfile; a gem the suite never loaded selects nothing.

On stderr it lists changed methods no spec ran, and changed files the map
doesn't cover: new files that run by convention, JavaScript no spec loads,
client locales, migrations that name no table a spec queried, settings or
locale changes that name no setting or key, changes to methods that ran at
boot or in the suite hooks (which no spec is charged with), and dependency
changes: `Gemfile`, `package.json`, pnpm's lockfile and workspace, and
lockfile changes to a gem that ran at boot, has a native extension (whose C
code Coverage doesn't see), or that no spec ran, or to anything but gem
entries.
When the second list isn't empty, the selection is incomplete.

## Selecting in CI

Every push to main runs everything and records, and uploads the map. Pull
requests run a selection, unless labeled `test-impact-full` (or
`test-impact-record`); pushes to release branches run everything.
CI resolves the test image digest once and pins all matrix jobs to it. If
resolution fails, the jobs use the release tag, run in full and publish no map.
Only a map recorded on the PR's target branch in this repository can be used.
A missing or changed digest, missing branch metadata or unreachable recording
commit forces a full run. Older maps need to be rebuilt. To record a map for
a branch, dispatch Tests on that branch with `test_impact_record` enabled.
A labeled PR recording belongs to the PR's head branch.

Before starting matrix runners, CI checks core QUnit and the core, Chat and
bundled plugin system suites against the same map used by the matrix.
Only jobs with a complete local inventory and an explicit empty selection
are omitted. A failed check keeps all jobs. Shadow and recording runs keep
the full matrix. The two core system shards split the full inventory before
filtering so both runners agree on which files belong to each shard.
The combined plugin and theme frontend job also runs the asset processor tests.

After the official plugin and theme checkouts, each job adds test files that
exist in its checkout but are absent from the recording. An RSpec worker
records the content digest of each spec it loaded with no runnable examples.
Only matching files are omitted from this extra inventory. Direct changes
still select the spec. Unseen files and runnable files missing coverage stay
in the list. Rebuild the map if registration conditions such as optional
services change without a file or image change.

For core QUnit, the recorder associates each module with the file that
registered it, falling back to source maps when the loader is unknown.
The inventory follows the build's exclusion of top-level `tests/helpers/`.
Tests under `tests/integration/helpers/` still count. The usual path limits
apply to the combined list.

`script/test_impact/ci_select` reads `TEST_IMPACT_BRANCH` and
`TEST_IMPACT_IMAGE` (a `sha256:` digest) and returns one of three modes.

- `full`: the job's whole suite, when anything changed is outside the map or
  there's no map;
- `none`: no tests, when nothing selected belongs to the job;
- `list`: the selected spec or test files that belong to the job.

Theme tests, in `themes/` and the official themes cloned into `tmp/themes/`,
are selected like the rest; theme QUnit runs the selected tests' themes whole
(`TEST_IMPACT_THEMES`). The combined frontend job runs both suites in full
if either has no recorded files. Empty selections skip the corresponding
test commands.

The map has the line numbers of the commit it was recorded at, which
`build_map` notes. A pull request's base is usually a few commits past it, so
`select` and `ci_select` move each hunk into the map's line numbers through the
file's changes in between (fetching the map's commit in CI); a hunk on lines
that changed in between covers everything that replaced them.

## Shared browser and stylesheet setup

Changes to `spec/support/system/driver.rb` select all recorded system specs,
including plugin and theme specs. A worker can reuse browser options set by
an earlier example. The normal inventory checks still include new tests.

The Ruby recorder separates stylesheet reads made by
`Stylesheet::Manager.fs_assets_hash` from direct reads. Building the cache
manifest can read hundreds of files on behalf of the first spec on a worker.
Normal selection keeps both kinds of readers. Shadow predictions substitute
`spec/lib/stylesheet/manager_spec.rb` for cache-only readers when that spec
is recorded. Direct reads of the same stylesheet and ordinary browser
selection still apply. Older maps cannot distinguish these reads and keep
all readers. This check works independently of Chrome CSS tracking.

## Measuring CSS rule usage

Set `TEST_IMPACT_CSS=1` alongside `TEST_IMPACT_RECORD=1` to measure CSS usage.
Run `resolve_js` before removing the test server's `tmp/stylesheet-cache`.
The recorder tracks each QUnit module and each system example separately.
The map combines observations by test file. From the repository root, run the following Ruby code.

```ruby
require_relative "script/test_impact/map"
map = TestImpact::Map.load("tmp/test_impact/map.json.gz")
p map.css_callers("app/assets/stylesheets/common/base/_topic-list.scss", 42)
```

Only rules with mappings back to checked-out stylesheets contribute lines.
Missing maps, inline styles and unobserved states leave gaps. Changed selectors,
global styles and Sass variables can affect elements the previous rules never
matched. Selection remains conservative by default.

Set `TEST_IMPACT_CSS_SELECT=1` to try narrowing changes under
`app/assets/stylesheets/common/`. This requires an identical base and recorded
stylesheet, a mapped class selector and a mapping for every changed line.
Only simple literal value replacements in the initial declarations of a class
rule qualify. The selector keeps both sets of callers, whole-file readers and
browser tests without any CSS observations. Insertions, deletions, Sass
expressions and unverified edits retain broad selection. Use full runs for
changes that may affect unobserved states.

## Shadow runs

Add the `test-impact-shadow` label before triggering a pull request run. Each
job predicts its selection (including experimental CSS selection when the map
supports it), then runs the full suite. The prediction never sets
`TEST_IMPACT_MODE`. The job summary and `test-impact-shadow-*` artifacts record
the map run, prediction, failing files and any RSpec retries that cleared.
Combine with `test-impact-record` to collect CSS usage for a subsequent run.
The current prediction still uses the previous map.

For failing jobs, `caught` means every observed failing file was selected,
`partial` means some were selected and `missed` means none were selected.
Inspect misses for flakes and unrelated failures. Keep full-suite fallbacks,
passing jobs, missing reports and inconclusive results out of recall estimates.
A file match cannot establish that the failure reproduces in isolation.
Count independent changes, keeping deliberate regressions separate from
ordinary pull requests.

### Retaining coverage between full recordings

On a push or manual recording, the final map job looks for the previous
map on the same branch in this repository. Both maps must use the same
pinned test image. A missing, unreadable or incompatible baseline leaves
the fresh recording in place. Pull request recordings skip this step.

For plugin backend specs present in both recordings, the builder adds
previously observed ranges and whole-file reads of unchanged tracked files.
This covers lazy setup that different workers can charge to different specs.
Edited, renamed, deleted and external source files are excluded. The map
stores these additions separately. The next build reads only the previous
run's own observations, so an unobserved dependency expires after one run.
The retained data cannot replace a missing spec or disable a full fallback.

To try this locally, set `TEST_IMPACT_BRANCH` and `TEST_IMPACT_IMAGE` and
pass the previous map as the third argument to `script/test_impact/build_map`.

### Incremental plugin recording

With both labels, a successful plugin backend job also simulates an
incremental recording. Every such run rebuilds the authoritative map in
full. The candidate exists only in memory. The
`test-impact-incremental-backend-plugins` artifact contains the plan and
comparison, and is never an input to selection.

The plan considers all committed changes from the previous map through
HEAD, including changes already on the PR base. It refreshes selected and
unseen specs, plus every spec covering a changed file because edits can
shift ranges below a hunk. Deleted specs drop out of the inventory. A
missing baseline, incompatible branch or image, unavailable commit or
unmapped change requires a full recording.

For a local comparison, use a clean checkout with the same official plugins
and test environment. Set `TEST_IMPACT_BRANCH` and `TEST_IMPACT_IMAGE` as
for `ci_select`. Use the previous combined map and the full plugin backend
map built at HEAD with those same environment values.

```sh
ruby script/test_impact/incremental.rb previous.gz
ruby script/test_impact/incremental.rb previous.gz full.gz
ruby script/test_impact/incremental.rb previous.gz full.gz --rerun
```

The first command prints the plan. The second uses refreshed rows from
the full run, so it checks only the reuse decision. The third runs the
refresh list separately with `bin/rspec` in the configured test environment
and records to a temporary directory. It can expose dependencies that vary
with test order or lazy loading. Set `SPEC_OPTS` to repeat a particular seed.

Compare `missing` and `extra` spec paths and `drift` counts by dependency
kind. Missing dependencies were seen only in the full run. Stale dependencies
were seen only in the candidate. Treat any `unrecorded` files as gaps in
the full baseline. The comparison covers per-spec Ruby ranges and lookup
indexes. It does not validate global boot metadata, external plugin
revisions or browser coverage. `reused_seconds` sums recorded group times
across workers and cannot predict wall-clock savings.

### Cached plugin registries

A warm registry can return a cached result without running the integrations
that populated it. To record that dependency, put `# test-impact: registry lookup`
directly above the Ruby lookup method. The plugin scan records its path and
definition line. When a backend change reaches the plugin directly or through
the plugin dependency graph, shadow selection includes tests that called
the lookup, even across plugins.
This leaves application caches intact. Older maps need a new plugin scan to
pick up these markers.

The color scheme caches transformation variable names after the first
read. A recording tags callers of the lookup separately so shadow selection
can include them when the transformation stylesheet changes. Existing maps
need a fresh recording to capture warm lookups.

### Comparing replacement and conservative merging

The report keeps two comparisons against the same full recording. `drift`
uses only newly observed dependencies for each refreshed spec.
`merged_drift` also retains its previously observed Ruby ranges and file
reads when their paths are tracked at HEAD and unchanged since the previous
map. Both sides of a rename are excluded. Lookup names without source paths
come only from the refresh. A missing spec recording stays missing.

Compare missing and stale counts in both results. A merge can recover
coverage missed during isolated execution, but it can also preserve
dependencies the spec no longer has. A new spec has no history to restore.
Each shadow run starts from a full map so retained edges cannot accumulate
across runs.

### Building a shadow candidate across suites

`refresh.rb` plans a single update from a full baseline. Use a clean checkout
at the target commit, set `TEST_IMPACT_BRANCH` and `TEST_IMPACT_IMAGE`, and
pin external plugins and themes to the same revisions for both recordings.
Supply the complete current inventory of runnable test files, one repository
path per line, including external tests. An omitted path counts as deleted.

```sh
ruby script/test_impact/refresh.rb previous.gz inventory.txt > plan.json
jq -r '.refresh[]' plan.json > refresh.txt
```

If the mode is `full`, rebuild the baseline. Otherwise record the refresh
list with the usual suite runners and build a combined map at HEAD. The
planner operates on individual files. Runners may need to record more files
to accommodate filters, directory arguments or whole-suite fallbacks.

```sh
ruby script/test_impact/refresh.rb previous.gz inventory.txt fresh.gz candidate.gz
```

This recomputes the plan and writes a new file. It replaces refreshed rows,
remaps reused rows by test path, and rejects missing refresh recordings.
A full recording can stand in for `fresh.gz` to simulate the update. Only
the planned rows are taken from it. Global plugin and gem metadata comes
from the fresh map, so partial runs may lack information from other jobs.

For an unchanged system spec, the candidate retains prior JavaScript ranges
if the refresh missed an entire unchanged script still covered by another
test. A fresh observation of that script replaces the old ranges for the spec.
For an unchanged Ruby file still covered by other specs, the candidate keeps
previous callers that lost all coverage of that file during refresh. This
only applies when a hunk outside recorded methods requires the whole file.
A method edit still uses the fresh method coverage. Changed specs and changed
source files are excluded from both forms of retention.
Load with `retained: false` to measure the candidate without this layer.

Ordinary map loading rejects the candidate. Inspect it with
`TestImpact::Map.load(path, shadow: true)` and compare against a separate
full recording at HEAD before drawing conclusions about missed coverage.
The tool does not start jobs, chain candidates or publish a CI map.
