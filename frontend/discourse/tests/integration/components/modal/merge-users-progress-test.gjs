import { render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import MergeUsersProgress from "discourse/admin/components/modal/merge-users-progress";
import ModalContainer from "discourse/components/modal-container";
import DiscourseURL from "discourse/lib/url";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { publishToMessageBus } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

module(
  "Integration | Component | Modal | MergeUsersProgress",
  function (hooks) {
    setupRenderingTest(hooks);

    // parity: users.pbc.merge-progress
    test("shows the merge progress and opens the merged user when done", async function (assert) {
      const redirect = sinon.stub(DiscourseURL, "redirectTo");
      await render(<template><ModalContainer /></template>);
      this.owner.lookup("service:modal").show(MergeUsersProgress);
      await settled();

      assert
        .dom(".d-modal__body")
        .hasText(i18n("admin.user.merging_user"), "starts with a waiting note");

      await publishToMessageBus("/merge_user", { message: "Moving posts…" });
      assert
        .dom(".d-modal__body")
        .hasText("Moving posts…", "shows each progress message");

      await publishToMessageBus("/merge_user", { failed: true });
      assert
        .dom(".d-modal__body")
        .hasText(i18n("admin.user.merge_failed"), "reports a failed merge");

      await publishToMessageBus("/merge_user", {
        merged: true,
        user: { id: 5, username: "target" },
      });
      assert.true(
        redirect.calledWith("/admin/users/5/target"),
        "opens the user the account was merged into"
      );
    });
  }
);
