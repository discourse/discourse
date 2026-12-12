import { tracked } from "@glimmer/tracking";
import { render, rerender } from "@ember/test-helpers";
import { module, test } from "qunit";
import DiscoveryTopicsList from "discourse/components/discovery-topics-list";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | DiscoveryTopicsList", function (hooks) {
  setupRenderingTest(hooks);

  test("updates the title count when the incoming count changes", async function (assert) {
    const documentTitle = this.owner.lookup("service:document-title");
    const incomingCount = tracked(3);
    documentTitle.updateContextCount(0);

    await render(
      <template>
        <DiscoveryTopicsList
          @incomingCount={{incomingCount.value}}
          @model={{null}}
        />
      </template>
    );
    assert.strictEqual(documentTitle.contextCount, 0, "keeps it on render");

    incomingCount.value = 5;
    await rerender();
    assert.strictEqual(documentTitle.contextCount, 5, "updates it on change");
  });
});
