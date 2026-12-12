import { tracked } from "@glimmer/tracking";
import { render, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import Credential from "discourse/plugins/discourse-workflows/admin/components/workflows/configurators/credential";

const CREDENTIALS = [
  { id: 5, name: "Weather service", credential_type: "basic_auth" },
  { id: 6, name: "Ticket office", credential_type: "bearer_token" },
];
const SELECT = ".d-select";

module("Integration | Component | Workflows | Credential", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.enable_new_select_controls = true;
  });

  test("holds the picked credential with its type", async function (assert) {
    pretender.get("/admin/plugins/discourse-workflows/credentials.json", () =>
      response({ credentials: CREDENTIALS })
    );
    const value = tracked(null);
    const types = ["basic_auth", "bearer_token"];
    const onChange = (next) => (value.value = next);

    await render(
      <template>
        <Credential
          @credentialTypes={{types}}
          @label="Sign in with"
          @onChange={{onChange}}
          @value={{value.value}}
        />
      </template>
    );

    const input = `${SELECT} [role='combobox']`;
    const label = document.querySelector(input).getAttribute("aria-labelledby");
    assert.dom(`#${label}`).hasText("Sign in with");
    assert.dom(input).hasAttribute("placeholder", "Select a credential");
    assert.dom(".btn").hasText("Set up credential");

    await dSelect(SELECT).select("6");

    assert.deepEqual(value.value, { id: "6", credential_type: "bearer_token" });
    assert.dom(".btn").doesNotExist();

    await dSelect(SELECT).clear();

    assert.strictEqual(value.value, null);
  });

  test("waits for the held credential's name", async function (assert) {
    const credentials = Promise.withResolvers();
    pretender.get(
      "/admin/plugins/discourse-workflows/credentials.json",
      () => credentials.promise
    );
    const field = { value: 5 };

    const rendered = render(
      <template><Credential @field={{field}} /></template>
    );
    await waitFor(SELECT);

    assert.dom(`${SELECT} [role='combobox']`).hasValue("");

    credentials.resolve(response({ credentials: CREDENTIALS }));
    await rendered;

    assert.dSelect(SELECT).hasLabel("Weather service");
  });
});
