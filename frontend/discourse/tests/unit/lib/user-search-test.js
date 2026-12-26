import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import userSearch, {
  findUsersByUsernames,
  searchUsers,
} from "discourse/lib/user-search";
import pretender, {
  middlewareRateLimit,
  response,
} from "discourse/tests/helpers/create-pretender";
import { CANCELLED_STATUS } from "discourse/ui-kit/modifiers/d-autocomplete";

module("Unit | Utility | user-search", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    pretender.get("/u/search/users", (request) => {
      // special responder for per category search
      const categoryMatch = request.url.match(/category_id=([0-9]+)/);
      if (categoryMatch) {
        if (categoryMatch[1] === "3") {
          return response({});
        }
        return response({
          users: [
            {
              username: `category_${categoryMatch[1]}`,
              name: "category user",
              avatar_template:
                "https://avatars.discourse.org/v3/letter/t/41988e/{size}.png",
            },
          ],
        });
      }

      if (request.url.match(/no-results/)) {
        return response({ users: [] });
      }

      return response({
        users: [
          {
            username: "TeaMoe",
            name: "TeaMoe",
            avatar_template:
              "https://avatars.discourse.org/v3/letter/t/41988e/{size}.png",
          },
          {
            username: "TeamOneJ",
            name: "J Cobb",
            avatar_template:
              "https://avatars.discourse.org/v3/letter/t/3d9bf3/{size}.png",
          },
          {
            username: "kudos",
            name: "Team Blogeto.com",
            avatar_template:
              "/user_avatar/meta.discourse.org/kudos/{size}/62185_1.png",
          },
          {
            username: "RosieLinda",
            name: "Linda Teaman",
            avatar_template:
              "https://avatars.discourse.org/v3/letter/r/bc8723/{size}.png",
          },
          {
            username: "legalatom",
            name: "Team LegalAtom",
            avatar_template:
              "https://avatars.discourse.org/v3/letter/l/a9a28c/{size}.png",
          },
          {
            username: "dzsat_team",
            name: "Dz Sat Dz Sat",
            avatar_template:
              "https://avatars.discourse.org/v3/letter/d/eb9ed0/{size}.png",
          },
        ],
        groups: [
          {
            name: "bob",
            usernames: [],
          },
          {
            name: "team",
            usernames: [],
          },
        ],
      });
    });
  });

  test("it flushes cache when switching categories", async function (assert) {
    let results = await userSearch({ term: "hello", categoryId: 1 });
    assert.strictEqual(results[0].username, "category_1");
    assert.strictEqual(results.length, 1);

    // this is cached ... so let's check the cache is good
    results = await userSearch({ term: "hello", categoryId: 1 });
    assert.strictEqual(results[0].username, "category_1");
    assert.strictEqual(results.length, 1);

    results = await userSearch({ term: "hello", categoryId: 2 });
    assert.strictEqual(results[0].username, "category_2");
    assert.strictEqual(results.length, 1);
  });

  test("it keeps mention search results separate from other search contexts", async function (assert) {
    const contexts = [];
    pretender.get("/u/search/users", (request) => {
      const context = request.queryParams.search_context;
      contexts.push(context);
      return response({
        users: [{ username: context === "mention" ? "mention_user" : "user" }],
      });
    });

    let results = await userSearch({ term: "user" });
    assert.strictEqual(
      results[0].username,
      "user",
      "an ordinary search uses the default context"
    );

    results = await userSearch({ term: "user", searchContext: "mention" });
    assert.strictEqual(
      results[0].username,
      "mention_user",
      "mention searches do not reuse ordinary search results"
    );

    results = await userSearch({ term: "user", searchContext: "mention" });
    assert.strictEqual(
      results[0].username,
      "mention_user",
      "results are cached within the mention context"
    );
    assert.deepEqual(
      contexts,
      [undefined, "mention"],
      "only mention searches send the mention context"
    );
  });

  test("it searches the given url without reusing results cached for another one", async function (assert) {
    pretender.get("/custom/search", () =>
      response({ users: [{ username: "custom_user" }] })
    );

    let results = await userSearch({ term: "hello" });
    assert.strictEqual(results[0].username, "TeaMoe");

    results = await userSearch({ term: "hello", url: "/custom/search" });
    assert.deepEqual(
      results.map((r) => r.username),
      ["custom_user"]
    );
  });

  test("it returns cancel when eager completing with no results", async function (assert) {
    // Do everything twice, to check the cache works correctly

    for (let i = 0; i < 2; i++) {
      // No topic or category, will always cancel
      let result = await userSearch({ term: "" });
      assert.strictEqual(result, CANCELLED_STATUS);
    }

    for (let i = 0; i < 2; i++) {
      // Unsecured category, so has no recommendations
      let result = await userSearch({ term: "", categoryId: 3 });
      assert.strictEqual(result, CANCELLED_STATUS);
    }

    for (let i = 0; i < 2; i++) {
      // Secured category, will have 1 recommendation
      let results = await userSearch({ term: "", categoryId: 1 });
      assert.strictEqual(results[0].username, "category_1");
      assert.strictEqual(results.length, 1);
    }
  });

  test("it strips @ from the beginning", async function (assert) {
    const results = await userSearch({ term: "@Team" });

    results.forEach((result) => {
      const identifier = result.username || result.name;
      assert.false(
        identifier.startsWith("@"),
        `Result '${identifier}' should not start with @`
      );
    });
  });

  test("it skips a search depending on punctuation", async function (assert) {
    let results;
    let skippedTerms = [
      "@sam  s", // double space is not allowed
      "@sam;",
      "@sam,",
      "@sam:",
    ];

    for (let term of skippedTerms) {
      results = await userSearch({ term });
      assert.strictEqual(results.length, 0);
    }

    let allowedTerms = [
      "@sam sam", // double space is not allowed
      "@sam.sam",
      "@sam_sam",
      "@sam-sam",
      "@",
    ];

    let topicId = 100;

    for (let term of allowedTerms) {
      results = await userSearch({ term, topicId });
      assert.strictEqual(results.length, 6);
    }

    results = await userSearch({ term: "sam@sam.com", allowEmails: true });
    assert.strictEqual(results.length, 6);

    results = await userSearch({ term: "sam+test@sam.com", allowEmails: true });
    assert.strictEqual(results.length, 6);

    results = await userSearch({ term: "sam@sam.com" });
    assert.strictEqual(results.length, 0);

    results = await userSearch({
      term: "no-results@example.com",
      allowEmails: true,
    });
    assert.strictEqual(results.length, 1);
  });

  test("it uses limit option", async function (assert) {
    const results = await userSearch({ term: "te", limit: 2 });
    assert.strictEqual(results.length, 2);
  });

  test("it orders results by priority: exact username, exact group, partial username, partial group, exact name, partial name, metadata", async function (assert) {
    pretender.get("/u/search/users", (request) => {
      if (request.url.includes("term=test")) {
        return response({
          users: [
            { username: "testing", name: "Testing User" }, // partial username match
            { username: "test", name: "Test User" }, // exact username match
            { username: "user123", name: "anon", title: "tester" }, // metadata match
            { username: "player", name: "test" }, // exact name match
            { username: "gamer", name: "testing games" }, // partial name match
          ],
          groups: [
            { name: "testers", usernames: [] }, // partial group match
            { name: "test", usernames: [] }, // exact group match
            { name: "group_2", full_name: "Testers", usernames: [] }, // partial group match
            { name: "group_4", full_name: "Test", usernames: [] }, // exact group match
          ],
        });
      }
      return response({ users: [], groups: [] });
    });

    const results = await userSearch({
      term: "test",
      allowEmails: true,
      limit: 10,
    });

    // Expected order:
    // exact user username, exact group name,
    // partial user username, partial group name,
    // exact user name, partial user name
    // exact group full_name, partial group full_name
    assert.strictEqual(
      results[0].username,
      "test",
      "First: Exact user username match"
    );
    assert.strictEqual(
      results[1].name,
      "test",
      "Second: Exact group name match"
    );
    assert.strictEqual(
      results[2].username,
      "testing",
      "Third: Partial user username match"
    );
    assert.strictEqual(
      results[3].name,
      "testers",
      "Fourth: Partial group name match"
    );
    assert.strictEqual(
      results[4].username,
      "player",
      "Fifth: Exact user name match"
    );
    assert.strictEqual(
      results[5].username,
      "gamer",
      "Sixth: Partial user name match"
    );
    assert.strictEqual(
      results[6].full_name,
      "Test",
      "Seventh: Exact group full name match"
    );
    assert.strictEqual(
      results[7].full_name,
      "Testers",
      "Eighth: Partial group full name match"
    );
    assert.strictEqual(
      results[8].username,
      "user123",
      "Ninth/Last: Metadata match"
    );
  });

  test("it includes all matching groups when limit allows", async function (assert) {
    pretender.get("/u/search/users", (request) => {
      if (request.url.includes("term=dev")) {
        return response({
          users: [{ username: "developer", name: "Developer" }],
          groups: [
            { name: "devs", usernames: [] },
            { name: "development", usernames: [] },
            { name: "dev-team", usernames: [] },
          ],
        });
      }
      return response({ users: [], groups: [] });
    });

    const results = await userSearch({ term: "dev", limit: 10 });
    const groupNames = results.groups.map((g) => g.name);

    // All groups should be included since limit allows
    ["devs", "development", "dev-team"].forEach((groupName) => {
      assert.true(
        groupNames.includes(groupName),
        `Should include '${groupName}' group`
      );
    });
  });

  test("it stops searching while the advertised rate limit wait is running", async function (assert) {
    let requestCount = 0;
    pretender.get("/u/search/users", () => {
      requestCount++;
      return middlewareRateLimit(60);
    });

    let result = await userSearch({ term: "ratelimited" });
    assert.strictEqual(
      result,
      CANCELLED_STATUS,
      "the rejection is handled instead of bubbling up"
    );

    result = await userSearch({ term: "ratelimitedtoo" });
    assert.strictEqual(result, CANCELLED_STATUS);
    assert.strictEqual(
      requestCount,
      1,
      "no further request is sent before the wait is over"
    );
  });

  test("it protects cached results from mutation by consumers", async function (assert) {
    pretender.get("/u/search/users", (request) => {
      if (request.url.includes("term=test_cache")) {
        return response({
          users: [
            {
              id: 123,
              username: "test_cache_user",
              name: "Test Cache User",
              avatar_template:
                "https://avatars.discourse.org/v3/letter/t/41988e/{size}.png",
            },
          ],
          groups: [],
        });
      }
      return response({ users: [], groups: [] });
    });

    // First userSearch call - this will populate the cache
    let firstResults = await userSearch({ term: "test_cache" });
    assert.strictEqual(
      firstResults.length,
      1,
      "First call should return 1 result"
    );

    const userFromFirstCall = firstResults[0];
    assert.strictEqual(
      userFromFirstCall.username,
      "test_cache_user",
      "First call should have username"
    );
    assert.strictEqual(
      userFromFirstCall.name,
      "Test Cache User",
      "First call should have name"
    );
    assert.present(
      userFromFirstCall.avatar_template,
      "First call should have avatar_template"
    );

    const originalKeys = Object.keys(userFromFirstCall);
    // Simulate what can happen in consumers of the cache result that mutate that object
    Object.keys(userFromFirstCall).forEach((key) => {
      if (key === "id") {
        return;
      }
      delete userFromFirstCall[key];
    });

    // Verify the mutation happened
    assert.present(userFromFirstCall.id, "User object should still have id");
    assert.strictEqual(
      Object.keys(userFromFirstCall).length,
      1,
      "User object should be mutated to only have id"
    );
    ["username", "name", "avatar_template"].forEach((key) => {
      assert.blank(
        userFromFirstCall[key],
        `User object should not have ${key} after mutation`
      );
    });

    // Second userSearch call - this should return fresh objects from cache that are not mutated
    let secondResults = await userSearch({ term: "test_cache" });
    assert.strictEqual(
      secondResults.length,
      1,
      "Second call should return 1 result"
    );

    const userFromSecondCall = secondResults[0];
    assert.strictEqual(
      userFromSecondCall.username,
      "test_cache_user",
      "Second call should have username (cache should be protected from mutation)"
    );
    assert.strictEqual(
      userFromSecondCall.name,
      "Test Cache User",
      "Second call should have name (cache should be protected from mutation)"
    );
    assert.present(
      userFromSecondCall.avatar_template,
      "Second call should have avatar_template (cache should be protected from mutation)"
    );
    assert.strictEqual(
      Object.keys(userFromSecondCall).length,
      originalKeys.length,
      "Second call should have all original properties"
    );
  });

  module("searchUsers", function () {
    test("sends one request per call and types the ranked rows", async function (assert) {
      const terms = [];
      pretender.get("/u/search/users", (request) => {
        terms.push(request.queryParams.term);
        return response({
          users: [
            { username: "testing", name: "Testing User" },
            { username: "test", name: "Test User" },
          ],
          groups: [{ name: "testers", full_name: "Testers" }],
        });
      });

      await searchUsers({ term: "test", groups: "visible" });
      const rows = await searchUsers({ term: "test", groups: "visible" });

      assert.deepEqual(terms, ["test", "test"], "nothing is cached");
      assert.deepEqual(
        rows.map((row) => [row.type, row.value]),
        [
          ["user", "test"],
          ["user", "testing"],
          ["group", "testers"],
        ],
        "rows keep the autocomplete ranking"
      );
      assert.strictEqual(rows[2].full_name, "Testers");
    });

    test("searches without a leading @", async function (assert) {
      const terms = [];
      pretender.get("/u/search/users", (request) => {
        terms.push(request.queryParams.term);
        return response({ users: [] });
      });

      await searchUsers({ term: "@sam" });

      assert.deepEqual(terms, ["sam"]);
    });

    test("answers a promise of no rows without a request for a skipped term", async function (assert) {
      let requests = 0;
      pretender.get("/u/search/users", () => {
        requests++;
        return response({ users: [{ username: "sam" }] });
      });

      for (const term of ["sam;", "", "sam@example.com"]) {
        const answer = searchUsers({ term });
        assert.strictEqual(
          typeof answer.then,
          "function",
          `"${term}" answers a promise`
        );
        assert.deepEqual(await answer, [], `"${term}" has no rows`);
      }
      assert.strictEqual(requests, 0);
    });

    test("lists an empty query when a topic or category scopes it", async function (assert) {
      const rows = await searchUsers({ term: "", categoryId: 1 });

      assert.deepEqual(
        rows.map((row) => row.value),
        ["category_1"]
      );
    });

    test("lists recent users for an empty query when asked, and only then", async function (assert) {
      const sent = [];
      pretender.get("/u/search/users", (request) => {
        sent.push([
          request.queryParams.term,
          request.queryParams.last_seen_users,
        ]);
        return response({ users: [{ username: "sam" }] });
      });

      const rows = await searchUsers({ term: "", recent: true });
      await searchUsers({ term: "sam", recent: true });
      await searchUsers({ term: "", recent: true, includeStaged: true });

      assert.deepEqual(
        rows.map((row) => row.value),
        ["sam"]
      );
      assert.deepEqual(
        sent,
        [
          ["", "true"],
          ["sam", undefined],
        ],
        "the server has no recent users to mix with staged ones"
      );
    });

    test("excludes names in any case and still fills the limit", async function (assert) {
      pretender.get("/u/search/users", () =>
        response({
          users: ["Sam", "sa1", "sa2", "sa3", "sa4", "sa5", "sa6"].map(
            (username) => ({ username })
          ),
          groups: [{ name: "Sales" }],
        })
      );

      const rows = await searchUsers({
        term: "sa",
        groups: "visible",
        exclude: ["sam", "SALES"],
      });

      assert.deepEqual(
        rows.map((row) => row.value),
        ["sa1", "sa2", "sa3", "sa4", "sa5", "sa6"]
      );
    });

    test("offers a typed email only when emails are on", async function (assert) {
      pretender.get("/u/search/users", () => response({ users: [] }));

      const rows = await searchUsers({ term: "sam@example.com", emails: true });

      assert.deepEqual(rows, [
        { type: "email", value: "sam@example.com", email: "sam@example.com" },
      ]);
    });

    test("asks for groups in the given scope only", async function (assert) {
      const sent = [];
      pretender.get("/u/search/users", (request) => {
        sent.push(
          Object.keys(request.queryParams)
            .filter((key) => key.startsWith("include_"))
            .map((key) => `${key}=${request.queryParams[key]}`)
        );
        return response({ users: [] });
      });

      await searchUsers({ term: "sam" });
      await searchUsers({ term: "sam", groups: "visible" });
      await searchUsers({ term: "sam", groups: "mentionable" });
      await searchUsers({ term: "sam", groups: "messageable" });
      await searchUsers({ term: "sam", includeStaged: true });

      assert.deepEqual(sent, [
        [],
        ["include_groups=true"],
        ["include_mentionable_groups=true"],
        ["include_messageable_groups=true"],
        ["include_staged_users=true"],
      ]);
    });

    test("sends only the search options that are set", async function (assert) {
      let params;
      pretender.get("/u/search/users", (request) => {
        params = request.queryParams;
        return response({ users: [] });
      });

      await searchUsers({
        term: "sam",
        topicId: 7,
        searchOptions: { canReview: true, assignableGroups: undefined },
      });

      assert.deepEqual(params, {
        term: "sam",
        topic_id: "7",
        limit: "6",
        can_review: "true",
      });
    });

    test("searches a given loader instead of the user search, ranked and excluded", async function (assert) {
      let requests = 0;
      pretender.get("/u/search/users", () => {
        requests++;
        return response({ users: [] });
      });
      const terms = [];
      const load = async (term) => {
        terms.push(term);
        return {
          users: [
            { id: 7, username: "testing", name: "Testing User" },
            { id: 8, username: "test", name: "Test User" },
            { id: 9, username: "tested", name: "Tested" },
          ],
          groups: [
            {
              id: 41,
              name: "testers",
              full_name: "Testers",
              automatic: false,
              disabled: true,
              disabledReason: "Not allowed",
            },
          ],
        };
      };

      const rows = await searchUsers({
        term: "@test",
        groups: "visible",
        exclude: ["TESTED"],
        load,
      });

      assert.strictEqual(requests, 0, "the user search is not asked");
      assert.deepEqual(terms, ["test"], "the loader gets the cleaned term");
      assert.deepEqual(
        rows.map((row) => [row.type, row.value]),
        [
          ["user", "test"],
          ["user", "testing"],
          ["group", "testers"],
        ],
        "its rows are excluded and ranked like the user search's"
      );
      assert.deepEqual(
        [rows[0].id, rows[2].id, rows[2].disabled, rows[2].disabledReason],
        [8, 41, true, "Not allowed"],
        "the loader's own fields reach the rows"
      );
    });

    test("asks a given loader for an empty term, but not for a skipped one", async function (assert) {
      const terms = [];
      const load = (term) => {
        terms.push(term);
        return { groups: [{ id: 3, name: "staff" }] };
      };

      const empty = await searchUsers({ term: "", groups: "visible", load });
      const skipped = await searchUsers({ term: "sam;", load });

      assert.deepEqual(
        empty.map((row) => row.value),
        ["staff"],
        "the loader answers the empty query"
      );
      assert.deepEqual(skipped, [], "a term the search skips stays skipped");
      assert.deepEqual(terms, [""]);
    });

    test("lists every row a given loader answers unless a limit is passed", async function (assert) {
      const names = ["g1", "g2", "g3", "g4", "g5", "g6", "g7", "g8"];
      const load = () => ({ groups: names.map((name) => ({ name })) });

      const all = await searchUsers({ term: "", groups: "visible", load });
      const limited = await searchUsers({
        term: "",
        groups: "visible",
        load,
        limit: 3,
      });

      assert.deepEqual(
        all.map((row) => row.value),
        names,
        "the source decides how many"
      );
      assert.deepEqual(
        limited.map((row) => row.value),
        ["g1", "g2", "g3"]
      );
    });

    test("searches a given loader while the user search's rate limit wait runs", async function (assert) {
      pretender.get("/u/search/users", () => middlewareRateLimit(60));
      await assert.rejects(searchUsers({ term: "ratelimited" }));

      const rows = await searchUsers({
        term: "sam",
        load: () => ({ users: [{ username: "sam" }] }),
      });

      assert.deepEqual(
        rows.map((row) => row.value),
        ["sam"],
        "the wait belongs to the user search's endpoint"
      );
    });

    test("rejects while the advertised rate limit wait is running", async function (assert) {
      let requests = 0;
      pretender.get("/u/search/users", () => {
        requests++;
        return middlewareRateLimit(60);
      });

      await assert.rejects(searchUsers({ term: "ratelimited" }));
      await assert.rejects(searchUsers({ term: "ratelimitedtoo" }));
      assert.strictEqual(requests, 1, "the wait holds the second request");

      let result = await userSearch({ term: "ratelimitedthree" });
      assert.strictEqual(
        result,
        CANCELLED_STATUS,
        "autocomplete waits for the same window"
      );
      assert.strictEqual(requests, 1);
    });
  });

  module("findUsersByUsernames", function () {
    test("looks held names up in one request, keyed by the asked spelling", async function (assert) {
      const sent = [];
      pretender.get("/u/search/users", (request) => {
        sent.push(request.queryParams);
        return response({
          users: [
            { username: "Sam", name: "Sam Saffron" },
            { username: "bob" },
          ],
          groups: [{ name: "Team" }, { name: "Sam" }],
        });
      });

      const rows = await findUsersByUsernames(
        ["SAM", "bob", "team", "ghost", "x@example.com"],
        { groups: "messageable" }
      );

      assert.deepEqual(sent, [
        {
          usernames: "SAM,bob,team,ghost",
          include_messageable_groups: "true",
        },
      ]);
      assert.deepEqual(
        rows.map((row) => [row.type, row.value]),
        [
          ["user", "SAM"],
          ["user", "bob"],
          ["group", "team"],
        ],
        "a username wins over a group of the same name, and unknown names are left out"
      );
      assert.strictEqual(rows[0].username, "Sam");
      assert.strictEqual(rows[0].name, "Sam Saffron");
    });

    test("leaves groups out unless asked and makes no request for emails alone", async function (assert) {
      const sent = [];
      pretender.get("/u/search/users", (request) => {
        sent.push(request.queryParams);
        return response({ users: [], groups: [{ name: "team" }] });
      });

      assert.deepEqual(await findUsersByUsernames(["team"]), []);
      assert.deepEqual(await findUsersByUsernames(["x@example.com"]), []);
      assert.deepEqual(sent, [{ usernames: "team" }]);
    });

    test("resolves more names than one request holds", async function (assert) {
      const sizes = [];
      pretender.get("/u/search/users", (request) => {
        const usernames = request.queryParams.usernames.split(",");
        sizes.push(usernames.length);
        return response({ users: usernames.map((username) => ({ username })) });
      });

      const names = Array.from({ length: 51 }, (_, i) => `user${i}`);
      const rows = await findUsersByUsernames(names);

      assert.deepEqual(sizes, [50, 1]);
      assert.deepEqual(
        rows.map((row) => row.value),
        names
      );
    });

    test("ignores the search rate limit wait", async function (assert) {
      pretender.get("/u/search/users", (request) =>
        request.queryParams.usernames
          ? response({ users: [{ username: "sam" }] })
          : middlewareRateLimit(60)
      );

      await assert.rejects(searchUsers({ term: "ratelimited" }));
      const rows = await findUsersByUsernames(["sam"]);

      assert.deepEqual(
        rows.map((row) => row.value),
        ["sam"]
      );
    });
  });
});
