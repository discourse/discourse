import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import SearchAdvancedOptions from "discourse/components/search-advanced-options";
import { withPluginApi } from "discourse/lib/plugin-api";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import DButton from "discourse/ui-kit/d-button";

module("Integration | Component | SearchAdvancedOptions", function (hooks) {
  setupRenderingTest(hooks);

  test("outlet connectors can update the search term", async function (assert) {
    let term;
    const onChangeSearchTerm = (value) => (term = value);

    withPluginApi((api) => {
      api.renderInOutlet(
        "advanced-search-options-below",
        <template>
          <DButton
            class="test-date"
            @action={{fn
              @outletArgs.onChangeSearchedTermField
              "time.days"
              "_updateSearchTermForPostTime"
              "2016-10-05"
            }}
          />
        </template>
      );
    });

    await render(
      <template>
        <SearchAdvancedOptions
          @expandFilters={{true}}
          @onChangeSearchTerm={{onChangeSearchTerm}}
          @searchTerm="none"
        />
      </template>
    );

    await click(".test-date");

    assert.strictEqual(term, "none before:2016-10-05");
  });
});
