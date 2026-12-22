import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureEmailAppearance from "discourse/admin/components/admin-feature-email-appearance";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { fillInCodeEditor } from "discourse/tests/helpers/code-editor-helper";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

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

    // parity: email.appearance.save
    test("saving sends the edited CSS", async function (assert) {
      pretender.put("/admin/customize/email_style", ({ requestBody }) => {
        assert.step(requestBody.includes("green") ? "saved" : "wrong");
        return response({ email_style: {} });
      });
      const noop = () => {};
      const queryParams = { field: "css" };
      await render(
        <template>
          <AdminFeatureEmailAppearance
            @onChangeQueryParams={{noop}}
            @queryParams={{queryParams}}
          />
        </template>
      );
      await fillInCodeEditor(".code-editor", "body { color: green; }");
      await click(".admin-footer .btn-primary");

      assert.verifySteps(["saved"]);
      assert.dom(".admin-footer .btn-primary").isDisabled();
    });

    // parity: email.appearance.save.refused
    test("a refused style says why and keeps the text", async function (assert) {
      pretender.put("/admin/customize/email_style", () =>
        response(422, { errors: ["%{email_content} is missing"] })
      );
      const noop = () => {};
      const queryParams = { field: "css" };
      await render(
        <template>
          <DialogHolder />
          <AdminFeatureEmailAppearance
            @onChangeQueryParams={{noop}}
            @queryParams={{queryParams}}
          />
        </template>
      );
      await fillInCodeEditor(".code-editor", "body { color: green; }");
      await click(".admin-footer .btn-primary");

      assert.dom(".dialog-body").hasText(
        i18n("admin.customize.email_style.save_error_with_reason", {
          error: "%{email_content} is missing",
        })
      );
      assert.dom(".code-editor").includesText("color: green");
    });
  }
);
