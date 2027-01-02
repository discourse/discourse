import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureBadges from "discourse/admin/components/admin-feature-badges";
import { cloneJSON } from "discourse/lib/object";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  fixturesByUrl,
  response,
} from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminFeatureBadges", function (hooks) {
  setupRenderingTest(hooks);

  test("shows the badges by grouping", async function (assert) {
    pretender.get("/admin/badges.json", () =>
      response({
        ...cloneJSON(fixturesByUrl["/admin/badges.json"]),
        badge_groupings: [{ id: 5, name: "Other", system: true }],
      })
    );

    await render(<template><AdminFeatureBadges /></template>);
    assert
      .dom(".admin-badge-groupings__grouping .admin-badge-groupings__badge")
      .exists({ count: 3 });
    assert.dom(".award-badge").exists();
  });

  test("says so when the badges can't load", async function (assert) {
    pretender.get("/admin/badges.json", () => response(500, {}));
    await render(<template><AdminFeatureBadges /></template>);

    assert.dom(".admin-load-error").exists();
  });
});
