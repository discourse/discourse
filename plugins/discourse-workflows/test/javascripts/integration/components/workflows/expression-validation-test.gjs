import { render, waitFor, waitUntil } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";
import VariableInput from "discourse/plugins/discourse-workflows/admin/components/workflows/variable/input";
import { buildHoverTooltip } from "discourse/plugins/discourse-workflows/admin/lib/workflows/expression-extensions/hover-tooltip";
import { buildValidation } from "discourse/plugins/discourse-workflows/admin/lib/workflows/expression-extensions/validation";
import { expressionUtils } from "discourse/plugins/discourse-workflows/admin/lib/workflows/expression-language/index";

module(
  "Integration | Component | Workflows | expression validation",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      pretender.get("/admin/plugins/discourse-workflows/variables.json", () =>
        response(200, { variables: [] })
      );
    });

    test("reports an unclosed expression until it is closed", async function (assert) {
      const value = "Hi {{ $json.title";
      let editorView;
      const extensions = (cmParams) => [
        expressionUtils(cmParams).expressionLanguage(),
        buildValidation(cmParams),
      ];
      const onSetup = (view) => (editorView = view);

      await render(
        <template>
          <VariableInput
            @extensions={{extensions}}
            @onSetup={{onSetup}}
            @value={{value}}
          />
        </template>
      );
      await waitFor(".cm-wf-error");

      assert.dom(".cm-line").hasText(value, "the whole input is still shown");
      assert.strictEqual(
        [...this.element.querySelectorAll(".cm-wf-error")]
          .map((element) => element.textContent)
          .join(""),
        "{{ $json.title",
        "the open expression is an error running to the end of the input"
      );

      editorView.dispatch({
        changes: { from: value.length, insert: " }}" },
      });
      await waitUntil(() => !this.element.querySelector(".cm-wf-error"));

      assert
        .dom(".cm-wf-error")
        .doesNotExist("closing the expression clears the error");
    });

    for (const [name, value, marked] of [
      [
        "whose closing braces are escaped",
        "Hi {{ $json.title \\}}",
        "{{ $json.title \\}}",
      ],
      [
        "with a single closing brace",
        "Hi {{ $json.title }",
        "{{ $json.title }",
      ],
      [
        "after a closed one",
        "{{ $json.id }} and {{ $json.title }",
        "{{ $json.title }",
      ],
    ]) {
      test(`reports an expression ${name}`, async function (assert) {
        const extensions = (cmParams) => [
          expressionUtils(cmParams).expressionLanguage(),
          buildValidation(cmParams),
        ];

        await render(
          <template>
            <VariableInput @extensions={{extensions}} @value={{value}} />
          </template>
        );
        await waitFor(".cm-wf-error");

        assert.strictEqual(
          [...this.element.querySelectorAll(".cm-wf-error")]
            .map((element) => element.textContent)
            .join(""),
          marked
        );
      });
    }

    test("shows the error in the same hover tooltip as the docs", async function (assert) {
      const value = "Hi {{ 1 + $json";
      let editorView;
      const extensions = (cmParams) => {
        const params = { ...cmParams, utils: expressionUtils(cmParams) };
        return [
          params.utils.expressionLanguage(),
          buildValidation(params),
          buildHoverTooltip(params, { scope: {} }),
        ];
      };
      const onSetup = (view) => (editorView = view);

      await render(
        <template>
          <VariableInput
            @extensions={{extensions}}
            @onSetup={{onSetup}}
            @value={{value}}
          />
        </template>
      );
      await waitFor(".cm-wf-error");

      const pos = value.indexOf("$json") + 2;
      const target = editorView.domAtPos(pos).node.parentElement;
      // Hover is resolved from the pointer position, so the text must be on screen.
      target.scrollIntoView({ block: "center" });
      const { left, top, bottom } = editorView.coordsAtPos(pos);
      target.dispatchEvent(
        new MouseEvent("mousemove", {
          bubbles: true,
          clientX: left + 1,
          clientY: (top + bottom) / 2,
        })
      );
      const sectionsShown = () =>
        document.querySelectorAll(".cm-tooltip-hover .cm-tooltip-section");
      await waitUntil(() => sectionsShown().length === 2, { timeout: 3000 });

      assert
        .dom(".cm-tooltip-hover .cm-wf-hover-tooltip--error")
        .hasText(
          i18n("discourse_workflows.expression_language.unclosed_expression")
        );
      assert
        .dom(".cm-tooltip-hover .cm-wf-hover-tooltip__name")
        .hasText("$json");

      const tooltipLeft = document
        .querySelector(".cm-tooltip-hover")
        .getBoundingClientRect().left;
      const leftOf = (text) => editorView.coordsAtPos(value.indexOf(text)).left;
      assert.true(
        Math.abs(tooltipLeft - leftOf("$json")) <
          Math.abs(tooltipLeft - leftOf("{{")),
        "the tooltip sits at the hovered name, not where the expression opens"
      );

      editorView.dispatch({
        changes: { from: value.length, insert: " }}" },
      });
      await waitUntil(() => !this.element.querySelector(".cm-wf-error"));

      assert
        .dom(".cm-wf-hover-tooltip--error")
        .doesNotExist("closing the expression dismisses the explanation");
    });
  }
);
