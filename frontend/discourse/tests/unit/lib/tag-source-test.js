import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import * as tagSource from "discourse/lib/tag-source";
import {
  knownTagId,
  resetTagSourceCache,
  resolveTagNames,
  searchTagGroups,
  searchTags,
  tagSettings,
  topTags,
} from "discourse/lib/tag-source";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

const SETTINGS = {
  max_tag_search_results: 5,
  tags_sort_alphabetically: false,
  max_tag_length: 20,
  force_lowercase_tags: false,
};

module("Unit | lib | tag-source", function (hooks) {
  setupTest(hooks);

  hooks.afterEach(function () {
    resetTagSourceCache();
  });

  test("searchTags sends the loader context", async function (assert) {
    let params;
    pretender.get("/tags/filter/search", (request) => {
      params = request.queryParams;
      return response({
        results: [{ id: 1, name: "bug", text: "bug", count: 4 }],
      });
    });

    const result = await searchTags("ba", {
      context: {
        categoryId: 3,
        everyTag: false,
        selectedTagIds: [1, 2],
        excludeSynonyms: true,
      },
      limit: 50,
      siteSettings: SETTINGS,
    });

    assert.strictEqual(params.q, "ba");
    assert.strictEqual(
      params.limit,
      "5",
      "the limit is clamped to the site maximum"
    );
    assert.strictEqual(params.categoryId, "3");
    const selected = params["selected_tag_ids[]"] ?? params.selected_tag_ids;
    assert.deepEqual(selected, ["1", "2"]);
    assert.strictEqual(params.filterForInput, "true");
    assert.strictEqual(params.excludeSynonyms, "true");
    assert.deepEqual(result.items, [
      { id: 1, name: "bug", text: "bug", count: 4 },
    ]);
  });

  test("everyTag skips the input filter", async function (assert) {
    let params;
    pretender.get("/tags/filter/search", (request) => {
      params = request.queryParams;
      return response({ results: [] });
    });

    await searchTags("", {
      context: { everyTag: true },
      siteSettings: SETTINGS,
    });

    assert.strictEqual(params.filterForInput, undefined);
  });

  test("a disabled row is listed as it came, and its reason describes its option", async function (assert) {
    pretender.get("/tags/filter/search", () =>
      response({
        results: [
          {
            id: 2,
            name: "child",
            text: "child",
            count: 0,
            disabled: true,
            title: "Requires parent",
          },
        ],
        forbidden: "nope",
        forbidden_message: "Not allowed",
        required_tag_group: { name: "Kind", min_count: 1, remaining_count: 1 },
      })
    );

    const result = await searchTags("ch", {
      context: {},
      siteSettings: SETTINGS,
    });

    const [row] = result.items;
    assert.true(row.disabled, "the row keeps the server's fields");
    assert.strictEqual(row.description, undefined, "the row is not rewritten");
    assert.deepEqual(
      tagSettings(row),
      { disabled: true, description: "Requires parent" },
      "a refused tag can't be picked, and its refusal reason describes it"
    );
    assert.strictEqual(result.forbidden, "nope");
    assert.deepEqual(result.requiredTagGroup, {
      name: "Kind",
      min_count: 1,
      remaining_count: 1,
    });
  });

  test("a tag's settings describe it with its own description, cut at 200 characters", function (assert) {
    assert.deepEqual(
      tagSettings({ id: 1, name: "rock", description: "Loud music" }),
      { description: "Loud music" },
      "an allowed tag is described and can be picked"
    );
    assert.deepEqual(
      tagSettings({ id: 4, name: "metal", description: "x".repeat(300) }),
      { description: `${"x".repeat(200)}…` },
      "a long description is cut, as a category's is"
    );
    assert.deepEqual(
      tagSettings({ id: 2, name: "pop", description: "" }),
      {},
      "an empty description draws nothing"
    );
    assert.deepEqual(
      tagSettings({ id: 3, name: "jazz", disabled: true }),
      { disabled: true },
      "a refusal without a reason draws nothing"
    );
  });

  test("a failed search rejects", async function (assert) {
    pretender.get("/tags/filter/search", () => response(500, {}));

    await assert.rejects(
      searchTags("x", { context: {}, siteSettings: SETTINGS })
    );
  });

  test("searchTags compares the cleaned term when sorting alphabetically", async function (assert) {
    pretender.get("/tags/filter/search", () =>
      response({
        results: [
          { id: 1, name: "rock" },
          { id: 2, name: "rock-band" },
          { id: 3, name: "alpha-rock" },
        ],
      })
    );

    const result = await searchTags("Rock!", {
      context: {},
      siteSettings: { ...SETTINGS, tags_sort_alphabetically: true },
    });

    assert.deepEqual(
      result.items.map((r) => r.name),
      ["rock", "alpha-rock", "rock-band"]
    );
  });

  test("resolveTagNames looks unknown names up once and remembers their ids", async function (assert) {
    const requests = [];
    pretender.get("/tags/filter/search", (request) => {
      requests.push(request.queryParams);
      return response({
        results: [
          { id: 4, name: "Localized A", original_name: "a" },
          { id: 8, name: "b" },
        ],
      });
    });

    await resolveTagNames(["A", "b", "missing", "B"]);
    assert.deepEqual(
      [].concat(requests[0]["names[]"] ?? requests[0].names),
      ["a", "b", "missing"],
      "one request asks for each name once, lowercased"
    );
    assert.strictEqual(requests[0].q, undefined, "it sends no search term");
    assert.strictEqual(
      knownTagId("A"),
      4,
      "a translated tag by its stored name"
    );
    assert.strictEqual(knownTagId("b"), 8);
    assert.strictEqual(knownTagId("missing"), undefined);

    await resolveTagNames(["b", "MISSING", "a"]);
    assert.strictEqual(
      requests.length,
      1,
      "known names and misses are not asked again"
    );

    resetTagSourceCache();
    assert.strictEqual(knownTagId("b"), undefined, "reset forgets the ids");
    await resolveTagNames(["missing"]);
    assert.strictEqual(requests.length, 2, "and the misses");
  });

  test("resolveTagNames sends no request without names", async function (assert) {
    let requests = 0;
    pretender.get("/tags/filter/search", () => {
      requests++;
      return response({ results: [] });
    });

    await resolveTagNames([]);

    assert.strictEqual(requests, 0);
  });

  test("resolveTagNames splits at the endpoint's limit of 100 names", async function (assert) {
    const requests = [];
    pretender.get("/tags/filter/search", (request) => {
      requests.push(
        [].concat(request.queryParams["names[]"] ?? request.queryParams.names)
          .length
      );
      return response({ results: [] });
    });

    await resolveTagNames(Array.from({ length: 130 }, (_, i) => `t${i}`));

    assert.deepEqual(requests, [100, 30]);
  });

  test("a search remembers the ids of the tags it returns, by stored name", async function (assert) {
    pretender.get("/tags/filter/search", () =>
      response({
        results: [{ id: 1, name: "戦略", original_name: "strategy" }],
      })
    );

    await searchTags("", { context: {}, siteSettings: SETTINGS });

    assert.strictEqual(knownTagId("Strategy"), 1);
  });

  test("searchTagGroups keys groups by name", async function (assert) {
    let params;
    pretender.get("/tag_groups/filter/search", (request) => {
      params = request.queryParams;
      return response({ results: [{ name: "Kind", tags: [] }] });
    });

    const items = await searchTagGroups("ki", { siteSettings: SETTINGS });

    assert.strictEqual(params.q, "ki");
    assert.deepEqual(items, [{ id: "Kind", name: "Kind" }]);
  });

  test("topTags prefers the category's top tags", function (assert) {
    const site = { top_tags: ["a", "b"], category_top_tags: ["c"] };
    assert.deepEqual(topTags({ site, categoryId: 3 }), ["c"]);
    assert.deepEqual(topTags({ site }), ["a", "b"]);
    assert.deepEqual(topTags({ site: {} }), []);
  });

  test("prefers the stored name over a translated one", function (assert) {
    assert.strictEqual(
      tagSource.storedName?.({
        id: 1,
        name: "戦略",
        original_name: "strategy",
      }),
      "strategy",
      "a translated row yields its stored name"
    );
    assert.strictEqual(
      tagSource.storedName?.({ id: 2, name: "design" }),
      "design",
      "an untranslated row yields its name"
    );
  });

  test("search keeps original_name on its rows", async function (assert) {
    pretender.get("/tags/filter/search", () =>
      response({
        results: [{ id: 1, name: "戦略", original_name: "strategy" }],
      })
    );

    const { items } = await searchTags("st", {
      context: {},
      siteSettings: SETTINGS,
    });

    assert.strictEqual(items[0].original_name, "strategy");
  });
});
