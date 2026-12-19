import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureModeratorBadge from "discourse/admin/components/admin-feature-moderator-badge";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { i18n } from "discourse-i18n";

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
      assert
        .dom(".admin-feature-moderator-badge")
        .hasAttribute("aria-hidden", "true");
      assert
        .dom(".sr-only")
        .hasText(i18n("admin.new_navigation.card.moderator_title"));
    });

    test("stays out of the way otherwise", async function (assert) {
      await renderFor(this.owner, { admin: true }, { moderator: false });
      assert
        .dom(".admin-feature-moderator-badge")
        .doesNotExist("admin-only feature");

      await renderFor(
        this.owner,
        { admin: false, moderator: true },
        { moderator: true }
      );
      assert
        .dom(".admin-feature-moderator-badge")
        .doesNotExist("moderators know already");
    });
  }
);
