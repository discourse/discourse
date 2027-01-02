import { render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import ApiKeyUrls from "discourse/admin/components/modal/api-key-urls";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | Modal | ApiKeyUrls", function (hooks) {
  setupRenderingTest(hooks);

  // parity: api-keys.pbc.scope-urls-modal
  test("lists the URLs a scope allows", async function (assert) {
    await render(<template><ModalContainer /></template>);
    this.owner.lookup("service:modal").show(ApiKeyUrls, {
      model: { urls: ["/posts (POST)", "/t/:topic_id (GET)"] },
    });
    await settled();

    assert
      .dom(".d-modal__body li code")
      .exists({ count: 2 }, "one row per URL");
    assert
      .dom(".d-modal__body li:first-child code")
      .hasText("/posts (POST)", "shows the URL as code");
  });
});
