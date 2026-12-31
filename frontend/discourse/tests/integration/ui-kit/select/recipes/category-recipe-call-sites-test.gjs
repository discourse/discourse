import { getOwner } from "@ember/owner";
import { find, findAll, render, settled, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import ActivityByCategory from "discourse/admin/components/dashboard/engagement/activity-by-category";
import WhosPosting from "discourse/admin/components/dashboard/engagement/whos-posting";
import ReportFilterCategory from "discourse/admin/components/report-filters/category";
import ReportFilterCategoryList from "discourse/admin/components/report-filters/category-list";
import SchemaSettingField from "discourse/admin/components/schema-setting/field";
import SiteSettingComponent from "discourse/admin/components/site-setting";
import SiteSetting from "discourse/admin/models/site-setting";
import BreadCrumbs from "discourse/components/bread-crumbs";
import BulkTopicActions from "discourse/components/modal/bulk-topic-actions";
import ModalContainer from "discourse/components/modal-container";
import SearchAdvancedOptions from "discourse/components/search-advanced-options";
import SettingDefinitionField from "discourse/components/setting-definition-field";
import UserPreferencesCategories from "discourse/components/user-preferences/categories";
import Form from "discourse/form-kit/components/fk/form";
import { MIGRATED_SELECT_KIT_MODULES } from "discourse/lib/select-kit-modify-class-deprecation";
import DiscourseURL from "discourse/lib/url";
import Category from "discourse/models/category";
import Site from "discourse/models/site";
import GroupManageCategories from "discourse/templates/group/manage/categories";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect, {
  settledWhileLoading,
} from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { extendSelects } from "discourse/tests/helpers/ui-kit/select/select-extension-helpers";
import {
  ALL_CATEGORIES_ID,
  NO_CATEGORIES_ID,
} from "discourse/ui-kit/select/recipes/categories/d-select-category-filter";
import { i18n } from "discourse-i18n";

const TOP = ".category-breadcrumb__category-selector";
const SUB = ".category-breadcrumb__subcategory-selector";

/** The breadcrumb drop matching `selector`. */
function drop(selector) {
  return dSelect(`${selector}.d-select, ${selector} .d-select`);
}

/** Opens the breadcrumb drop matching `selector` and picks the row for `value`. */
async function pick(selector, value) {
  await drop(selector).select(value);
}

module(
  "Integration | ui-kit | select | recipes | category call sites",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
      this.categories = Site.current().categories;
      this.routeTo = sinon.stub(DiscourseURL, "routeTo");
      this.routeToUrl = sinon.stub(DiscourseURL, "routeToUrl");
    });

    module("breadcrumbs", function () {
      test("a pick routes to the matching list", async function (assert) {
        const variants = [
          {
            name: "a top-level pick",
            selector: TOP,
            value: 1,
            url: "/c/bug/1",
          },
          {
            name: "a subcategory pick",
            category: 2,
            selector: SUB,
            value: 26,
            url: "/c/feature/spec/26",
          },
          {
            name: "no subcategories",
            category: 2,
            selector: SUB,
            value: NO_CATEGORIES_ID,
            url: "/c/feature/2/none",
          },
          {
            name: "removing a subcategory filter",
            category: 26,
            selector: SUB,
            value: ALL_CATEGORIES_ID,
            url: "/c/feature/2",
          },
          {
            name: "leaving a no-subcategories list",
            category: 2,
            noSubcategories: true,
            selector: TOP,
            value: 1,
            url: "/c/bug/1",
          },
          {
            name: "removing the filter at the top level",
            category: 1,
            selector: TOP,
            value: ALL_CATEGORIES_ID,
            url: "/",
          },
          {
            name: "a pick with a current tag",
            tag: { id: 7, name: "monkey", slug: "monkey" },
            selector: TOP,
            value: 1,
            url: "/tags/c/bug/1/monkey/7",
          },
          {
            name: "a pick while editing a category",
            category: 1,
            editingCategory: true,
            editingCategoryTab: "settings",
            selector: TOP,
            value: 3,
            url: "/c/meta/edit/settings",
          },
        ];

        for (const variant of variants) {
          this.routeToUrl.resetHistory();
          const category =
            variant.category == null
              ? undefined
              : Category.findById(variant.category);
          await render(
            <template>
              <BreadCrumbs
                @categories={{this.categories}}
                @category={{category}}
                @editingCategory={{variant.editingCategory}}
                @editingCategoryTab={{variant.editingCategoryTab}}
                @noSubcategories={{variant.noSubcategories}}
                @tag={{variant.tag}}
              />
            </template>
          );
          await pick(variant.selector, variant.value);

          assert.true(
            this.routeToUrl.calledOnceWithExactly(variant.url),
            `${variant.name}: routes to ${variant.url}`
          );
        }
      });

      test("a lazy subcategory level asks the server once as its categories arrive", async function (assert) {
        Site.current().set("lazy_load_categories", true);
        const category = Category.findById(2);
        const requests = [];
        pretender.post("/categories/search", () => {
          requests.push(true);
          return response({
            categories_count: 2,
            categories: [
              {
                id: 9701,
                name: "Lazy child A",
                slug: "lazy-a",
                parent_category_id: 2,
                permission: 1,
              },
              {
                id: 9702,
                name: "Lazy child B",
                slug: "lazy-b",
                parent_category_id: 2,
                permission: 1,
              },
            ],
            ancestors: [
              {
                id: 2,
                name: category.name,
                slug: category.slug,
                permission: 1,
              },
            ],
          });
        });
        await render(
          <template>
            <BreadCrumbs
              @categories={{this.categories}}
              @category={{category}}
            />
          </template>
        );
        const sub = drop(SUB);
        await sub.open();

        assert.deepEqual(
          sub
            .options()
            .map((option) => option.value)
            .slice(-2),
          ["9701", "9702"]
        );
        assert.strictEqual(requests.length, 1);
      });

      test("a parent that lists no subcategories by default is asked for all of them", async function (assert) {
        const category = Category.findById(26);
        const parent = category.parentCategory;
        const previous = parent.default_list_filter;
        parent.set("default_list_filter", "none");
        try {
          await render(
            <template>
              <BreadCrumbs
                @categories={{this.categories}}
                @category={{category}}
              />
            </template>
          );
          await pick(SUB, ALL_CATEGORIES_ID);

          assert.true(
            this.routeToUrl.calledOnceWithExactly("/c/feature/2/all")
          );
        } finally {
          parent.set("default_list_filter", previous);
        }
      });

      test("extensions reach the breadcrumbs' category drops by identifier", async function (assert) {
        extendSelects((selects) => {
          selects.forIdentifier("breadcrumb-category", (spec) =>
            spec.config(() => ({
              texts: { placeholder: "breadcrumb level" },
            }))
          );
        });
        await render(
          <template><BreadCrumbs @categories={{this.categories}} /></template>
        );

        assert.dSelect(TOP).hasPlaceholder("breadcrumb level");
      });

      test("a subcategory drop leaves out categories muted through their parent", async function (assert) {
        this.owner
          .lookup("service:current-user")
          .set("indirectly_muted_category_ids", [28]);
        const category = Category.findById(7);
        await render(
          <template>
            <BreadCrumbs
              @categories={{this.categories}}
              @category={{category}}
            />
          </template>
        );
        const sub = drop(SUB);
        await sub.open();

        assert.dSelect(sub).hasOption(27, "an unmuted child is listed");
        assert.dSelect(sub).hasNoOption(28, "a muted child is not");
      });

      test("a lazy subcategory drop asks the server to leave out muted categories", async function (assert) {
        Site.current().set("lazy_load_categories", true);
        const requests = [];
        pretender.post("/categories/search", (request) => {
          requests.push(new URLSearchParams(request.requestBody));
          return response({
            categories: [],
            ancestors: [],
            categories_count: 0,
          });
        });
        const category = Category.findById(7);
        await render(
          <template>
            <BreadCrumbs
              @categories={{this.categories}}
              @category={{category}}
            />
          </template>
        );
        await drop(SUB).open();

        assert.strictEqual(requests.at(-1)?.get("parent_category_id"), "7");
        assert.strictEqual(
          requests.at(-1)?.get("reject_indirectly_muted"),
          "true"
        );
      });
    });

    module("notification levels", function () {
      test("a preferences list offers its own held categories but not another list's", async function (assert) {
        const model = {
          watched_category_ids: [1],
          tracked_category_ids: [2],
          watched_first_post_category_ids: [],
          muted_category_ids: [],
        };
        const selected = [Category.findById(1), Category.findById(2)];
        await render(
          <template>
            <UserPreferencesCategories
              @model={{model}}
              @selectedCategories={{selected}}
              @siteSettings={{this.siteSettings}}
            />
          </template>
        );
        const picker = dSelect(
          ".tracking-controls__watched-categories .d-select"
        );
        await picker.open();
        assert.dSelect(picker).hasOption(1, "its own category is listed");
        assert
          .dSelect(picker)
          .hasNoOption(2, "the tracked category is not offered");
      });

      test("with mute all, a preferences list leaves out the regular list's categories, not the muted list's", async function (assert) {
        this.siteSettings.mute_all_categories_by_default = true;
        const model = {
          watched_category_ids: [1],
          tracked_category_ids: [],
          watched_first_post_category_ids: [],
          regular_category_ids: [2],
          muted_category_ids: [3],
        };
        const selected = [Category.findById(1), Category.findById(2)];
        await render(
          <template>
            <UserPreferencesCategories
              @model={{model}}
              @selectedCategories={{selected}}
              @siteSettings={{this.siteSettings}}
            />
          </template>
        );
        const picker = dSelect(
          ".tracking-controls__watched-categories .d-select"
        );
        await picker.open();
        assert
          .dSelect(picker)
          .hasNoOption(
            2,
            "the regular category, shown on the page, is not offered"
          );
        assert
          .dSelect(picker)
          .hasOption(
            3,
            "the muted category, not shown on the page, is offered"
          );
      });

      test("every preferences list on a lazy site holds a chip for each held category while they load", async function (assert) {
        Site.current().set("lazy_load_categories", true);
        Site.current().set("categories", [Category.findById(1)]);
        Site.current().set("loadedCategoryIds", new Set([1]));
        const lists = [
          ["watched-categories", "watched_category_ids", ["Watched remote"]],
          ["tracked-categories", "tracked_category_ids", ["Tracked remote"]],
          [
            "watched-first-categories",
            "watched_first_post_category_ids",
            ["First post remote"],
          ],
          [
            "muted-categories",
            "muted_category_ids",
            ["Muted remote", "Muted again"],
          ],
        ];
        const remote = lists
          .flatMap(([, , names]) => names)
          .map((name, index) => ({
            id: 9970 + index,
            name,
            slug: `remote-${index}`,
          }));
        const ids = (names) =>
          names.map((name) => remote.find((c) => c.name === name).id);
        let answer;
        const answered = new Promise((done) => (answer = done));
        pretender.get("/categories/find", async (request) => {
          await answered;
          const asked = [request.queryParams.ids].flat().map(Number);
          return response({
            categories: remote.filter((category) =>
              asked.includes(category.id)
            ),
          });
        });
        const user = this.owner.lookup("service:store").createRecord("user", {
          regular_category_ids: [],
          ...Object.fromEntries(
            lists.map(([, key, names]) => [key, ids(names)])
          ),
        });
        const selected = [];

        const rendering = render(
          <template>
            <UserPreferencesCategories
              @model={{user}}
              @selectedCategories={{selected}}
              @siteSettings={{this.siteSettings}}
            />
          </template>
        );
        try {
          await waitFor(".tracking-controls__muted-categories .d-select");
          await settledWhileLoading();
          for (const [list, , names] of lists) {
            assert
              // eslint-disable-next-line no-restricted-syntax -- counts loading chips, which the helpers leave out
              .dom(`.tracking-controls__${list} .d-select__chip`)
              .exists(
                { count: names.length },
                `${list} has a chip for each held category before they arrive`
              );
          }
        } finally {
          answer();
          await rendering;
        }

        for (const [list, key, names] of lists) {
          assert
            .dSelect(`.tracking-controls__${list} .d-select`)
            .hasChipNames(names, `then each ${list} chip names its category`);
          assert.deepEqual(user[key], ids(names), `${key} is unchanged`);
        }
      });

      test("picking a searched category on a lazy site fetches nothing again", async function (assert) {
        Site.current().set("lazy_load_categories", true);
        pretender.post("/categories/search", () =>
          response({
            categories_count: 1,
            categories: [{ id: 9960, name: "Searched pick", slug: "pick9960" }],
            ancestors: [],
          })
        );
        let finds = 0;
        pretender.get("/categories/find", () => {
          finds++;
          return response({ categories: [] });
        });
        const warn = sinon.stub(console, "warn");
        const user = this.owner.lookup("service:store").createRecord("user", {
          watched_category_ids: [],
          tracked_category_ids: [],
          watched_first_post_category_ids: [],
          regular_category_ids: [],
          muted_category_ids: [],
        });
        const selected = [];

        try {
          await render(
            <template>
              <UserPreferencesCategories
                @model={{user}}
                @selectedCategories={{selected}}
                @siteSettings={{this.siteSettings}}
              />
            </template>
          );
          const picker = dSelect(
            ".tracking-controls__watched-categories .d-select"
          );
          await picker.open();
          await picker.search("Searched");
          await picker.select(9960);

          assert.deepEqual(user.watched_category_ids, [9960]);
          assert.strictEqual(finds, 0, "the picked category is not fetched");
          assert.false(
            warn.calledWithMatch(/Multiple calls to Category.asyncFindByIds/),
            "no repeated lookups"
          );
        } finally {
          warn.restore();
        }
      });

      test("a group list offers its own held categories but not another list's", async function (assert) {
        const model = {
          watching_category_ids: [1],
          tracking_category_ids: [2],
        };
        const controller = {
          model,
          selectedCategories: [Category.findById(1), Category.findById(2)],
          siteSettings: this.siteSettings,
        };
        await render(
          <template>
            <GroupManageCategories @controller={{controller}} />
          </template>
        );
        const picker = dSelect(".control-group:nth-of-type(2) .d-select");
        await picker.open();
        assert.dSelect(picker).hasOption(1, "its own category is listed");
        assert
          .dSelect(picker)
          .hasNoOption(2, "the tracking category is not offered");
      });
    });

    module("group notification levels", function () {
      test("every group list on a lazy site holds a chip for each held category while they load, and saves them", async function (assert) {
        Site.current().set("lazy_load_categories", true);
        Site.current().set("categories", [Category.findById(1)]);
        Site.current().set("loadedCategoryIds", new Set([1]));
        const lists = [
          ["watching", "Watching remote"],
          ["tracking", "Tracking remote"],
          ["watching-first-post", "First post remote"],
          ["regular", "Regular remote"],
          ["muted", "Muted remote"],
        ];
        const remote = lists.map(([, name], index) => ({
          id: 9990 + index,
          name,
          slug: `group-remote-${index}`,
        }));
        const key = (list) => `${list.replaceAll("-", "_")}_category_ids`;
        let answer;
        const answered = new Promise((done) => (answer = done));
        pretender.get("/categories/find", async (request) => {
          await answered;
          const asked = [request.queryParams.ids].flat().map(Number);
          return response({
            categories: remote.filter((category) =>
              asked.includes(category.id)
            ),
          });
        });
        const group = this.owner.lookup("service:store").createRecord("group", {
          id: 42,
          name: "remote-defaults",
          ...Object.fromEntries(
            lists.map(([list], index) => [key(list), [remote[index].id]])
          ),
        });
        const controller = {
          model: group,
          selectedCategories: [],
          siteSettings: this.siteSettings,
        };
        const field = (list) =>
          `.control-group:has(#group-${list}-categories-label) .d-select`;

        const rendering = render(
          <template>
            <GroupManageCategories @controller={{controller}} />
          </template>
        );
        try {
          await waitFor(field("muted"));
          await settledWhileLoading();
          for (const [list] of lists) {
            assert
              // eslint-disable-next-line no-restricted-syntax -- counts loading chips, which the helpers leave out
              .dom(`${field(list)} .d-select__chip`)
              .exists(
                { count: 1 },
                `${list} has its chip before the category arrives`
              );
          }
        } finally {
          answer();
          await rendering;
        }

        lists.forEach(([list, name], index) => {
          assert
            .dSelect(field(list))
            .hasChipNames([name], `then the ${list} chip names its category`);
          assert.deepEqual(
            group.asJSON()[key(list)],
            [remote[index].id],
            `${list} saves its held category`
          );
        });

        await dSelect(field("tracking")).select(1);
        assert.deepEqual(
          group.asJSON().tracking_category_ids,
          [remote[1].id, 1],
          "a pick saves with the held category"
        );
      });
    });

    module("lazy sites keep held categories", function (nestedHooks) {
      const REMOTE = { id: 9990, name: "Remote held", slug: "remote-held" };

      nestedHooks.beforeEach(function () {
        this.loaded = Category.findById(1);
        Site.current().set("lazy_load_categories", true);
        Site.current().set("categories", [this.loaded]);
        Site.current().set("loadedCategoryIds", new Set([1]));
        pretender.get("/categories/find", (request) => {
          // Like the endpoint, it answers every category it was asked for.
          const asked = [request.queryParams.ids].flat().map(Number);
          return response({
            categories: [this.loaded, REMOTE]
              .filter((category) => asked.includes(category.id))
              .map(({ id, name, slug }) => ({ id, name, slug })),
          });
        });
        this.reportRequests = [];
        for (const report of [
          "posters_by_member_type",
          "activity_by_category",
        ]) {
          pretender.get(`/admin/reports/${report}.json`, (request) => {
            this.reportRequests.push(request.queryParams);
            return response({ report: { data: [], total: 0 } });
          });
        }
        pretender.put(
          "/admin/dashboard/sections/engagement/settings/:name",
          () => response({})
        );
      });

      test("a report's category list filter keeps a held category the site hasn't loaded", async function (assert) {
        const filter = { id: "category", default: [1, REMOTE.id] };
        const applied = [];
        const applyFilter = (id, value) => applied.push([id, value]);
        await render(
          <template>
            <ReportFilterCategoryList
              @applyFilter={{applyFilter}}
              @filter={{filter}}
            />
          </template>
        );

        assert
          .dSelect()
          .hasChipNames([this.loaded.name, REMOTE.name], "both are held");

        await dSelect().removeByName(this.loaded.name);
        await dSelect().open();
        await dSelect().close();

        assert.deepEqual(applied, [["category", [REMOTE.id]]]);
      });

      test("the dashboard's who's posting filter keeps a held category the site hasn't loaded", async function (assert) {
        const posters = {
          total: 0,
          groups: [],
          rows: [],
          category_ids: [1, REMOTE.id],
        };
        const start = new Date("2026-04-01");
        const end = new Date("2026-04-30");
        await render(
          <template>
            <WhosPosting
              @endDate={{end}}
              @posters={{posters}}
              @startDate={{start}}
            />
          </template>
        );

        assert
          .dSelect()
          .hasChipNames([this.loaded.name, REMOTE.name], "both are held");

        await dSelect().removeByName(this.loaded.name);
        await dSelect().open();
        await dSelect().close();

        assert.strictEqual(
          this.reportRequests.at(-1)?.["filters[category_ids]"],
          String(REMOTE.id)
        );
      });

      test("the dashboard's activity by category filter keeps a held category the site hasn't loaded", async function (assert) {
        const activity = { total: 0, rows: [], category_ids: [1, REMOTE.id] };
        const start = new Date("2026-04-01");
        const end = new Date("2026-04-30");
        await render(
          <template>
            <ActivityByCategory
              @activity={{activity}}
              @endDate={{end}}
              @startDate={{start}}
            />
          </template>
        );

        assert
          .dSelect()
          .hasChipNames([this.loaded.name, REMOTE.name], "both are held");

        await dSelect().removeByName(this.loaded.name);

        assert.strictEqual(
          this.reportRequests.at(-1)?.["filters[category_ids]"],
          String(REMOTE.id)
        );
      });
    });

    module("names", function () {
      /**
       * Asserts the picker in `container` is named by the caption found there.
       * The message is `container`'s class, after `prefix` when one is given.
       */
      function assertNamedByCaption(assert, container, caption, prefix) {
        const picker = dSelect(container.querySelector(".d-select"));
        assert
          .dSelect(picker)
          .hasAccessibleName(
            container.querySelector(caption).textContent.trim(),
            prefix ? `${prefix}: ${container.className}` : container.className
          );
      }

      test("each preferences list is named by its caption, with and without mute all", async function (assert) {
        for (const muteAll of [false, true]) {
          this.siteSettings.mute_all_categories_by_default = muteAll;
          const model = {
            watchedCategories: [],
            trackedCategories: [],
            watchedFirstPostCategories: [],
            regularCategories: [],
            mutedCategories: [],
          };
          const selected = [];
          await render(
            <template>
              <UserPreferencesCategories
                @model={{model}}
                @selectedCategories={{selected}}
                @siteSettings={{this.siteSettings}}
              />
            </template>
          );

          const lists = findAll(".tracking-controls");
          assert.strictEqual(
            lists.length,
            4,
            `mute all ${muteAll}: four lists are drawn`
          );
          for (const list of lists) {
            assertNamedByCaption(assert, list, "label", `mute all ${muteAll}`);
          }
        }
      });

      test("each group list is named by its caption", async function (assert) {
        const controller = {
          model: {},
          selectedCategories: [],
          siteSettings: this.siteSettings,
        };
        await render(
          <template>
            <GroupManageCategories @controller={{controller}} />
          </template>
        );

        const groups = findAll(".control-group").filter((group) =>
          group.querySelector(".d-select")
        );
        assert.strictEqual(groups.length, 5);
        for (const group of groups) {
          assertNamedByCaption(assert, group, "label");
        }
      });

      test("advanced search's category picker is named by its caption", async function (assert) {
        const noop = () => {};
        await render(
          <template>
            <SearchAdvancedOptions
              @expandFilters={{true}}
              @onChangeSearchTerm={{noop}}
              @searchTerm=""
            />
          </template>
        );

        assertNamedByCaption(
          assert,
          find(".advanced-search-category"),
          ".control-label"
        );
      });

      test("category and category_list form fields are named by their title", async function (assert) {
        for (const type of ["category", "category_list"]) {
          const definition = { key: "picked", label: "Picked here", type };
          await render(
            <template>
              <Form as |form|>
                <SettingDefinitionField
                  @definition={{definition}}
                  @form={{form}}
                />
              </Form>
            </template>
          );

          assertNamedByCaption(
            assert,
            find(".form-kit__field"),
            ".form-kit__container-title > span",
            type
          );
        }
      });

      test("a category list site setting is named by its heading", async function (assert) {
        const setting = SiteSetting.create({
          category: "foo",
          default: "",
          description: "",
          humanized_name: "Picked here",
          setting: "picked_here",
          type: "category_list",
          value: "",
        });
        await render(
          <template><SiteSettingComponent @setting={{setting}} /></template>
        );

        assert.dSelect(".setting .d-select").hasAccessibleName("Picked here");
      });

      test("a categories schema field is named by its label", async function (assert) {
        const setting = {};
        const spec = { type: "categories" };
        const noop = () => {};
        await render(
          <template>
            <SchemaSettingField
              @label="Picked here"
              @name="picked"
              @onValueChange={{noop}}
              @setting={{setting}}
              @spec={{spec}}
            />
          </template>
        );

        assertNamedByCaption(
          assert,
          find(".schema-field"),
          ".schema-field__label"
        );
      });

      test("a report's category and category list filters are named for what they filter", async function (assert) {
        for (const [kind, Filter, name] of [
          ["category", ReportFilterCategory, "categories.category"],
          ["category list", ReportFilterCategoryList, "categories.categories"],
        ]) {
          const filter = { id: "category" };
          const noop = () => {};
          await render(
            <template>
              <Filter @applyFilter={{noop}} @filter={{filter}} />
            </template>
          );

          assert
            .dSelect()
            .hasAccessibleName(i18n(name), `${kind}: is named ${i18n(name)}`);
        }
      });

      test("the dashboard's activity by category filter is named for what it filters and how many it holds", async function (assert) {
        const activity = { total: 0, rows: [] };
        const start = new Date("2026-04-01");
        const end = new Date("2026-04-30");
        await render(
          <template>
            <ActivityByCategory
              @activity={{activity}}
              @endDate={{end}}
              @startDate={{start}}
            />
          </template>
        );

        assert.dSelect(".db-activity .d-select").hasAccessibleName(
          i18n("d_select.label_with_count", {
            label: i18n("categories.categories"),
            count: 0,
          })
        );
      });

      test("the dashboard's category filters show two chips and count the rest", async function (assert) {
        const ids = this.categories.slice(0, 4).map((category) => category.id);
        const activity = { total: 0, rows: [], category_ids: ids };
        const posters = { total: 0, groups: [], rows: [], category_ids: ids };
        const start = new Date("2026-04-01");
        const end = new Date("2026-04-30");
        await render(
          <template>
            <ActivityByCategory
              @activity={{activity}}
              @endDate={{end}}
              @startDate={{start}}
            />
            <WhosPosting
              @endDate={{end}}
              @posters={{posters}}
              @startDate={{start}}
            />
          </template>
        );

        assert.dom(".d-select-category").exists({ count: 2 });
        for (const field of findAll(".d-select-category")) {
          assert.strictEqual(
            dSelect(field).chips().length,
            2,
            "two chips are drawn"
          );
          assert.dSelect(field).hasMoreChips("+2", "the others are counted");
        }
      });

      test("the bulk category change is named by its description", async function (assert) {
        await render(<template><ModalContainer /></template>);
        getOwner(this)
          .lookup("service:modal")
          .show(BulkTopicActions, {
            model: {
              action: "update-category",
              bulkSelectHelper: { selected: [], toggleBulkSelect() {} },
              description: "Move them here:",
              title: "Update category",
            },
          });
        await settled();

        assertNamedByCaption(
          assert,
          find(".d-modal"),
          ".topic-bulk-actions-modal__description"
        );
      });
    });

    module("settings and search", function () {
      test("a category list setting stores ids joined by pipes", async function (assert) {
        const definition = {
          key: "picked",
          label: "Picked",
          type: "category_list",
        };
        const data = { picked: "1|2" };
        await render(
          <template>
            <Form @data={{data}} as |form formData|>
              <SettingDefinitionField
                @definition={{definition}}
                @form={{form}}
              />
              <span class="value-probe" data-value={{formData.picked}}></span>
            </Form>
          </template>
        );
        await dSelect().select(3);

        assert.dom(".value-probe").hasAttribute("data-value", "1|2|3");
      });

      test("advanced search filters by the picked category", async function (assert) {
        const change = sinon.spy();
        await render(
          <template>
            <SearchAdvancedOptions
              @expandFilters={{true}}
              @onChangeSearchTerm={{change}}
              @searchTerm=""
            />
          </template>
        );
        await dSelect("#search-in-category").select(26);

        assert.strictEqual(change.lastCall.args[0].trim(), "#feature:spec");
      });

      test("advanced search offers categories the user cannot post in", async function (assert) {
        Site.current().updateCategories([
          {
            id: 9901,
            name: "Readable only",
            slug: "readable",
            permission: null,
          },
        ]);
        const change = sinon.spy();
        await render(
          <template>
            <SearchAdvancedOptions
              @expandFilters={{true}}
              @onChangeSearchTerm={{change}}
              @searchTerm=""
            />
          </template>
        );
        const picker = dSelect("#search-in-category");
        await picker.search("readable");

        assert.dSelect(picker).hasOptions(["9901"]);
      });
    });

    module("extensions", function () {
      test("patches on the category pickers are reported once their call sites migrate", function (assert) {
        for (const path of [
          "category-chooser",
          "category-drop",
          "category-drop/category-drop-header",
          "category-drop-more-collection",
          "category-row",
          "category-selector",
          "multiple-categories-selector",
          "search-advanced-category-chooser",
          "selected-choice-category",
        ]) {
          assert.true(MIGRATED_SELECT_KIT_MODULES.has(path), path);
        }
      });
    });
  }
);
