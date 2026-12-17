import { click, render } from "@ember/test-helpers";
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

  test("shows today's badges page and edits groupings", async function (assert) {
    pretender.get("/admin/badges.json", () =>
      response(cloneJSON(fixturesByUrl["/admin/badges.json"]))
    );
    this.owner.lookup("service:modal").show = () => assert.step("groupings");

    await render(<template><AdminFeatureBadges /></template>);
    assert.dom(".admin-badge-list-item").exists();
    assert.dom(".new-badge").exists();

    await click(".edit-groupings-btn");
    assert.verifySteps(["groupings"]);
  });
});
