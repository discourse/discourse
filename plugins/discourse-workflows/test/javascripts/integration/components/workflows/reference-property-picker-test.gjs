import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { i18n } from "discourse-i18n";
import ReferencePropertyPicker from "discourse/plugins/discourse-workflows/admin/components/workflows/variable/reference-property-picker";

module(
  "Integration | Component | Workflows | reference property picker",
  function (hooks) {
    setupRenderingTest(hooks);

    test("names the search by what it lists", async function (assert) {
      const data = {
        properties: [
          { name: "raw", type: "string" },
          { name: "title", type: "string" },
        ],
      };

      await render(
        <template><ReferencePropertyPicker @data={{data}} /></template>
      );

      assert
        .dom(".workflows-reference-picker__filter")
        .hasAria("label", i18n("discourse_workflows.reference_pill.properties"))
        .hasAttribute(
          "placeholder",
          i18n("discourse_workflows.reference_pill.filter_placeholder")
        );
    });
  }
);
