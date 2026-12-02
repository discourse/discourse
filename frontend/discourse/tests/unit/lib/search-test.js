import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import {
  MAX_RECENT_SEARCHES,
  updateRecentSearches,
} from "discourse/lib/search";

function buildUser(owner, properties = {}) {
  return owner.factoryFor("model:user").create({
    id: 1,
    username: "john",
    ...properties,
  });
}

module("Unit | Lib | search", function (hooks) {
  setupTest(hooks);

  let clock;

  hooks.beforeEach(function () {
    clock = sinon.useFakeTimers({
      now: Date.parse("2026-08-02T12:00:00.000Z"),
      shouldAdvanceTime: false,
    });
  });

  hooks.afterEach(function () {
    clock.restore();
  });

  function termsOf(user) {
    return (user.recent_searches_detailed || []).map((entry) => entry.term);
  }

  test("stores the query as run, magic directives included", function (assert) {
    const user = buildUser(this.owner);

    updateRecentSearches(user, "consectetur order:latest");

    assert.deepEqual(
      user.recent_searches,
      ["consectetur order:latest"],
      "the whole query is the history entry"
    );
    assert.deepEqual(
      user.recent_searches_detailed,
      [{ term: "consectetur order:latest", at: "2026-08-02T12:00:00.000Z" }],
      "the detailed list records the matching entry and timestamp"
    );
  });

  test("ignores an empty or whitespace-only query", function (assert) {
    const user = buildUser(this.owner, { recent_searches: ["consectetur"] });

    updateRecentSearches(user, "");
    updateRecentSearches(user, "   ");
    updateRecentSearches(null, "consectetur");

    assert.deepEqual(
      user.recent_searches,
      ["consectetur"],
      "nothing is recorded for blank input"
    );
  });

  test("moves a repeated query to the front without duplicating it", function (assert) {
    const user = buildUser(this.owner);

    updateRecentSearches(user, "consectetur");
    updateRecentSearches(user, "tempor");
    updateRecentSearches(user, "consectetur");

    assert.deepEqual(
      user.recent_searches,
      ["consectetur", "tempor"],
      "one entry, most recent first"
    );
  });

  test("replaces the newest query when the next one extends it within the merge window", function (assert) {
    const user = buildUser(this.owner);

    updateRecentSearches(user, "cons");
    clock.tick(3000);
    updateRecentSearches(user, "consectetur");
    clock.tick(4000);
    updateRecentSearches(user, "consectetur order:latest");

    assert.deepEqual(
      user.recent_searches,
      ["consectetur order:latest"],
      "a query that grows within the sliding 5s window stays one entry"
    );
  });

  test("deduplicates when an extended query already appears earlier in history", function (assert) {
    const user = buildUser(this.owner, {
      recent_searches: ["consectetur", "consectetur order:latest", "tempor"],
      recent_searches_detailed: [
        { term: "consectetur", at: "2026-08-02T11:59:58.000Z" },
        { term: "consectetur order:latest", at: "2026-08-02T11:00:00.000Z" },
        { term: "tempor", at: "2026-08-02T10:00:00.000Z" },
      ],
    });

    updateRecentSearches(user, "consectetur order:latest");

    assert.deepEqual(
      user.recent_searches,
      ["consectetur order:latest", "tempor"],
      "replaces the newest prefix entry and removes the older duplicate"
    );
    assert.deepEqual(
      termsOf(user),
      ["consectetur order:latest", "tempor"],
      "the detailed list stays in sync without duplicates"
    );
  });

  test("keeps an extended query separately once the newest one is stale", function (assert) {
    const user = buildUser(this.owner);

    updateRecentSearches(user, "consectetur");
    clock.tick(5001);
    updateRecentSearches(user, "consectetur order:latest");

    assert.deepEqual(
      user.recent_searches,
      ["consectetur order:latest", "consectetur"],
      "both queries ran outside the 5s window, so both are kept"
    );
  });

  test("keeps sibling directives separately even within the merge window", function (assert) {
    const user = buildUser(this.owner);

    updateRecentSearches(user, "consectetur order:latest");
    clock.tick(1000);
    updateRecentSearches(user, "consectetur order:likes");

    assert.deepEqual(
      user.recent_searches,
      ["consectetur order:likes", "consectetur order:latest"],
      "non-prefix queries are kept separately, matching SearchLog.log"
    );
  });

  test("does not merge when the newest entry lacks a valid timestamp or is far in the future", function (assert) {
    const missingTimestampUser = buildUser(this.owner, {
      recent_searches: ["consectetur"],
    });
    updateRecentSearches(missingTimestampUser, "consectetur order:latest");

    assert.deepEqual(
      missingTimestampUser.recent_searches,
      ["consectetur order:latest", "consectetur"],
      "does not merge when no timestamp is available"
    );

    const invalidTimestampUser = buildUser(this.owner, {
      recent_searches: ["consectetur"],
      recent_searches_detailed: [{ term: "consectetur", at: "not-a-date" }],
    });
    updateRecentSearches(invalidTimestampUser, "consectetur order:latest");

    assert.deepEqual(
      invalidTimestampUser.recent_searches,
      ["consectetur order:latest", "consectetur"],
      "does not merge when the timestamp cannot be parsed"
    );

    const farFutureUser = buildUser(this.owner, {
      recent_searches: ["consectetur"],
      recent_searches_detailed: [
        { term: "consectetur", at: "2026-08-02T13:00:00.000Z" },
      ],
    });
    updateRecentSearches(farFutureUser, "consectetur order:latest");

    assert.deepEqual(
      farFutureUser.recent_searches,
      ["consectetur order:latest", "consectetur"],
      "does not merge when the timestamp is far ahead of the local clock"
    );
  });

  test("does not resurrect stale detailed entries when recent_searches was cleared", function (assert) {
    const user = buildUser(this.owner, {
      recent_searches: [],
      recent_searches_detailed: [
        { term: "stale", at: "2026-08-02T11:59:59.000Z" },
      ],
    });

    updateRecentSearches(user, "fresh");

    assert.deepEqual(
      user.recent_searches,
      ["fresh"],
      "cleared recent_searches takes precedence over stale detailed entries"
    );
    assert.deepEqual(
      termsOf(user),
      ["fresh"],
      "detailed list is reconciled with recent_searches"
    );
  });

  test("caps the list at the recent searches limit without evicting on merge", function (assert) {
    const user = buildUser(this.owner);

    for (let i = 1; i <= MAX_RECENT_SEARCHES + 2; i++) {
      updateRecentSearches(user, `query${i}`);
    }

    assert.strictEqual(
      user.recent_searches.length,
      MAX_RECENT_SEARCHES,
      "the terms list is capped"
    );
    assert.deepEqual(
      termsOf(user),
      user.recent_searches,
      "the detailed list holds the same terms in the same order"
    );
    assert.strictEqual(
      user.recent_searches[0],
      `query${MAX_RECENT_SEARCHES + 2}`,
      "the newest query leads"
    );

    const oldest = user.recent_searches[MAX_RECENT_SEARCHES - 1];
    updateRecentSearches(user, `query${MAX_RECENT_SEARCHES + 2} order:latest`);

    assert.strictEqual(
      user.recent_searches[MAX_RECENT_SEARCHES - 1],
      oldest,
      "extending the newest query at capacity does not evict the oldest entry"
    );
  });
});
