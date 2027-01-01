import EmberObject from "@ember/object";
import { render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import DeleteUserPostsProgress from "discourse/admin/components/modal/delete-user-posts-progress";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module(
  "Integration | Component | Modal | DeleteUserPostsProgress",
  function (hooks) {
    setupRenderingTest(hooks);

    // parity: users.pbc.delete-posts-progress
    test("keeps deleting batches until no posts are left, then closes", async function (assert) {
      const batches = [2, 1];
      const user = EmberObject.create({
        id: 1,
        username: "eviltrout",
        post_count: 3,
        deleteAllPosts: async () => ({ posts_deleted: batches.shift() }),
      });

      await render(<template><ModalContainer /></template>);
      this.owner.lookup("service:modal").show(DeleteUserPostsProgress, {
        model: {
          user,
          updateUserPostCount: (count) => user.set("post_count", count),
        },
      });
      await settled();

      assert.deepEqual(batches, [], "asks for every batch");
      assert.strictEqual(user.post_count, 0, "counts the posts down to zero");
      assert
        .dom(".admin-delete-user-posts-progress-modal")
        .doesNotExist("closes once every post is deleted");
    });
  }
);
