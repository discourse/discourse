import { tracked } from "@glimmer/tracking";
import { action as emberAction } from "@ember/object";
import { getOwner } from "@ember/owner";
import {
  click,
  fillIn,
  find,
  findAll,
  render,
  rerender,
  settled,
  triggerKeyEvent,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import loadAccessibleName from "discourse/lib/load-accessible-name";
import { resetTagSourceCache } from "discourse/lib/tag-source";
import DiscourseURL from "discourse/lib/url";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect, {
  DSelect as SelectDriver,
} from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { extendSelects } from "discourse/tests/helpers/ui-kit/select/select-extension-helpers";
import DSelectTagFilter, {
  ALL_TAGS_ID,
  NO_TAG_ID,
} from "discourse/ui-kit/select/recipes/tags/d-select-tag-filter";
import { selectOption } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

const ROWS = [
  { id: 1, name: "bug", text: "bug", count: 4 },
  { id: 2, name: "ui", text: "ui", count: 2 },
  { id: 3, name: "perf", text: "perf", count: 1 },
];

/** Stubs tag search, recording each request's query params. */
function stubSearch(rows = ROWS, extra = {}) {
  const requests = [];
  pretender.get("/tags/filter/search", (request) => {
    requests.push(request.queryParams);
    const q = request.queryParams.q ?? "";
    return response({
      results: rows.filter((row) => row.name.includes(q)),
      ...extra,
    });
  });
  return requests;
}

/** The option whose text includes `text`. */
function optionNamed(text) {
  return findAll("[role='option']").find((row) =>
    row.textContent.includes(text)
  );
}

const TOP_TAGS = [
  { id: 3, name: "zeta", slug: "zeta", count: 1 },
  { id: 1, name: "alpha", slug: "alpha", count: 5 },
];

module(
  "Integration | ui-kit | select | recipes | DSelectTagFilter",
  function (hooks) {
    setupRenderingTest(hooks);

    module("shortcuts and values", function (nestedHooks) {
      nestedHooks.beforeEach(function () {
        this.siteSettings.tagging_enabled = true;
        this.siteSettings.max_tags_per_topic = 5;
        this.siteSettings.max_tags_in_filter_list = 30;
        this.siteSettings.max_tag_search_results = 5;
        this.siteSettings.tags_sort_alphabetically = false;
        getOwner(this).lookup("service:site").set("top_tags", TOP_TAGS);
        this.routeToUrl = sinon.stub(DiscourseURL, "routeToUrl");
        this.routeTo = sinon.stub(DiscourseURL, "routeTo");
      });

      test("suppressFooter: a single filter with every tag listed has no footer", async function (assert) {
        await render(<template><DSelectTagFilter /></template>);
        await click(".d-select__trigger");

        assert.dom(optionNamed("zeta")).exists("the panel is open");
        assert
          .dom(".d-select__footer")
          .doesNotExist("no empty footer region below the list");
      });

      test("the option block receives each row's resolved option", async function (assert) {
        await render(
          <template>
            <DSelectTagFilter>
              <:option as |option|>
                <span class="custom-row {{if option.label 'has-option'}}">
                  {{~option.record.name~}}
                </span>
              </:option>
            </DSelectTagFilter>
          </template>
        );
        await click(".d-select__trigger");

        assert.dom(".custom-row").exists("the item block draws the rows");
        assert
          .dom(".custom-row:not(.has-option)")
          .doesNotExist("every row reaches it as its resolved option");
      });

      test("a single filter lists its first top tags and says to keep typing for more", async function (assert) {
        this.siteSettings.max_tags_in_filter_list = 1;
        await render(<template><DSelectTagFilter /></template>);
        await click(".d-select__trigger");

        const tagRows = TOP_TAGS.filter((tag) => optionNamed(tag.name));
        assert.strictEqual(tagRows.length, 1, "the cap holds the list");
        assert
          .dom(".d-select__narrow")
          .hasText(i18n("tagging.filter_to_narrow_tags"));
        assert
          .dom(".d-select__footer")
          .doesNotExist("the hint is the engine's, not a footer");
      });

      test("suppressFooter: a single filter keeps its caller's footer", async function (assert) {
        await render(
          <template>
            <DSelectTagFilter>
              <:footer>
                <span class="custom-footer">Footer</span>
              </:footer>
            </DSelectTagFilter>
          </template>
        );
        await click(".d-select__trigger");

        assert.dom(".d-select__footer .custom-footer").exists();
      });

      test("searchIcon: a single filter shows the search icon in its panel", async function (assert) {
        await render(<template><DSelectTagFilter /></template>);
        await click(".d-select__trigger");

        assert.dom(".d-select__panel .d-icon-magnifying-glass").exists();
      });

      test("@showCounts shows each tag's topic count, which is hidden by default", async function (assert) {
        stubSearch();
        this.site.set("top_tags", TOP_TAGS);
        const showCounts = tracked(false);
        await render(
          <template>
            <DSelectTagFilter @showCounts={{showCounts.value}} />
          </template>
        );
        await click(".d-select__trigger");
        assert
          .dom(".discourse-tag-count", optionNamed("alpha"))
          .doesNotExist("a top tag shows no count");
        await fillIn(".d-select__panel input", "bug");
        assert
          .dom(".discourse-tag-count", optionNamed("bug"))
          .doesNotExist("a search result shows no count");

        showCounts.value = true;
        await settled();
        assert.dom(".discourse-tag-count", optionNamed("bug")).hasText("x4");
        await fillIn(".d-select__panel input", "");
        assert.dom(".discourse-tag-count", optionNamed("alpha")).hasText("x5");
      });

      test("a search shows the skeleton on its first keystroke, not the top tags", async function (assert) {
        stubSearch();
        this.site.set("top_tags", TOP_TAGS);
        await render(<template><DSelectTagFilter /></template>);
        await click(".d-select__trigger");
        assert.true(Boolean(optionNamed("alpha")), "the top tags are listed");

        const input = find(".d-select__panel input");
        input.value = "u";
        input.dispatchEvent(new Event("input", { bubbles: true }));
        await rerender();
        assert.dom("[role='option']").doesNotExist("no top tag stays listed");
        assert.dom(".d-select__skeleton").exists();

        await settled();
        assert.deepEqual(
          findAll("[role='option']").map((row) => row.textContent.trim()),
          ["bug", "ui"]
        );
      });

      test("tag drop parity: a long tag keeps its count on its line", async function (assert) {
        getOwner(this)
          .lookup("service:site")
          .set("top_tags", [
            {
              id: 9,
              name: "differential-equations-and-more-analysis",
              slug: "differential-equations-and-more-analysis",
              count: 5,
            },
          ]);
        await render(
          <template><DSelectTagFilter @showCounts={{true}} /></template>
        );
        await click(".d-select__trigger");

        const row = optionNamed("differential-equations");
        const tag = row.querySelector(".discourse-tag").getBoundingClientRect();
        const count = row.querySelector(".discourse-tag-count");
        assert.dom(count).hasText("x5", "the count reads as one word");
        const box = count.getBoundingClientRect();
        assert.true(
          Math.abs(box.top + box.height / 2 - (tag.top + tag.height / 2)) <
            tag.height / 2,
          "the count sits on the tag's line"
        );
        assert.true(
          box.right <= row.getBoundingClientRect().right,
          "the count stays inside the row"
        );
      });

      test("tag drop parity: a held tag or untagged filter colors the trigger", async function (assert) {
        const tag = { id: 1, name: "alpha", slug: "alpha" };
        await render(
          <template>
            <div class="list-controls">
              <span
                class="probe"
                style="color: var(--d-nav-border-color--active)"
              >
                probe
              </span>
              <div class="all"><DSelectTagFilter /></div>
              <div class="tagged"><DSelectTagFilter @value={{tag}} /></div>
              <div class="untagged"><DSelectTagFilter
                  @value={{NO_TAG_ID}}
                /></div>
            </div>
          </template>
        );

        const active = getComputedStyle(find(".probe")).color;
        const style = (selector) => getComputedStyle(find(selector));
        assert.strictEqual(style(".tagged .d-select").color, active);
        assert.strictEqual(style(".tagged .d-select").borderTopColor, active);
        assert.strictEqual(style(".untagged .d-select").color, active);
        assert.notStrictEqual(
          style(".all .d-select").borderTopColor,
          active,
          "all tags is not a filter"
        );
      });

      test("tag drop parity: the topic-list trigger rules, hover included, reach the trigger", async function (assert) {
        await render(
          <template>
            <div class="uc-modernize-foundation-theme">
              <div class="list-controls"><DSelectTagFilter /></div>
            </div>
          </template>
        );

        const selectors = [];
        const collect = (rules) => {
          for (const rule of rules) {
            if (rule.cssRules) {
              collect(rule.cssRules);
            }
            if (rule.selectorText?.includes("d-select-tag-filter")) {
              selectors.push(...rule.selectorText.split(","));
            }
          }
        };
        for (const sheet of document.styleSheets) {
          try {
            collect(sheet.cssRules);
          } catch {
            // Cross-origin sheets cannot be read.
          }
        }
        const trigger = find(".d-select-tag-filter");
        const matching = (hover) =>
          selectors.filter(
            (selector) =>
              selector.includes(".list-controls") &&
              selector.includes(":hover") === hover &&
              trigger.matches(selector.replace(":hover", "").trim())
          );

        assert.true(
          matching(false).length > 0,
          "the base trigger rule applies"
        );
        assert.true(matching(true).length > 0, "the hover rule applies");
      });

      test("tag drop parity: the empty trigger draws its text and caret like the legacy header", async function (assert) {
        await render(
          <template>
            <div class="list-controls">
              <span class="high" style="color: var(--primary-high)">high</span>
              <DSelectTagFilter />
            </div>
            <div class="uc-modernize-foundation-theme">
              <div class="list-controls">
                <span class="plain" style="color: var(--primary)">plain</span>
                <DSelectTagFilter />
              </div>
            </div>
          </template>
        );

        const color = (selector) => getComputedStyle(find(selector)).color;
        for (const part of [".d-select__placeholder", ".d-select__caret"]) {
          assert.strictEqual(
            color(`.list-controls > .d-select ${part}`),
            color(".high"),
            part
          );
          assert.strictEqual(
            color(`.uc-modernize-foundation-theme .d-select ${part}`),
            color(".plain"),
            `${part}, modernized`
          );
        }
      });

      test("tag drop parity: the open trigger shows the focus ring, and the modernized one fills instead", async function (assert) {
        const probeColor = (selector) => getComputedStyle(find(selector)).color;
        const variants = [
          {
            name: "classic",
            host: <template>
              <div class="list-controls">
                <span class="probe" style="color: var(--d-input-focused-color)">
                  probe
                </span>
                <DSelectTagFilter />
              </div>
            </template>,
            expected: () => ({
              outlineStyle: "solid",
              outlineColor: probeColor(".probe"),
              borderTopColor: probeColor(".probe"),
            }),
          },
          {
            name: "modernized",
            host: <template>
              <div class="uc-modernize-foundation-theme">
                <div class="list-controls">
                  <span class="fill" style="color: var(--primary-100)">
                    fill
                  </span>
                  <span class="edge" style="color: var(--primary-300)">
                    edge
                  </span>
                  <DSelectTagFilter />
                </div>
              </div>
            </template>,
            expected: () => ({
              backgroundColor: probeColor(".fill"),
              borderTopColor: probeColor(".edge"),
              outlineStyle: "none",
            }),
          },
        ];

        for (const { name, host, expected } of variants) {
          await render(host);
          await click(".d-select__trigger");

          const trigger = getComputedStyle(find(".d-select-tag-filter"));
          for (const [property, value] of Object.entries(expected())) {
            assert.strictEqual(
              trigger[property],
              value,
              `${name}: ${property}`
            );
          }
        }
      });

      test("exports the shortcut values", function (assert) {
        assert.strictEqual(ALL_TAGS_ID, "all-tags");
        assert.strictEqual(NO_TAG_ID, "no-tags");
      });

      test("shortcuts first, then top tags; picks emit rows and never navigate", async function (assert) {
        const onChange = sinon.spy();
        const tag = { id: 1, name: "alpha", slug: "alpha" };

        await render(
          <template>
            <DSelectTagFilter @onChange={{onChange}} @value={{tag}} />
          </template>
        );
        await click(".d-select__trigger");

        const names = findAll("[role='option']").map((row) =>
          row.textContent.trim()
        );
        assert.true(names[0].includes(i18n("tagging.selector_remove_filter")));
        assert.true(names[1].includes(i18n("tagging.selector_no_tags")));
        assert.true(names[2].includes("zeta"));

        await click(optionNamed("zeta"));
        assert.deepEqual(
          onChange.lastCall.args[0],
          { id: 3, name: "zeta", slug: "zeta", count: 1 },
          "the full row"
        );
        assert.false(this.routeToUrl.called, "no navigation");
        assert.false(this.routeTo.called, "no navigation");
      });

      test("the shortcuts emit their ids", async function (assert) {
        const onChange = sinon.spy();
        const tag = { id: 1, name: "alpha", slug: "alpha" };

        await render(
          <template>
            <DSelectTagFilter @onChange={{onChange}} @value={{tag}} />
          </template>
        );
        await click(".d-select__trigger");
        await click(optionNamed(i18n("tagging.selector_remove_filter")));
        assert.strictEqual(onChange.lastCall.args[0], ALL_TAGS_ID);

        await click(".d-select__trigger");
        await click(optionNamed(i18n("tagging.selector_no_tags")));
        assert.strictEqual(onChange.lastCall.args[0], NO_TAG_ID);
      });

      test("a tag model value keeps its name on the trigger", async function (assert) {
        const tag = getOwner(this)
          .lookup("service:store")
          .createRecord("tag", { id: 1, name: "alpha", slug: "alpha" });

        await render(<template><DSelectTagFilter @value={{tag}} /></template>);

        assert
          .dom(".d-select")
          .hasAttribute("data-name", "alpha", "the model's name is read");
      });

      test("a tag named none reads as untagged", async function (assert) {
        const untagged = { name: "none" };

        await render(
          <template><DSelectTagFilter @value={{untagged}} /></template>
        );

        assert
          .dom(".d-select")
          .hasAttribute("data-name", i18n("tagging.selector_no_tags"));
      });

      test("@options filters a local list", async function (assert) {
        const requests = stubSearch();
        const items = [
          { id: 7, name: "local-one" },
          { id: 8, name: "local-two" },
        ];

        await render(
          <template><DSelectTagFilter @options={{items}} /></template>
        );
        await click(".d-select__trigger");

        assert.notStrictEqual(optionNamed("local-one"), undefined);
        assert.strictEqual(requests.length, 0, "no search request");
      });
    });

    module("texts", function (nestedHooks) {
      nestedHooks.beforeEach(function () {
        resetTagSourceCache();
        this.siteSettings.tagging_enabled = true;
        this.siteSettings.max_tags_per_topic = 5;
        this.siteSettings.max_tags_in_filter_list = 30;
        this.siteSettings.max_tag_search_results = 5;
        this.site.set("top_tags", TOP_TAGS);
      });

      test("@texts names the filter and sets its empty text", async function (assert) {
        stubSearch();

        await render(
          <template>
            <DSelectTagFilter
              @texts={{hash ariaLabel="Narrow topics" placeholder="any tag"}}
            />
          </template>
        );

        assert.dom(".d-select").hasAria("label", "Narrow topics");
        assert.dom(".d-select__placeholder").hasText("any tag");
      });

      test("an extension renames the shortcuts, held or listed", async function (assert) {
        extendSelects((value) =>
          value.forKind("select-tag-filter", (spec) =>
            spec.config(() => ({
              texts: { removeFilter: "Show everything", noTags: "Untagged" },
            }))
          )
        );
        const tag = { id: 1, name: "alpha", slug: "alpha" };

        await render(
          <template>
            <div class="untagged"><DSelectTagFilter
                @value={{NO_TAG_ID}}
              /></div>
            <div class="tagged"><DSelectTagFilter @value={{tag}} /></div>
          </template>
        );

        assert
          .dom(".untagged .d-select")
          .hasAttribute("data-name", "Untagged", "the held shortcut");
        await click(".tagged .d-select__trigger");
        assert.dom(optionNamed("Show everything")).exists();
        assert.dom(optionNamed("Untagged")).exists();
      });

      test("an extension rewords the hint for more tags", async function (assert) {
        this.siteSettings.max_tags_in_filter_list = 1;
        extendSelects((value) =>
          value.forKind("select-tag-filter", (spec) =>
            spec.config(() => ({
              texts: { maxLoaded: "Type to find more" },
            }))
          )
        );

        await render(<template><DSelectTagFilter /></template>);
        await click(".d-select__trigger");

        assert.dom(".d-select__narrow").hasText("Type to find more");
      });

      test("a kind extension reaches the tag counts", async function (assert) {
        stubSearch();
        extendSelects((value) =>
          value.forKind("select-tag-filter", (spec) =>
            spec.config(() => ({
              texts: { tagCount: ({ count }) => `${count} uses` },
            }))
          )
        );
        await render(
          <template><DSelectTagFilter @showCounts={{true}} /></template>
        );
        await click(".d-select__trigger");
        assert.dom(".sr-only", optionNamed("alpha")).hasText("5 uses");
      });
    });

    module("name, empty level and caret", function (nestedHooks) {
      nestedHooks.beforeEach(function () {
        this.siteSettings.tagging_enabled = true;
        this.siteSettings.max_tags_in_filter_list = 30;
        this.siteSettings.max_tag_search_results = 5;
        this.site.set("top_tags", TOP_TAGS);
      });

      test("@ariaLabelledBy names it after a visible caption", async function (assert) {
        const accessibleName = await loadAccessibleName();

        await render(
          <template>
            <span id="filter-caption">Narrow by tag</span>
            <DSelectTagFilter @ariaLabelledBy="filter-caption" />
          </template>
        );

        assert.strictEqual(accessibleName(find(".d-select")), "Narrow by tag");
      });

      test("an empty filter is named for what it filters and shows tags as its placeholder", async function (assert) {
        await render(
          <template>
            <div class="none"><DSelectTagFilter /></div>
            <div class="all"><DSelectTagFilter @value={{ALL_TAGS_ID}} /></div>
          </template>
        );

        for (const scope of [".none", ".all"]) {
          const root = find(`${scope} .d-select`);
          assert.strictEqual(
            root.getAttribute("aria-label"),
            i18n("tagging.filter_by_tags_label"),
            scope
          );
          assert.strictEqual(root.dataset.value, "", `${scope} holds nothing`);
          assert
            .dom(".d-select__placeholder", root)
            .hasText(i18n("tagging.selector_tags"), `${scope} shows tags`);
        }
      });

      test("a held filter follows the name", async function (assert) {
        const tag = { id: 1, name: "alpha", slug: "alpha" };

        await render(
          <template>
            <div class="tagged"><DSelectTagFilter @value={{tag}} /></div>
            <div class="untagged"><DSelectTagFilter
                @value={{NO_TAG_ID}}
              /></div>
          </template>
        );

        assert
          .dom(".tagged .d-select")
          .hasAria("label", `${i18n("tagging.filter_by_tags_label")}, alpha`);
        assert
          .dom(".untagged .d-select")
          .hasAria(
            "label",
            `${i18n("tagging.filter_by_tags_label")}, ${i18n(
              "tagging.selector_no_tags"
            )}`
          );
        assert.strictEqual(
          find(".untagged .d-select").dataset.value,
          NO_TAG_ID,
          "no tags is a held filter"
        );
      });

      test("a call site or an extension can replace the empty text", async function (assert) {
        extendSelects((value) => {
          value.forIdentifier("custom-tags", (spec) =>
            spec.config(() => ({ texts: { placeholder: "any label" } }))
          );
        });

        await render(
          <template>
            <div class="own"><DSelectTagFilter
                @texts={{hash placeholder="any tag"}}
              /></div>
            <div class="custom"><DSelectTagFilter
                @identifier="custom-tags"
              /></div>
          </template>
        );

        assert.dom(".own .d-select__placeholder").hasText("any tag");
        assert.dom(".custom .d-select__placeholder").hasText("any label");
      });

      test("the caret points right while closed and down while open, unless an extension replaces it", async function (assert) {
        const variants = [
          { name: "default", closed: "angle-right", turn: "90deg" },
          {
            name: "customized",
            customize: () =>
              extendSelects((value) => {
                value.forKind("select-tag-filter", (spec) =>
                  spec.config(() => ({
                    caretIcon: {
                      open: "chevron-up",
                      closed: "chevron-right",
                    },
                  }))
                );
              }),
            closed: "chevron-right",
            turn: "-90deg",
          },
        ];

        // The extension stays registered, so the default runs first.
        for (const { name, customize, closed, turn } of variants) {
          customize?.();
          await render(<template><DSelectTagFilter /></template>);

          assert
            .dom(".d-select__caret")
            .hasClass(`d-icon-${closed}`, `${name}: closed`);
          await click(".d-select__trigger");
          assert
            .dom(".d-select__caret")
            .hasClass(`d-icon-${closed}`, `${name}: open keeps the glyph`);
          assert.strictEqual(
            getComputedStyle(find(".d-select__caret")).rotate,
            turn,
            `${name}: open turns it`
          );
        }
      });

      test("the shortcuts lead browsing, leave a search and come back with the top tags", async function (assert) {
        // One id is one tag, so the search rows must not reuse the held tag's id.
        stubSearch(ROWS.map((row) => ({ ...row, id: row.id + 10 })));
        const tag = { id: 1, name: "alpha", slug: "alpha" };

        await render(<template><DSelectTagFilter @value={{tag}} /></template>);
        await click(".d-select__trigger");

        const names = findAll("[role='option']").map((row) =>
          row.textContent.trim()
        );
        assert.deepEqual(names.slice(0, 2), [
          i18n("tagging.selector_remove_filter"),
          i18n("tagging.selector_no_tags"),
        ]);

        await fillIn(".d-select__panel input", "bu");
        assert.notStrictEqual(optionNamed("bug"), undefined, "the match");
        assert.strictEqual(
          optionNamed(i18n("tagging.selector_remove_filter")),
          undefined,
          "no shortcut in a search"
        );
        assert.strictEqual(
          optionNamed(i18n("tagging.selector_no_tags")),
          undefined,
          "no shortcut in a search"
        );

        // Dispatched raw: `fillIn` awaits `settled()`, which would hide a frame of old rows.
        const input = find(".d-select__panel input");
        input.value = "";
        input.dispatchEvent(new Event("input", { bubbles: true }));
        await rerender();
        assert.deepEqual(
          findAll("[role='option']")
            .map((row) => row.textContent.trim())
            .slice(0, 3),
          [
            i18n("tagging.selector_remove_filter"),
            i18n("tagging.selector_no_tags"),
            "zeta",
          ],
          "the first render after clearing shows the shortcuts above the top tags"
        );
        assert.strictEqual(
          optionNamed("bug"),
          undefined,
          "no row from the search stays"
        );
      });
    });

    module("shortcut changes and search", function (nestedHooks) {
      nestedHooks.beforeEach(function () {
        this.siteSettings.tagging_enabled = true;
        this.siteSettings.max_tags_in_filter_list = 30;
        this.siteSettings.max_tag_search_results = 5;
        this.site.set("top_tags", TOP_TAGS);
      });

      test("the shortcuts follow a changed tag", async function (assert) {
        const currentTag = tracked(null);
        await render(
          <template><DSelectTagFilter @value={{currentTag.value}} /></template>
        );
        const select = new SelectDriver();
        await select.open();
        assert.strictEqual(
          optionNamed(i18n("tagging.selector_remove_filter")),
          undefined,
          "no tag means no filter to remove"
        );
        await select.close();
        currentTag.value = { id: 1, name: "alpha", slug: "alpha" };
        await settled();
        await select.open();
        assert.notStrictEqual(
          optionNamed(i18n("tagging.selector_remove_filter")),
          undefined,
          "the changed tag adds the remove shortcut"
        );
      });

      test("typing searches all tags", async function (assert) {
        const requests = stubSearch();
        await render(<template><DSelectTagFilter /></template>);
        await new SelectDriver().search("bu");
        assert.strictEqual(
          requests.at(-1).q,
          "bu",
          "the query reaches tag search"
        );
        assert.strictEqual(
          requests.at(-1).filterForInput,
          undefined,
          "search bypasses input restrictions"
        );
        assert.notStrictEqual(
          optionNamed("bug"),
          undefined,
          "the result renders"
        );
      });
    });

    module("local items, caps and clearing", function (nestedHooks) {
      nestedHooks.beforeEach(function () {
        resetTagSourceCache();
        this.site.set("can_create_tag", true);
        this.siteSettings.max_tags_per_topic = 5;
        this.siteSettings.max_tag_search_results = 5;
        this.siteSettings.max_tag_length = 30;
        this.siteSettings.force_lowercase_tags = true;
        pretender.get("/tags/filter/search", () =>
          response({
            results: [
              {
                id: 1,
                name: "戦略",
                original_name: "strategy",
                text: "戦略",
                count: 9,
              },
              { id: 2, name: "other", text: "other" },
              { id: 3, name: "除外", original_name: "excluded", text: "除外" },
            ],
          })
        );
      });

      test("local filter searches the whole list beyond the top-tag cap", async function (assert) {
        this.siteSettings.max_tags_in_filter_list = 1;
        const items = [
          { id: 1, name: "first" },
          { id: 2, name: "second" },
        ];
        await render(
          <template><DSelectTagFilter @options={{items}} /></template>
        );
        await click(".d-select__trigger");
        await fillIn(".d-select__panel input", "second");
        assert
          .dom("[role='option']")
          .hasText(
            "second",
            "matching local rows are found even beyond the initial cap"
          );
      });

      test("Backspace never clears a single filter", async function (assert) {
        const value = { id: 2, name: "other", slug: "other" };
        const onChange = sinon.spy();
        await render(
          <template>
            <DSelectTagFilter @onChange={{onChange}} @value={{value}} />
          </template>
        );
        await triggerKeyEvent(".d-select__trigger", "keydown", "Backspace");
        assert.false(onChange.called, "not from the closed trigger");

        await click(".d-select__trigger");
        await triggerKeyEvent(".d-select__panel input", "keydown", "Backspace");
        assert.false(onChange.called, "not from the empty search field");
        assert
          .dom(".d-select__trigger")
          .includesText("other", "the filter keeps its tag");
      });

      test("the all-tags shortcut is how a single filter clears", async function (assert) {
        const value = { id: 2, name: "other", slug: "other" };
        const onChange = sinon.spy();
        await render(
          <template>
            <DSelectTagFilter @onChange={{onChange}} @value={{value}} />
          </template>
        );
        await click(".d-select__trigger");
        await click(optionNamed(i18n("tagging.selector_remove_filter")));
        assert.strictEqual(onChange.lastCall?.args[0], ALL_TAGS_ID);
      });
    });

    module("multiple", function (nestedHooks) {
      nestedHooks.beforeEach(function () {
        resetTagSourceCache();
        this.siteSettings.tagging_enabled = true;
        this.siteSettings.max_tags_per_topic = 5;
        this.siteSettings.max_tags_in_filter_list = 30;
        this.siteSettings.max_tag_search_results = 5;
        this.siteSettings.tags_sort_alphabetically = false;
        this.site.set("top_tags", TOP_TAGS);
        this.routeTo = sinon.stub(DiscourseURL, "routeTo");
      });

      test("holds tags in order, by identity", async function (assert) {
        stubSearch();
        const onChange = sinon.spy();
        const main = { id: 3, name: "zeta", slug: "zeta" };
        const held = [main];

        await render(
          <template>
            <DSelectTagFilter
              @multiple={{true}}
              @onChange={{onChange}}
              @value={{held}}
            />
          </template>
        );

        await click(".d-select__trigger");
        assert.strictEqual(
          optionNamed(i18n("tagging.selector_no_tags")),
          undefined,
          "no shortcuts"
        );
        await click(optionNamed("alpha"));

        const emitted = onChange.lastCall.args[0];
        assert.strictEqual(emitted[0], main, "the held tag keeps its identity");
        assert.strictEqual(emitted[1].name, "alpha");
        assert.false(this.routeTo.called, "no navigation");
      });

      test("@maxVisibleChips shows that many chips and counts the rest", async function (assert) {
        const held = [{ name: "alpha" }, { name: "bug" }, { name: "zeta" }];

        await render(
          <template>
            <DSelectTagFilter
              @maxVisibleChips={{1}}
              @multiple={{true}}
              @value={{held}}
            />
          </template>
        );

        assert.dom(".d-select__trigger .d-select__chip").exists({ count: 1 });
        assert.dom(".d-select__chips-more").hasText("+2");
      });

      test("browses the top tags and searches every tag, as the single filter does", async function (assert) {
        const requests = stubSearch();
        const held = [];

        await render(
          <template>
            <DSelectTagFilter @multiple={{true}} @value={{held}} />
          </template>
        );
        await click(".d-select__trigger");

        assert.notStrictEqual(optionNamed("alpha"), undefined, "a top tag");
        assert.strictEqual(requests.length, 0, "browsing sends no search");

        await fillIn("[role='combobox']", "bu");
        assert.notStrictEqual(optionNamed("bug"), undefined, "the match");
        assert.strictEqual(requests.at(-1).q, "bu");
        assert.strictEqual(
          requests.at(-1).filterForInput,
          undefined,
          "search bypasses input restrictions"
        );
      });

      test("a held name is its listed tag, marked selected and never repeated", async function (assert) {
        stubSearch();
        const onChange = sinon.spy();
        const tag = getOwner(this)
          .lookup("service:store")
          .createRecord("tag", { id: 3, name: "zeta", slug: "zeta" });
        const held = [tag, { name: "alpha" }];

        await render(
          <template>
            <DSelectTagFilter
              @multiple={{true}}
              @onChange={{onChange}}
              @value={{held}}
            />
          </template>
        );

        assert
          .dom(".d-select__chip[data-name='zeta']")
          .exists("a tag model's name is read");
        assert.dom(".d-select__chip[data-name='alpha']").exists();

        await click(".d-select__trigger");
        assert
          .dom(optionNamed("alpha"))
          .hasAttribute("aria-selected", "true", "the held name's row");
        assert.dom(optionNamed("zeta")).hasAttribute("aria-selected", "true");

        await fillIn("[role='combobox']", "bu");
        await click(optionNamed("bug"));
        assert.deepEqual(
          onChange.lastCall.args[0].map((row) => row.name),
          ["zeta", "alpha", "bug"],
          "each tag once, in order"
        );
      });

      test("never looks held names up", async function (assert) {
        const requests = stubSearch();
        const held = [
          { id: 1, name: "alpha", slug: "alpha" },
          { name: "rock" },
        ];

        await render(
          <template>
            <DSelectTagFilter @multiple={{true}} @value={{held}} />
          </template>
        );
        await click(".d-select__trigger");
        await fillIn("[role='combobox']", "bu");

        assert.deepEqual(
          requests.filter((params) => params["names[]"] ?? params.names),
          [],
          "no lookup, signed in"
        );
        assert.dom(".d-select__chip[data-name='rock']").exists();
      });

      test("local items, no tag cap, and no creation", async function (assert) {
        this.siteSettings.max_tags_per_topic = 1;
        this.site.set("can_create_tag", true);
        const requests = stubSearch();
        const items = [
          { id: 1, name: "first" },
          { id: 2, name: "second" },
        ];
        const held = [items[0]];

        await render(
          <template>
            <DSelectTagFilter
              @multiple={{true}}
              @options={{items}}
              @value={{held}}
            />
          </template>
        );
        await click(".d-select__trigger");

        assert
          .dom(optionNamed("second"))
          .doesNotHaveAttribute(
            "aria-disabled",
            "the topic tag limit is not a filter's"
          );
        await fillIn("[role='combobox']", "unknown");
        assert
          .dom("[role='option'].--create")
          .doesNotExist("a filter never creates");
        assert.strictEqual(requests.length, 0, "local items never search");
      });

      test("suppressFooter: no footer region without a caller footer", async function (assert) {
        const held = [];
        await render(
          <template>
            <DSelectTagFilter @multiple={{true}} @value={{held}} />
          </template>
        );
        await click(".d-select__trigger");

        assert.dom(".d-select__trigger").hasClass("--multiple");
        assert.dom(optionNamed("alpha")).exists("the panel is open");
        assert.dom(".d-select__footer").doesNotExist();
      });

      test("it is named for what it filters, with tags, then more tags, as its empty text", async function (assert) {
        const empty = [];
        const held = [{ id: 1, name: "alpha", slug: "alpha" }];

        await render(
          <template>
            <div class="empty"><DSelectTagFilter
                @multiple={{true}}
                @value={{empty}}
              /></div>
            <div class="held"><DSelectTagFilter
                @multiple={{true}}
                @value={{held}}
              /></div>
          </template>
        );

        assert
          .dom(".empty [role='combobox']")
          .hasAria("label", i18n("tagging.filter_by_tags_label"))
          .hasAttribute("placeholder", i18n("tagging.selector_tags"));
        assert
          .dom(".held [role='combobox']")
          .hasAttribute("placeholder", i18n("tagging.add_more_tags"));
      });

      test("an unmet required group never reaches its empty text", async function (assert) {
        stubSearch(ROWS, {
          required_tag_group: {
            name: "Platform",
            min_count: 2,
            remaining_count: 2,
          },
        });
        const empty = [];

        await render(
          <template>
            <DSelectTagFilter
              @categoryId={{7}}
              @multiple={{true}}
              @value={{empty}}
            />
          </template>
        );
        await new SelectDriver(".d-select").search("bu");

        assert
          .dom("[role='combobox']")
          .hasAttribute("placeholder", i18n("tagging.selector_tags"));
      });

      test("@ariaLabelledBy and @texts name it", async function (assert) {
        const accessibleName = await loadAccessibleName();
        const held = [];

        await render(
          <template>
            <span id="intersection-caption">Narrow by tags</span>
            <div class="captioned"><DSelectTagFilter
                @ariaLabelledBy="intersection-caption"
                @multiple={{true}}
                @value={{held}}
              /></div>
            <div class="texts"><DSelectTagFilter
                @multiple={{true}}
                @texts={{hash ariaLabel="Narrow topics" placeholder="any tag"}}
                @value={{held}}
              /></div>
          </template>
        );

        assert.strictEqual(
          accessibleName(find(".captioned [role='combobox']")),
          "Narrow by tags"
        );
        assert
          .dom(".texts [role='combobox']")
          .hasAria("label", "Narrow topics")
          .hasAttribute("placeholder", "any tag");
      });

      test("a kind extension reaches it as it reaches the single filter", async function (assert) {
        extendSelects((value) =>
          value.forKind("select-tag-filter", (spec) =>
            spec.config(() => ({
              texts: {
                placeholder: "more tags",
                tagCount: ({ count }) => `${count} uses`,
              },
            }))
          )
        );
        const held = [];

        await render(
          <template>
            <DSelectTagFilter
              @multiple={{true}}
              @showCounts={{true}}
              @value={{held}}
            />
          </template>
        );
        assert
          .dom("[role='combobox']")
          .hasAttribute("placeholder", "more tags", "the field's empty text");
        await click(".d-select__trigger");

        assert.dom(".sr-only", optionNamed("alpha")).hasText("5 uses");
      });
    });

    test("tag filter reloads when an option's label or icon setting changes", async function (assert) {
      this.siteSettings.tagging_enabled = true;
      this.siteSettings.max_tags_in_filter_list = 30;
      this.siteSettings.max_tags_per_topic = 5;

      for (const setting of ["label", "icon"]) {
        const bug = { id: 1, name: "bug" };
        const options = tracked([selectOption(bug, { [setting]: "first" })]);
        const loads = [];
        const onChange = () => {};

        class CountingTagFilter extends DSelectTagFilter {
          @emberAction
          load(filter) {
            loads.push(filter);
            return super.load(filter);
          }
        }

        await render(
          <template>
            <CountingTagFilter
              @multiple={{true}}
              @onChange={{onChange}}
              @options={{options.value}}
            />
          </template>
        );
        await dSelect().open();
        const opened = loads.length;

        options.value = [selectOption(bug, { [setting]: "first" })];
        await settled();
        assert.strictEqual(
          loads.length,
          opened,
          `${setting}: an identical rebuild keeps the list`
        );

        options.value = [selectOption(bug, { [setting]: "second" })];
        await settled();
        assert.true(
          loads.length > opened,
          `${setting}: a changed ${setting} setting reloads the list`
        );
      }
    });

    test("tag filter refreshes changed settings without reloading identical options", async function (assert) {
      const bug = { id: 1, name: "bug" };
      const ui = { id: 2, name: "ui" };
      const records = [bug, ui];
      const rebuild = (disabled) =>
        records.map((record) =>
          selectOption(record, { disabled: record === bug && disabled })
        );
      const options = tracked(rebuild(false));
      const loads = [];
      const changes = [];
      const onChange = (tags) => changes.push(tags);
      const bugRow = `[role='option'][data-value='${bug.name}']`;

      class CountingTagFilter extends DSelectTagFilter {
        @emberAction
        load(filter) {
          loads.push(filter);
          return super.load(filter);
        }
      }

      this.siteSettings.tagging_enabled = true;
      this.siteSettings.max_tags_in_filter_list = 30;
      this.siteSettings.max_tags_per_topic = 5;
      await render(
        <template>
          <CountingTagFilter
            @multiple={{true}}
            @onChange={{onChange}}
            @options={{options.value}}
          />
        </template>
      );
      await dSelect().open();
      assert
        .dom(bugRow)
        .doesNotHaveAttribute("aria-disabled", "bug starts enabled");
      assert.strictEqual(
        loads.length,
        1,
        "opening invokes the recipe loader once"
      );

      options.value = rebuild(false);
      await settled();
      assert.strictEqual(
        loads.length,
        1,
        "identical records and settings do not reload"
      );
      assert
        .dom("[role='option']")
        .exists({ count: 2 }, "identical rebuilding retains both tags");

      options.value = rebuild(true);
      await settled();
      assert
        .dom(bugRow)
        .hasAttribute(
          "aria-disabled",
          "true",
          "replacing tag options applies changed disabled settings without explicit reload"
        );
      await dSelect().select(bug.name);
      assert.deepEqual(
        changes,
        [],
        "the tag disabled by replacement cannot be picked"
      );

      const loadsAfterSettingsChange = loads.length;
      options.value = rebuild(true);
      await settled();
      assert.strictEqual(
        loads.length,
        loadsAfterSettingsChange,
        "identically rebuilt disabled options do not reload"
      );
      assert
        .dom(bugRow)
        .hasAttribute(
          "aria-disabled",
          "true",
          "identical rebuilding retains disabled settings"
        );
      await dSelect().select(bug.name);
      assert.deepEqual(
        changes,
        [],
        "identical rebuilding leaves the disabled tag unpickable"
      );
      await dSelect().select(ui.name);
      assert.strictEqual(
        changes.at(-1)?.[0]?.name,
        ui.name,
        "the enabled neighbouring tag is pickable"
      );
    });
  }
);
