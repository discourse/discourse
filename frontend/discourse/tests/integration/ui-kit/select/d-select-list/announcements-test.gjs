import { tracked } from "@glimmer/tracking";
import { click, fillIn, focus, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { withPluginApi } from "discourse/lib/plugin-api";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import {
  FRUIT,
  fruitLoader,
  gatedLoader,
  input,
  moveFocusNow,
  renderList,
  rows,
  type,
} from "discourse/tests/helpers/ui-kit/select/d-select-list-helpers";
import DSelectList from "discourse/ui-kit/select/d-select-list";
import { i18n } from "discourse-i18n";

module("Integration | ui-kit | select | DSelectList", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.a11y = this.owner.lookup("service:a11y");
    this.announce = sinon.spy(this.a11y, "announce");
  });

  module("announcements", function () {
    test("DSelectList speaks nothing when rendered", async function (assert) {
      const first = tracked([]);
      const setFirst = (next) => (first.value = next);
      const second = tracked([]);
      const setSecond = (next) => (second.value = next);
      const load = fruitLoader();
      await render(
        <template>
          <DSelectList
            @load={{load}}
            @onChange={{setFirst}}
            @texts={{hash ariaLabel="First"}}
            @value={{first.value}}
          />
          <DSelectList
            @load={{load}}
            @onChange={{setSecond}}
            @texts={{hash ariaLabel="Second"}}
            @value={{second.value}}
          />
        </template>
      );

      assert.strictEqual(this.announce.callCount, 0, "rendering is silent");
    });

    // A query that matches nothing reports "no results" without moving the cursor. A narrowing
    // query would move it, and the moved row announces itself in place of the count.
    test("DSelectList reports results while focused and drops a late report after focus moves", async function (assert) {
      const first = tracked([]);
      const setFirst = (next) => (first.value = next);
      const second = tracked([]);
      const setSecond = (next) => (second.value = next);
      const gate = gatedLoader();
      const load = gate.load;
      await render(
        <template>
          <div class="test-a">
            <DSelectList
              @debounce={{false}}
              @load={{load}}
              @onChange={{setFirst}}
              @texts={{hash ariaLabel="First"}}
              @value={{first.value}}
            />
          </div>
          <div class="test-b">
            <DSelectList
              @onChange={{setSecond}}
              @options={{FRUIT}}
              @texts={{hash ariaLabel="Second"}}
              @value={{second.value}}
            />
          </div>
        </template>
      );
      await focus(input(".test-a"));
      await type("zzz", ".test-a");
      assert.true(
        this.announce.called,
        "a query in the focused select reports its results"
      );

      this.announce.resetHistory();
      gate.hold();
      fillIn(input(".test-a"), "qqq");
      await new Promise((resolve) => setTimeout(resolve, 0));
      moveFocusNow(input(".test-b"));
      moveFocusNow(input(".test-a"));
      moveFocusNow(input(".test-b"));
      gate.release();
      await settled();

      const spoken = this.announce.getCalls().map((call) => call.args[0]);
      assert.deepEqual(
        spoken,
        [],
        `the first select's late report is dropped: ${spoken.join(" | ")}`
      );
    });

    test("DSelectList always speaks a selection, even while unfocused", async function (assert) {
      let control;
      withPluginApi((api) => {
        api.registerValueTransformer(
          "d-select-extensions",
          ({ value: selects }) =>
            selects.forKind("fruit-list", (spec) =>
              spec.content((items, context) => {
                control = context.control;
                return items;
              })
            )
        );
      });
      const held = tracked([]);
      await renderList(held, {
        kind: "fruit-list",
        multiple: true,
        options: FRUIT,
      });

      this.announce.resetHistory();
      await click(rows()[0]);
      const spoken = this.announce.getCalls().map((call) => call.args[0]);
      assert.true(
        spoken.some((text) => text.includes("Apple")),
        `the add is spoken: ${spoken.join(" | ")}`
      );

      document.activeElement.blur();
      this.announce.resetHistory();
      control.selectMany([FRUIT[0]]);
      await settled();
      assert.true(
        this.announce.calledWith(i18n("d_select.all_already_selected")),
        "a batch that adds nothing is spoken too"
      );
    });

    test("DSelectList renders and speaks nothing for an empty query with no rows", async function (assert) {
      const held = tracked([]);
      const load = async () => [];
      await renderList(held, { load });

      await focus(input());

      assert.dom(".d-select.--list .d-select__empty").doesNotExist();
      assert.strictEqual(this.announce.callCount, 0, "nothing is spoken");

      await type("zzz");
      assert
        .dom(".d-select.--list .d-select__empty")
        .exists("a query with no rows still says so");
    });

    test("DSelectList's error is an alert only while the list has focus", async function (assert) {
      const held = tracked([]);
      const load = () => Promise.reject(new Error("offline"));
      await renderList(held, { load });

      assert
        .dom(".d-select.--list .d-select__error")
        .exists("the error shows")
        .doesNotHaveAttribute("role", "an unfocused list interrupts no one");

      await focus(input());
      assert
        .dom(".d-select.--list .d-select__error")
        .hasAttribute("role", "alert", "a focused list reports it");
    });
  });
});
