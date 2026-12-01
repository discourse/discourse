import { render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import AiSearchResultsNotice from "discourse/plugins/discourse-ai/discourse/connectors/full-page-search-before-results/ai-search-results-notice";
import AiQuickSearchNotice from "discourse/plugins/discourse-ai/discourse/connectors/search-menu-results-type-top/ai-quick-search-notice";

module("Integration | Connector | AI search notices", function (hooks) {
  setupRenderingTest(hooks);

  test("AiSearchResultsNotice follows the AI results events", async function (assert) {
    const appEvents = this.owner.lookup("service:app-events");
    await render(<template><AiSearchResultsNotice /></template>);

    appEvents.trigger("full-page-search:ai-results-toggled", {
      enabled: true,
      autoEnabled: true,
    });
    await settled();
    assert.dom(".ai-search-results-notice").exists("shows the notice");

    appEvents.trigger("full-page-search:trigger-search");
    await settled();
    assert.dom(".ai-search-results-notice").doesNotExist("hides it again");
  });

  test("AiQuickSearchNotice follows the quick search state", async function (assert) {
    const appEvents = this.owner.lookup("service:app-events");
    await render(<template><AiQuickSearchNotice /></template>);

    appEvents.trigger("ai-quick-search:state-changed", { searching: true });
    await settled();
    assert.dom(".ai-quick-search-notice .spinner").exists("shows a spinner");
  });
});
