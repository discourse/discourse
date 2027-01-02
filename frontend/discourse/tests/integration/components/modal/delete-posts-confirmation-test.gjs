import { click, fillIn, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import DeletePostsConfirmation from "discourse/admin/components/modal/delete-posts-confirmation";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { i18n } from "discourse-i18n";

module(
  "Integration | Component | Modal | DeletePostsConfirmation",
  function (hooks) {
    setupRenderingTest(hooks);

    // parity: users.pbc.delete-posts-confirmation
    test("deletes all posts only once the confirmation phrase is typed", async function (assert) {
      let deleted = 0;
      const user = { username: "eviltrout", post_count: 3 };
      await render(<template><ModalContainer /></template>);
      this.owner.lookup("service:modal").show(DeletePostsConfirmation, {
        model: { user, deleteAllPosts: () => deleted++ },
      });
      await settled();

      const phrase = i18n("admin.user.delete_posts.confirmation.text", {
        username: "eviltrout",
        post_count: 3,
      });

      assert
        .dom(".d-modal .btn-danger")
        .isDisabled("can't delete before typing the phrase");

      await fillIn(".d-modal__body input", "something else");
      assert
        .dom(".d-modal .btn-danger")
        .isDisabled("can't delete with the wrong phrase");

      await fillIn(".d-modal__body input", phrase);
      await click(".d-modal .btn-danger");
      assert.strictEqual(deleted, 1, "deletes the posts");
    });
  }
);
