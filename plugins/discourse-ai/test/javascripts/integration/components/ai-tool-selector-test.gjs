import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import Form from "discourse/components/form";
import loadAccessibleName from "discourse/lib/load-accessible-name";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import formKit from "discourse/tests/helpers/form-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import AiToolSelector from "discourse/plugins/discourse-ai/discourse/components/ai-tool-selector";

const TOOLS = ".d-select";
const CONTENT = [
  { id: "Search", name: "Search" },
  { id: "Read", name: "Read" },
  { id: "Time", name: "Time" },
];

module("Integration | Component | AiToolSelector", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.enable_new_select_controls = true;
  });

  test("holds several tools", async function (assert) {
    const accessibleName = await loadAccessibleName();
    let data = { tools: ["Search"] };
    const save = (saved) => (data = saved);

    await render(
      <template>
        <Form @data={{data}} @onSubmit={{save}} as |form|>
          <form.Field @name="tools" @title="Tools" @type="custom" as |field|>
            <field.Control>
              <AiToolSelector
                @content={{CONTENT}}
                @field={{field}}
                @onChange={{field.set}}
                @value={{field.value}}
              />
            </field.Control>
          </form.Field>
        </Form>
      </template>
    );

    assert.true(
      accessibleName(
        document.querySelector(`${TOOLS} [role='combobox']`)
      ).startsWith("Tools")
    );

    await dSelect(TOOLS).select("Time");
    await dSelect(TOOLS).remove("Search");
    await dSelect(TOOLS).close();
    await formKit().submit();

    assert.deepEqual(data.tools, ["Time"]);
  });

  test("the caller names a held tool the site doesn't offer", async function (assert) {
    const data = { tools: ["Search", "Google"] };
    const byId = (id) => ({ id, name: id });

    await render(
      <template>
        <Form @data={{data}} as |form|>
          <form.Field @name="tools" @title="Tools" @type="custom" as |field|>
            <field.Control>
              <AiToolSelector
                @content={{CONTENT}}
                @createUnresolvedRecord={{byId}}
                @field={{field}}
                @onChange={{field.set}}
                @value={{field.value}}
              />
            </field.Control>
          </form.Field>
        </Form>
      </template>
    );

    assert
      .dom(`${TOOLS} [data-value='Google'] .d-select__chip-label`)
      .hasText("Google");
  });

  test("a system agent's tools can't be changed", async function (assert) {
    const data = { tools: ["Search"] };

    await render(
      <template>
        <Form @data={{data}} as |form|>
          <form.Field @name="tools" @title="Tools" @type="custom" as |field|>
            <field.Control>
              <AiToolSelector
                @content={{CONTENT}}
                @disabled={{true}}
                @field={{field}}
                @onChange={{field.set}}
                @value={{field.value}}
              />
            </field.Control>
          </form.Field>
        </Form>
      </template>
    );

    assert.dSelect(TOOLS).isDisabled();
  });
});
