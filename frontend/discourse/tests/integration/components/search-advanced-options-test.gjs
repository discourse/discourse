import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import SearchAdvancedOptions from "discourse/components/search-advanced-options";
import { withSilencedDeprecationsAsync } from "discourse/lib/deprecated";
import { withPluginApi } from "discourse/lib/plugin-api";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import DButton from "discourse/ui-kit/d-button";

module("Integration | Component | SearchAdvancedOptions", function (hooks) {
  setupRenderingTest(hooks);

  test("outlet connectors can update the search term", async function (assert) {
    const onChangeSearchTerm = (value) => assert.step(value);

    withPluginApi((api) => {
      api.renderInOutlet(
        "advanced-search-options-below",
        <template>
          <DButton
            class="test-close"
            @action={{fn @onChangeSearchTerm "none status:closed"}}
          />
        </template>
      );
    });

    await render(
      <template>
        <SearchAdvancedOptions
          @expandFilters={{true}}
          @onChangeSearchTerm={{onChangeSearchTerm}}
          @searchTerm="none status:open"
        />
      </template>
    );

    await click(".test-close");

    assert.verifySteps(["none status:closed"]);
  });

  test("the deprecated onChangeSearchedTermField still updates the search term", async function (assert) {
    const onChangeSearchTerm = (value) => assert.step(value);

    withPluginApi((api) => {
      api.renderInOutlet(
        "advanced-search-options-below",
        <template>
          <DButton
            class="test-date"
            @action={{fn
              @onChangeSearchedTermField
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

    await withSilencedDeprecationsAsync(
      "discourse.search-advanced-options.on-change-searched-term-field",
      () => click(".test-date")
    );

    assert.verifySteps(["none before:2016-10-05"]);
  });
});
