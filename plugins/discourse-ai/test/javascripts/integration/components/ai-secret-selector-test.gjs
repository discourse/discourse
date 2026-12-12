import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import Form from "discourse/components/form";
import ModalContainer from "discourse/components/modal-container";
import loadAccessibleName from "discourse/lib/load-accessible-name";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";
import AiSecretSelector from "discourse/plugins/discourse-ai/discourse/components/ai-secret-selector";

const SECRET = ".ai-secret-selector .d-select";

module("Integration | Component | AiSecretSelector", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.enable_new_select_controls = true;
  });

  test("picks and empties the secret, and holds one it creates", async function (assert) {
    const accessibleName = await loadAccessibleName();
    pretender.post("/admin/plugins/discourse-ai/ai-secrets", () =>
      response({ ai_secret: { id: 9, name: "Lantern key" } })
    );
    const secrets = [
      { id: 1, name: "Moth key" },
      { id: 2, name: "Raven key" },
    ];
    let data = {};
    const save = (saved) => (data = saved);

    await render(
      <template>
        <Form @data={{data}} @onSubmit={{save}} as |form|>
          <form.Field @name="secret" @title="API key" @type="custom" as |field|>
            <field.Control>
              <AiSecretSelector
                @field={{field}}
                @onChange={{field.set}}
                @secrets={{secrets}}
                @value={{field.value}}
              />
            </field.Control>
          </form.Field>
        </Form>
        <ModalContainer />
      </template>
    );

    const combobox = `${SECRET} [role='combobox']`;
    assert
      .dom(combobox)
      .hasAttribute("placeholder", i18n("discourse_ai.secrets.select_secret"));
    assert.true(
      accessibleName(document.querySelector(combobox)).startsWith("API key")
    );

    await dSelect(SECRET).select(2);
    await formKit().submit();
    assert.strictEqual(data.secret, 2);

    await dSelect(SECRET).clear();
    await formKit().submit();
    assert.strictEqual(data.secret, null);

    await click(".ai-secret-selector__add-btn");
    await fillIn(
      ".ai-secret-create-modal [data-name='name'] input",
      "Lantern key"
    );
    await fillIn(
      ".ai-secret-create-modal [data-name='secret'] input",
      "sk-lantern"
    );
    await click(".ai-secret-create-modal .btn-primary");

    assert.dSelect(SECRET).hasLabel("Lantern key");
    await formKit().submit();
    assert.strictEqual(data.secret, 9);
  });
});
