import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import FilterSuggestions, {
  registerFilterTypeSuggester,
  resetFilterTypeSuggesters,
} from "discourse/lib/filter-suggestions";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

function buildTips() {
  return [
    {
      name: "category:",
      description: "Pick a category",
      type: "category",
      priority: 1,
      prefixes: [
        { name: "-", description: "exclude category" },
        { name: "=", description: "no subcategories" },
      ],
    },
    {
      name: "tag:",
      chip_merge: { mode: "all" },
      alias: "tags:",
      description: "Pick tags",
      type: "tag",
      priority: 1,
      delimiters: [
        { name: ",", description: "add" },
        { name: "+", description: "intersect" },
      ],
    },
    { name: "status:", description: "Pick a status" },
    {
      name: "order:views",
      description: "Sort by views",
      prefixes: [],
    },
    {
      name: "status:solved",
      description: "Solved topics",
      priority: 1,
    },
    {
      name: "status:unsolved",
      description: "Unsolved topics",
      priority: 1,
    },
    {
      name: "users:",
      description: "Users",
      type: "username",
      priority: 1,
      delimiters: [
        { name: ",", description: "any" },
        { name: "+", description: "all" },
      ],
    },
    {
      name: "group:",
      alias: "groups:",
      description: "Group",
      type: "group",
      priority: 1,
      delimiters: [
        { name: ",", description: "any" },
        { name: "+", description: "all" },
      ],
    },
    {
      name: "after:",
      description: "Filter by date",
      type: "date",
      priority: 1,
    },
    { name: "min:", description: "Min number", type: "number" },
  ];
}

function buildContext() {
  return {
    site: {
      categories: [
        { id: 1, name: "Support", slug: "support" },
        { id: 2, name: "Meta", slug: "meta" },
      ],
    },
  };
}

module("Unit | Utility | FilterSuggestions", function (hooks) {
  setupTest(hooks);

  hooks.afterEach(function () {
    resetFilterTypeSuggesters();
  });

  test("top-level tips for empty input are priority=1 and sorted by name", async function (assert) {
    const tips = buildTips();

    const { suggestions } = await FilterSuggestions.getSuggestions(
      "",
      tips,
      buildContext()
    );
    const names = suggestions.map((s) => s.name);

    assert.deepEqual(
      names,
      [
        "after:",
        "category:",
        "group:",
        "status:solved",
        "status:unsolved",
        "tag:",
        "users:",
      ],
      "returns only top-level tips sorted alphabetically within same priority"
    );
  });

  test("trailing space switches back to top-level tips", async function (assert) {
    const tips = buildTips();
    const baseline = await FilterSuggestions.getSuggestions(
      "",
      tips,
      buildContext()
    );

    const { suggestions, activeFilter } =
      await FilterSuggestions.getSuggestions(
        "category:support ",
        tips,
        buildContext()
      );

    assert.strictEqual(
      activeFilter,
      null,
      "no active filter after trailing space"
    );
    assert.deepEqual(
      suggestions.map((s) => s.name),
      baseline.suggestions.map((s) => s.name),
      "shows top-level tips after trailing space"
    );
  });

  test("prefix filters works as expected", async function (assert) {
    const tips = buildTips();
    const { suggestions, activeFilter } =
      await FilterSuggestions.getSuggestions("cat", tips, buildContext());
    const names = suggestions.map((s) => s.name);

    assert.deepEqual(names, ["category:", "-category:", "=category:"]);
    assert.strictEqual(activeFilter, null, "activeFilter is not set yet");

    const negated = await FilterSuggestions.getSuggestions(
      "-cat",
      tips,
      buildContext()
    );
    assert.deepEqual(
      negated.suggestions.map((s) => s.name),
      ["-category:"],
      "-cat matches only the negated category tip"
    );

    const negatedOrder = await FilterSuggestions.getSuggestions(
      "-order",
      tips,
      buildContext()
    );
    assert.deepEqual(
      negatedOrder.suggestions.map((s) => s.name),
      [],
      "order tips advertise no prefixes"
    );
  });

  test("does not show suggestions for already matched filters", async function (assert) {
    const tips = buildTips();
    const { suggestions, activeFilter } =
      await FilterSuggestions.getSuggestions("status:", tips, buildContext());
    const names = suggestions.map((s) => s.name);
    assert.deepEqual(
      names,
      ["status:solved", "status:unsolved"],
      "shows only status suggestions"
    );

    assert.strictEqual(activeFilter, null, "activeFilter is not set yet");
  });

  test("category value suggestions match category slug and set activeFilter", async function (assert) {
    const tips = buildTips();

    const { suggestions, activeFilter } =
      await FilterSuggestions.getSuggestions(
        "category:sup",
        tips,
        buildContext()
      );
    const slugs = suggestions.map((s) => s.term);

    assert.strictEqual(activeFilter, "category", "activeFilter is category");
    assert.true(slugs.includes("support"), "suggests matching category");
    assert.true(suggestions[0].isSuggestion, "marks as suggestion items");
  });

  test("topic date shortcuts retain their calendar units", async function (assert) {
    const tips = [{ name: "created-after:", type: "date" }];
    const { suggestions } = await FilterSuggestions.getSuggestions(
      "created-after:",
      tips
    );
    assert.deepEqual(
      suggestions.map((option) => option.term),
      ["1", "1w", "1mo", "1y"]
    );
    const byDays = await FilterSuggestions.getSuggestions(
      "created-after:30",
      tips
    );
    assert.deepEqual(
      byDays.suggestions.map((option) => option.term),
      ["30"]
    );
  });

  test("date suggestions filter by value and description", async function (assert) {
    const tips = buildTips();

    const valueFiltered = await FilterSuggestions.getSuggestions(
      "after:7",
      tips,
      buildContext()
    );
    assert.true(
      valueFiltered.suggestions.some((s) => s.term === "7"),
      "includes 7 when filtering by value"
    );

    const descFiltered = await FilterSuggestions.getSuggestions(
      "after:week",
      tips,
      buildContext()
    );
    assert.true(
      descFiltered.suggestions.length > 0,
      "filters by description substring"
    );

    const placeholder = await FilterSuggestions.getSuggestions(
      "after:descr",
      tips,
      buildContext()
    );
    assert.deepEqual(
      placeholder.suggestions,
      [],
      "date descriptions resolve to real translations"
    );
  });

  test("number suggestions include defaults and filter by partial", async function (assert) {
    const tips = buildTips();

    const defaults = await FilterSuggestions.getSuggestions(
      "min:",
      tips,
      buildContext()
    );
    assert.deepEqual(
      defaults.suggestions.map((s) => s.term),
      ["0", "1", "5", "10", "20"],
      "default number options are provided"
    );

    const filtered = await FilterSuggestions.getSuggestions(
      "min:1",
      tips,
      buildContext()
    );
    assert.true(
      filtered.suggestions.some((s) => s.term === "1"),
      "includes number matching partial"
    );
  });

  test("number suggestions respect the minimum", async function (assert) {
    const tips = [{ name: "max_results:", type: "number", min: 1 }];

    const { suggestions } = await FilterSuggestions.getSuggestions(
      "max_results:",
      tips,
      buildContext()
    );

    assert.deepEqual(
      suggestions.map((suggestion) => suggestion.term),
      ["1", "5", "10", "20"],
      "omits values below the minimum"
    );
  });

  test("top-level tips are limited to 20", async function (assert) {
    const many = [];
    for (let i = 0; i < 30; i++) {
      many.push({
        name: `z${i}:`,
        description: "x",
        type: "text",
        priority: 1,
      });
    }

    const { suggestions } = await FilterSuggestions.getSuggestions(
      "",
      many,
      buildContext()
    );
    assert.strictEqual(suggestions.length, 20, "limits results to 20");
  });

  test("tag continuations use the chosen delimiter throughout the list", async function (assert) {
    pretender.get("/tags/filter/search.json", () =>
      response({ results: [{ name: "code", count: 2 }] })
    );

    for (const query of ["-tags:photos, art, code", "-tags:photos+art+code"]) {
      const { suggestions } = await FilterSuggestions.getSuggestions(
        query,
        buildTips()
      );
      assert.deepEqual(
        suggestions.map(({ name }) => name),
        [
          query.replaceAll(" ", ""),
          "-tags:photos,art,code,",
          "-tags:photos+art+code+",
        ],
        `offers both continuations for ${query}`
      );
    }
  });

  test("username suggestions include delimiters when exact match is present", async function (assert) {
    pretender.get("/u/search/users.json", () =>
      response({ users: [{ username: "sam", name: "Sam" }] })
    );

    const res = await FilterSuggestions.getSuggestions(
      "users:sam",
      buildTips(),
      buildContext()
    );
    const names = res.suggestions.map((s) => s.name);

    assert.true(names.includes("users:sam+"), "offers + delimiter");
    assert.true(names.includes("users:sam,"), "offers , delimiter");
  });

  test("group suggestions are fetched and include delimiters", async function (assert) {
    pretender.get("/groups/search.json", () =>
      response([{ name: "team", full_name: "Team" }])
    );

    const res = await FilterSuggestions.getSuggestions(
      "group:te",
      buildTips(),
      buildContext()
    );
    const names = res.suggestions.map((s) => s.name);

    assert.true(names.includes("group:team"), "includes group name suggestion");
  });

  test("attendee shortcuts match their descriptions and can continue a list", async function (assert) {
    pretender.get("/u/search/users.json", () => response({ users: [] }));
    const tips = [
      {
        name: "event-attending:",
        type: "username",
        chip_merge: { mode: "any" },
        extra_entries: [{ name: "me", description: "Events you're going to" }],
      },
    ];
    const suggest = (search) =>
      FilterSuggestions.getEditorSuggestions(
        "event-attending",
        search,
        tips,
        buildContext()
      );

    assert.deepEqual(
      (await suggest("going")).map((item) => item.name),
      ["event-attending:me"]
    );
    assert.deepEqual(
      (await suggest("sam,m")).map((item) => item.name),
      ["event-attending:sam,me"]
    );
    assert.deepEqual(await suggest("me,"), []);
  });

  test("username_group_list suggests users and filters out already-used values", async function (assert) {
    pretender.get("/u/search/users.json", () =>
      response({
        users: [
          { username: "sam", name: "Sam" },
          { username: "cam", name: "Cam" },
        ],
      })
    );
    pretender.get("/groups/search.json", () => response([]));

    const tips = [
      {
        name: "assigned:",
        description: "Assigned",
        type: "username_group_list",
        priority: 1,
        delimiters: [{ name: ",", description: "add" }],
      },
    ];

    const first = await FilterSuggestions.getSuggestions(
      "assigned:am",
      tips,
      buildContext()
    );
    const firstTerms = first.suggestions.map((s) => s.term);

    assert.true(firstTerms.includes("sam"), "finds user sam");
    assert.true(firstTerms.includes("cam"), "finds user cam");

    const second = await FilterSuggestions.getSuggestions(
      "assigned:cam,",
      tips,
      buildContext()
    );
    const secondTerms = second.suggestions.map((s) => s.term);

    assert.true(secondTerms.includes("sam"), "sam remains available");
    assert.false(
      secondTerms.includes("cam"),
      "cam is excluded after being used"
    );

    const exact = await FilterSuggestions.getSuggestions(
      "assigned:sam",
      tips,
      buildContext()
    );

    assert.true(
      exact.suggestions.map((s) => s.name).includes("assigned:sam,"),
      "offers the delimiter continuation for an exact match"
    );
  });

  test("continues only compatible notification levels in a merged chip", async function (assert) {
    const tips = [
      {
        name: "in:",
        chip_merge: { mode: "any", only: ["watching", "tracking", "muted"] },
      },
      ...["watching", "tracking", "muted", "pinned"].map((level) => ({
        name: "in:" + level,
      })),
    ];
    const { suggestions } = await FilterSuggestions.getSuggestions(
      "-in:watching,",
      tips
    );
    assert.deepEqual(
      suggestions.map(({ name }) => name),
      ["-in:watching,tracking", "-in:watching,muted"]
    );
  });

  test("switches list operators outside quoted custom values", async function (assert) {
    registerFilterTypeSuggester("quoted", ({ searchTerm }) => [
      { term: searchTerm, quote: true },
    ]);
    const tips = [
      {
        name: "custom:",
        type: "quoted",
        chip_merge: { mode: "all", quoted: true },
        delimiters: [{ name: "," }, { name: "+" }],
      },
    ];
    const { suggestions } = await FilterSuggestions.getSuggestions(
      `custom:"C++",'Auth, SSO'`,
      tips
    );
    assert.deepEqual(
      suggestions.map(({ name }) => name),
      [
        'custom:"C++","Auth, SSO"',
        `custom:"C++",'Auth, SSO',`,
        `custom:"C++"+'Auth, SSO'+`,
      ]
    );
  });

  test("tag_group suggestions properly quote names with special characters", async function (assert) {
    pretender.get("/tag_groups/filter/search.json", () =>
      response({
        results: [
          { name: "Simple", tag_names: ["tag1"] },
          { name: "My Tag Group", tag_names: ["tag2"] },
          { name: 'Quote "Test" Group', tag_names: ["tag3"] },
          { name: "It's a Group", tag_names: ["tag4"] },
        ],
      })
    );

    const tips = [
      {
        name: "tag_group:",
        description: "Tag Group",
        type: "tag_group",
        priority: 1,
      },
    ];

    const res = await FilterSuggestions.getSuggestions(
      "tag_group:",
      tips,
      buildContext()
    );
    const terms = res.suggestions.map((s) => s.term);

    assert.strictEqual(terms[0], "Simple", "simple names are not quoted");
    assert.strictEqual(
      terms[1],
      '"My Tag Group"',
      "names with spaces are quoted"
    );
    assert.strictEqual(
      terms[2],
      "'Quote \"Test\" Group'",
      "names with double quotes use single quotes"
    );
    assert.strictEqual(
      terms[3],
      '"It\'s a Group"',
      "names with single quotes use double quotes"
    );
  });

  test("custom filter type suggesters support prefixes, delimiters, and quoting", async function (assert) {
    registerFilterTypeSuggester(
      "custom_tag",
      async ({ searchTerm, previousValues }) => {
        const items = [
          { term: "kubernetes", description: "Kubernetes (5)" },
          { term: "docker", description: "Docker (3)" },
          {
            term: "Service Mesh",
            description: "Service Mesh (2)",
            quote: true,
          },
        ];

        return items.filter(
          (item) =>
            !previousValues.includes(item.term) &&
            (!searchTerm ||
              item.term.toLowerCase().includes(searchTerm.toLowerCase()))
        );
      }
    );

    const tips = [
      {
        name: "custom:",
        description: "Custom filter",
        type: "custom_tag",
        priority: 1,
        delimiters: [
          { name: ",", description: "any" },
          { name: "+", description: "all" },
        ],
        prefixes: [{ name: "-", description: "exclude" }],
      },
    ];

    const single = await FilterSuggestions.getSuggestions(
      "custom:ser",
      tips,
      buildContext()
    );
    assert.deepEqual(
      single.suggestions.map((s) => s.name),
      ['custom:"Service Mesh"'],
      "quotes terms when quote: true and preserves filter prefix"
    );

    const negated = await FilterSuggestions.getSuggestions(
      "-custom:kube",
      tips,
      buildContext()
    );
    assert.deepEqual(
      negated.suggestions.map((s) => s.name),
      ["-custom:kubernetes"],
      "supports - prefix on partial matches"
    );

    const exact = await FilterSuggestions.getSuggestions(
      "-custom:kubernetes",
      tips,
      buildContext()
    );
    assert.deepEqual(
      exact.suggestions.map((s) => s.name),
      ["-custom:kubernetes", "-custom:kubernetes,", "-custom:kubernetes+"],
      "appends delimiter continuations on exact match"
    );

    const multi = await FilterSuggestions.getSuggestions(
      "custom:kubernetes+doc",
      tips,
      buildContext()
    );
    assert.deepEqual(
      multi.suggestions.map((s) => s.name),
      ["custom:kubernetes+docker"],
      "deduplicates previous values across delimiters"
    );
  });
});
