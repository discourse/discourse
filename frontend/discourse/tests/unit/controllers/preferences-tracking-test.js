import { settled } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import Site from "discourse/models/site";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Unit | Controller | preferences/tracking", function (hooks) {
  setupTest(hooks);

  test("the precedence setting shows on a lazy site before the held categories load", async function (assert) {
    Site.current().set("lazy_load_categories", true);
    let answer;
    const answered = new Promise((done) => (answer = done));
    pretender.get("/categories/find", async () => {
      await answered;
      return response({
        categories: [{ id: 9980, name: "Remote watched", slug: "remote" }],
      });
    });
    const controller = this.owner.lookup("controller:preferences/tracking");
    controller.set(
      "model",
      this.owner.lookup("service:store").createRecord("user", {
        watched_category_ids: [9980],
        muted_category_ids: [],
        watched_tags: [],
        muted_tags: ["dog"],
      })
    );

    try {
      assert.true(
        controller.showMutePrecedenceSetting,
        "a watched category and a muted tag show it at once"
      );
    } finally {
      answer();
      await settled();
    }

    controller.set("model.watched_category_ids", []);
    assert.false(
      controller.showMutePrecedenceSetting,
      "it hides once no category is watched"
    );
  });
});
