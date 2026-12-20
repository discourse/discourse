import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureEmailAppearance from "discourse/admin/components/admin-feature-email-appearance";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module(
  "Integration | Component | AdminFeatureEmailAppearance",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      pretender.get("/admin/customize/email_style", () =>
        response({
          email_style: {
            id: "email-style",
            html: "<div>%{email_content}</div>",
            css: "h1 { color: red; }",
            default_html: "<div>%{email_content}</div>",
            default_css: "",
          },
        })
      );
    });

    test("HTML and CSS are sub-views in the tab's URL", async function (assert) {
      const changes = [];
      const onChange = (params) => changes.push(params);
      const queryParams = { field: "css" };

      await render(
        <template>
          <AdminFeatureEmailAppearance
            @onChangeQueryParams={{onChange}}
            @queryParams={{queryParams}}
          />
        </template>
      );

      assert
        .dom(".admin-email-appearance__fields input[value='css']")
        .isChecked("the field comes from the URL");
      assert.dom(".admin-footer .btn-primary").isDisabled("nothing to save");

      await click(".admin-email-appearance__fields input[value='html']");

      assert.deepEqual(changes, [{ field: null }], "HTML stays out of the URL");
    });
  }
);
