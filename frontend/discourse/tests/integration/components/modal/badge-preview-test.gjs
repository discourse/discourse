import { render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import BadgePreview from "discourse/admin/components/modal/badge-preview";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | Modal | BadgePreview", function (hooks) {
  setupRenderingTest(hooks);

  async function openModal(owner, badge) {
    await render(<template><ModalContainer /></template>);
    owner.lookup("service:modal").show(BadgePreview, { model: { badge } });
    await settled();
  }

  // parity: badges.pbc.preview-modal.grants
  test("shows the grant count and a sample of the grants", async function (assert) {
    await openModal(this.owner, {
      grant_count: 2,
      sample: [
        { username: "alice", post_id: 12, title: "First post" },
        { username: "bob" },
      ],
    });

    assert
      .dom(".badge-query-preview .grant-count")
      .includesText("2", "shows how many would be granted");
    assert
      .dom(".badge-query-preview li")
      .exists({ count: 2 }, "lists the sample grants");
    assert
      .dom(".badge-query-preview li a[href='/p/12']")
      .exists("links the post a grant came from");
    assert
      .dom(".badge-query-preview .count-warning")
      .doesNotExist("no warning when the sample matches the count");
  });

  // parity: badges.pbc.preview-modal.warnings
  test("warns about a sample that doesn't match and shows SQL errors", async function (assert) {
    await openModal(this.owner, {
      grant_count: 3,
      sample: [{ username: "alice" }],
    });
    assert
      .dom(".badge-query-preview .count-warning")
      .exists("warns when the sample doesn't match the grant count");

    await openModal(this.owner, { errors: "syntax error at or near SELEC" });
    assert
      .dom(".badge-query-preview .badge-errors")
      .hasText("syntax error at or near SELEC", "shows the SQL error");
    assert
      .dom(".badge-query-preview .grant-count")
      .doesNotExist("no grant count for a failing query");
  });
});
