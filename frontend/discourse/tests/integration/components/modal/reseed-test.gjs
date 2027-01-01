import { click, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import Reseed from "discourse/admin/components/modal/reseed";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

module("Integration | Component | Modal | Reseed", function (hooks) {
  setupRenderingTest(hooks);

  // parity: site-texts.pbc.reseed-modal
  test("replaces the texts of the ticked categories and topics", async function (assert) {
    let sent;
    pretender.get("/admin/customize/reseed", () =>
      response({
        categories: [
          { id: "general_category_id", name: "General", selected: true },
          { id: "staff_category_id", name: "Staff", selected: true },
        ],
        topics: [{ id: "guidelines_topic_id", name: "FAQ", selected: true }],
      })
    );
    pretender.post("/admin/customize/reseed", (request) => {
      sent = new URLSearchParams(request.requestBody);
      return response({});
    });

    await render(<template><ModalContainer /></template>);
    this.owner.lookup("service:modal").show(Reseed);
    await settled();

    assert
      .dom(".reseed-modal label")
      .exists({ count: 3 }, "offers every seeded category and topic");

    await click(".reseed-modal label:nth-of-type(2) input");
    await click(".reseed-modal .btn-danger");

    assert.deepEqual(
      sent.getAll("category_ids[]"),
      ["general_category_id"],
      "sends only the ticked categories"
    );
    assert.deepEqual(
      sent.getAll("topic_ids[]"),
      ["guidelines_topic_id"],
      "sends the ticked topics"
    );
    assert.dom(".reseed-modal").doesNotExist("closes after replacing");
  });

  // parity: site-texts.pbc.reseed-modal.refused
  test("stays open with an error when replacing fails", async function (assert) {
    pretender.get("/admin/customize/reseed", () =>
      response({
        categories: [{ id: "general_category_id", name: "General" }],
        topics: [],
      })
    );
    pretender.post("/admin/customize/reseed", () => response(500, {}));

    await render(<template><ModalContainer /></template>);
    this.owner.lookup("service:modal").show(Reseed);
    await settled();
    await click(".reseed-modal label input");
    await click(".reseed-modal .btn-danger");

    assert.dom(".reseed-modal .alert").hasText(i18n("generic_error"));
    assert.dom(".reseed-modal label input").isChecked();
  });
});
