import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import topicTitleToken from "discourse/lib/topic-title-token";
import Category from "discourse/models/category";

module("Unit | Lib | topic-title-token", function (hooks) {
  setupTest(hooks);

  test("only includes Uncategorized in the title when renamed", function (assert) {
    const site = this.owner.lookup("service:site");
    site.set("uncategorized_category_default_name", "Nicht kategorisiert");
    const category = Category.findUncategorized();
    const topic = this.owner.lookup("service:store").createRecord("topic", {
      title: "Time for business",
      category_id: category.id,
    });
    const settings = { topic_page_title_includes_category: true };

    for (const name of ["Uncategorized", "Nicht kategorisiert"]) {
      category.set("name", name);
      assert.strictEqual(
        topicTitleToken(topic, settings),
        topic.title,
        `omits ${name}`
      );
    }

    category.set("name", "General");
    assert.deepEqual(
      topicTitleToken(topic, settings),
      [topic.title, "General"],
      "keeps the custom name"
    );
  });
});
