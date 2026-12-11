import { getOwner } from "@ember/owner";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import topicTitleToken from "discourse/lib/topic-title-token";

module("Unit | Lib | topic-title-token", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings = getOwner(this).lookup("service:site-settings");
    this.siteSettings.topic_page_title_includes_category = true;
    this.site = getOwner(this).lookup("service:site");
    this.site.set("uncategorized_category_default_name", "Nicht kategorisiert");
    this.store = getOwner(this).lookup("service:store");
  });

  function token(context, categoryName) {
    const category = context.site.categories.find(
      (c) => c.id === context.site.uncategorized_category_id
    );
    category.set("name", categoryName);
    const topic = context.store.createRecord("topic", {
      id: 1,
      title: "Time for business",
      category_id: category.id,
    });
    return topicTitleToken(topic, context.siteSettings);
  }

  test("leaves out Uncategorized with its default name", function (assert) {
    assert.strictEqual(token(this, "Uncategorized"), "Time for business");
    assert.strictEqual(token(this, "Nicht kategorisiert"), "Time for business");
  });

  test("keeps a renamed Uncategorized category", function (assert) {
    assert.deepEqual(token(this, "General"), ["Time for business", "General"]);
  });
});
