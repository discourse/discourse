import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import Form from "discourse/components/form";
import loadAccessibleName from "discourse/lib/load-accessible-name";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/d-select-helper";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { i18n } from "discourse-i18n";
import AiLlmSelector from "discourse/plugins/discourse-ai/discourse/components/ai-llm-selector";

const LLM = ".d-select";
const LLMS = [
  { id: 1, name: "Moth" },
  { id: 2, name: "Raven" },
];

module("Integration | Component | AiLlmSelector", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.enable_new_select_controls = true;
  });

  test("an optional model can be left unselected", async function (assert) {
    const accessibleName = await loadAccessibleName();
    let data = { llm: 1 };
    const save = (saved) => (data = saved);

    await render(
      <template>
        <Form @data={{data}} @onSubmit={{save}} as |form|>
          <form.Field @name="llm" @title="Writer" @type="custom" as |field|>
            <field.Control>
              <AiLlmSelector
                class="writer"
                @field={{field}}
                @llms={{LLMS}}
                @onChange={{field.set}}
                @value={{field.value}}
              />
            </field.Control>
          </form.Field>
        </Form>
      </template>
    );

    assert.dom(LLM).hasClass("writer");
    assert.dSelect(LLM).hasLabel("Moth");
    assert.true(
      accessibleName(
        document.querySelector(`${LLM} [role='combobox']`)
      ).startsWith("Writer")
    );

    await dSelect(LLM).search("rav");
    assert.dSelect(LLM).hasOptions(["2"]);
    await dSelect(LLM).select(2);
    await formKit().submit();
    assert.strictEqual(data.llm, 2);

    await dSelect(LLM).clear();
    assert
      .dom(`${LLM} [role='combobox']`)
      .hasAttribute(
        "placeholder",
        i18n("discourse_ai.ai_agent.no_llm_selected")
      );
    await formKit().submit();
    assert.strictEqual(data.llm, null);
  });

  test("a text of its own for no model is a choice in the list", async function (assert) {
    let picked;
    const pick = (value) => (picked = value);

    await render(
      <template>
        <AiLlmSelector
          class="writer"
          @llms={{LLMS}}
          @noneLabel="discourse_ai.ai_agent.use_parent_llm"
          @onChange={{pick}}
          @value={{1}}
        />
      </template>
    );

    await dSelect(".writer").open();
    assert
      .dom("[role='option'].--none")
      .hasText(i18n("discourse_ai.ai_agent.use_parent_llm"));
    await click("[role='option'].--none");
    assert.strictEqual(picked, null);
  });

  test("a required model can't be emptied", async function (assert) {
    const data = { llm: 1 };

    await render(
      <template>
        <Form @data={{data}} as |form|>
          <form.Field
            @name="llm"
            @title="Writer"
            @type="custom"
            @validation="required"
            as |field|
          >
            <field.Control>
              <AiLlmSelector
                @field={{field}}
                @llms={{LLMS}}
                @onChange={{field.set}}
                @value={{field.value}}
              />
            </field.Control>
          </form.Field>
        </Form>
      </template>
    );

    assert
      .dom(`${LLM} [role='combobox']`)
      .hasAttribute("aria-required", "true");
    await dSelect(LLM).open();
    assert.dom("[role='option'].--none").doesNotExist();
  });
});
