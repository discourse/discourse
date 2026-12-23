import { getOwner } from "@ember/owner";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { explorePages } from "discourse/admin/lib/admin-ia-explore";
import { featurePath } from "discourse/admin/lib/admin-ia-feature-route";

const SUNDAY = Date.UTC(2026, 11, 20);
const HOUR = 60 * 60 * 1000;
const WEEK = 7 * 24 * HOUR;

module("Unit | Lib | admin IA explore", function (hooks) {
  setupTest(hooks);

  const ids = (context, { now = SUNDAY, urls = [], user } = {}) =>
    explorePages({
      user: user ?? { admin: true, staff: true },
      visits: urls.map((url) => ({ url, title: url, at: Date.now() })),
      router: getOwner(context).lookup("service:router"),
      now,
    }).map(({ id }) => id);

  test("has each feature with a card once, whatever its state", function (assert) {
    const all = ids(this);

    assert.true(
      ["badges", "social-login", "webhooks"].every((id) => all.includes(id))
    );
    assert.strictEqual(new Set(all).size, all.length);
    assert.false(all.includes("updates"), "Home has a card for it");
  });

  test("holds its order from Sunday to Saturday", function (assert) {
    const week = ids(this);
    const next = ids(this, { now: SUNDAY + WEEK });

    assert.deepEqual(ids(this, { now: SUNDAY + WEEK - HOUR }), week);
    assert.notDeepEqual(next, week);
    assert.deepEqual(next.toSorted(), week.toSorted());
  });

  test("gives every feature a turn on Home", function (assert) {
    const seen = new Set();
    for (let week = 0; week < 200; week++) {
      ids(this, { now: SUNDAY + week * WEEK })
        .slice(0, 3)
        .forEach((id) => seen.add(id));
    }
    assert.true(seen.size > ids(this).length * 0.95);
  });

  test("leaves out only what's in Home's Recent", function (assert) {
    const week = ids(this);

    assert.deepEqual(
      ids(this, {
        urls: [
          featurePath("badges", "settings"),
          "/admin/reports?filter=a",
          `${featurePath("users", "all-users")}/1/sam`,
        ],
      }),
      week.filter((id) => !["badges", "reports", "users"].includes(id)),
      "the others stay where they are"
    );
  });

  test("moderators get only features they can open", function (assert) {
    const all = ids(this, { user: { moderator: true, staff: true } });

    assert.true(all.includes("users"));
    assert.false(all.includes("webhooks"));
  });
});
