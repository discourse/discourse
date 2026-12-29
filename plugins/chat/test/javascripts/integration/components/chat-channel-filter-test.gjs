import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import ChatChannelFilter from "discourse/plugins/chat/discourse/components/chat-channel-filter";
import ChatChannelFilterState from "discourse/plugins/chat/discourse/lib/chat-channel-filter-state";

module("Integration | Component | ChatChannelFilter", function (hooks) {
  setupRenderingTest(hooks);

  test("Clear resets the result counter and navigation", async function (assert) {
    const filter = new ChatChannelFilterState(this.owner, { id: 42 });
    pretender.get("/chat/api/search", () =>
      response({ messages: [{ id: 2 }, { id: 1 }] })
    );

    await render(<template><ChatChannelFilter @filter={{filter}} /></template>);

    const input = ".chat-channel__filter-bar input";
    await fillIn(input, "matching query");
    filter.previous();
    assert.strictEqual(filter.position, 2, "the second result is selected");
    assert.strictEqual(
      filter.currentResult.id,
      1,
      "the second result is the channel target"
    );

    await click(".chat-channel__filter-bar .filter-input-clear-btn");

    assert.dom(input).hasValue("", "the query is cleared");
    assert.strictEqual(filter.results, null, "the results are cleared");

    await fillIn(input, "another query");
    assert.strictEqual(filter.position, 1, "a new query starts at result one");
  });
});
