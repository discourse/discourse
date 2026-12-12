import { tracked } from "@glimmer/tracking";
import { render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { withPluginApi } from "discourse/lib/plugin-api";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import {
  FRUIT,
  renderList,
  rowNames,
} from "discourse/tests/helpers/ui-kit/select/d-select-list-helpers";
import DSelectList from "discourse/ui-kit/select/d-select-list";

module("Integration | ui-kit | select | DSelectList", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.a11y = this.owner.lookup("service:a11y");
    this.announce = sinon.spy(this.a11y, "announce");
  });

  module("extensions", function () {
    test("DSelectList applies a d-select-extensions setup for its kind", async function (assert) {
      withPluginApi((api) => {
        api.registerValueTransformer(
          "d-select-extensions",
          ({ value: selects }) =>
            selects.forKind("test-list", (spec) =>
              spec.content((items) => [...items, { id: 99, name: "Extra" }])
            )
        );
      });
      const held = tracked([]);
      await renderList(held, { kind: "test-list", options: FRUIT });

      assert.true(rowNames().includes("Extra"), "the extension applied");
    });

    test("DSelectList refuses control mutations while locked", async function (assert) {
      let control;
      withPluginApi((api) => {
        api.registerValueTransformer(
          "d-select-extensions",
          ({ value: selects }) =>
            selects.forKind("test-list", (spec) =>
              spec.content((items, context) => {
                control = context.control;
                return items;
              })
            )
        );
      });
      const held = tracked([]);
      const onChange = sinon.spy();
      await render(
        <template>
          <DSelectList
            @disabled={{true}}
            @kind="test-list"
            @onChange={{onChange}}
            @options={{FRUIT}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          />
        </template>
      );

      control.select(FRUIT[1]);
      await settled();
      assert.false(onChange.called, "the locked select ignored the control");
    });
  });
});
