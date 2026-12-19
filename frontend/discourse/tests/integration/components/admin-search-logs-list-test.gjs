import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminSearchLogsList from "discourse/admin/components/admin-search-logs-list";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import { i18n } from "discourse-i18n";

module("Integration | Component | AdminSearchLogsList", function (hooks) {
  setupRenderingTest(hooks);

  test("lists the terms and reports a new search type", async function (assert) {
    const logs = [{ term: "ruby", searches: 3, ctr: 50 }];
    const onChangeSearchType = (value) => assert.step(value);

    await render(
      <template>
        <AdminSearchLogsList
          @logs={{logs}}
          @onChangeSearchType={{onChangeSearchType}}
          @period="weekly"
          @searchType="all"
        />
      </template>
    );

    assert.dom(".search-logs-list .term a").hasText("ruby");
    assert.dom(".search-logs-list .admin-list-item").includesText("50%");

    await selectKit(".search-logs-filter").expand();
    await selectKit(".search-logs-filter").selectRowByValue("header");

    assert.verifySteps(["header"]);
  });

  test("says when there are no results", async function (assert) {
    await render(
      <template><AdminSearchLogsList @logs={{(array)}} /></template>
    );

    assert.dom(".search-logs-list").doesNotExist();
    assert.dom().includesText(i18n("search.no_results"));
  });
});
