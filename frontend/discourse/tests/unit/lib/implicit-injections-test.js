import {
  createTag,
  CURRENT_TAG,
  dirtyTag,
  track,
  validateTag,
  valueForTag,
} from "@glimmer/validator";
import { getOwner } from "@ember/owner";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";

module("Unit | Lib | implicit-injections", function (hooks) {
  setupTest(hooks);

  test("validating an injected property does not advance the global revision", function (assert) {
    const store = getOwner(this).lookup("service:store");
    const first = store.createRecord("category", { id: 101, name: "First" });
    const second = store.createRecord("category", { id: 102, name: "Second" });

    const tag = track(() => [first.site, second.site]);
    const snapshot = valueForTag(tag);

    dirtyTag(createTag());
    const revision = valueForTag(CURRENT_TAG);

    assert.true(validateTag(tag, snapshot), "the injection is still valid");
    assert.strictEqual(
      valueForTag(CURRENT_TAG),
      revision,
      "validation does not bump the global revision"
    );
  });

  test("overriding an injected property invalidates its readers", function (assert) {
    const store = getOwner(this).lookup("service:store");
    const topic = store.createRecord("topic", { id: 1234 });
    const replacement = {};

    const tag = track(() => topic.store);
    const snapshot = valueForTag(tag);

    topic.set("store", replacement);

    assert.false(validateTag(tag, snapshot), "readers are invalidated");
    assert.strictEqual(topic.store, replacement, "the override is returned");
  });
});
