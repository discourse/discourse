import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureModeratorBadge from "discourse/admin/components/admin-feature-moderator-badge";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module(
  "Integration | Component | AdminFeatureModeratorBadge",
  function (hooks) {
    setupRenderingTest(hooks);

    const renderFor = (owner, user, item) => {
      owner.lookup("service:current-user").setProperties(user);
      return render(
        <template><AdminFeatureModeratorBadge @item={{item}} /></template>
      );
    };

    test("tells admins a feature is open to moderators", async function (assert) {
      await renderFor(this.owner, { admin: true }, { moderator: true });
      assert.dom(".admin-feature-card__badge.--moderator").exists();
    });

    test("stays out of the way otherwise", async function (assert) {
      await renderFor(this.owner, { admin: true }, { moderator: false });
      assert
        .dom(".admin-feature-card__badge")
        .doesNotExist("admin-only feature");

      await renderFor(
        this.owner,
        { admin: false, moderator: true },
        { moderator: true }
      );
      assert
        .dom(".admin-feature-card__badge")
        .doesNotExist("moderators know already");
    });
  }
);
