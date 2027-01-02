import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminRobotsTxtForm from "discourse/admin/components/admin-robots-txt-form";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminRobotsTxtForm", function (hooks) {
  setupRenderingTest(hooks);

  test("saves and resets the override", async function (assert) {
    const model = { robots_txt: "User-agent: *", overridden: false };
    pretender.put("/admin/customize/robots.json", ({ requestBody }) => {
      assert.step(decodeURIComponent(requestBody));
      return response({ robots_txt: "Disallow: /", overridden: true });
    });
    pretender.delete("/admin/customize/robots.json", () => {
      assert.step("reset");
      return response({ robots_txt: "User-agent: *", overridden: false });
    });

    await render(<template><AdminRobotsTxtForm @model={{model}} /></template>);
    assert.dom(".save-changes").isDisabled();
    assert.dom(".overridden").doesNotExist();

    await fillIn(".robots-txt-input", "Disallow: /");
    await click(".save-changes");
    assert.dom(".overridden").exists();

    await click(".robots-txt-edit .btn-default");
    assert.dom(".robots-txt-input").hasValue("User-agent: *");
    assert.dom(".overridden").doesNotExist();
    assert.verifySteps(["robots_txt=Disallow:+/", "reset"]);
  });

  test("keeps the edit when saving fails", async function (assert) {
    const model = { robots_txt: "User-agent: *", overridden: false };
    pretender.put("/admin/customize/robots.json", () =>
      response(422, { errors: ["nope"] })
    );

    await render(
      <template>
        <AdminRobotsTxtForm @model={{model}} />
        <DialogHolder />
      </template>
    );
    await fillIn(".robots-txt-input", "Disallow: /");
    await click(".save-changes");

    assert.dom(".robots-txt-input").hasValue("Disallow: /");
    assert.dom(".save-changes").isEnabled();
    assert.dom(".dialog-body").includesText("nope");
  });
});
