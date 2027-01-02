import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import DCollapseAllToggle from "discourse/ui-kit/d-collapse-all-toggle";
import DCollapseToggle from "discourse/ui-kit/d-collapse-toggle";
import { i18n } from "discourse-i18n";

module("Integration | ui-kit | DCollapseToggle", function (hooks) {
  setupRenderingTest(hooks);

  test("describes the region it shows and hides", async function (assert) {
    const state = { collapsed: false };
    const toggle = () => (state.collapsed = !state.collapsed);

    await render(
      <template>
        <DCollapseToggle
          @collapsed={{false}}
          @controls="setup-body"
          @label="Setup"
          @onToggle={{toggle}}
        />
      </template>
    );

    assert
      .dom(".d-collapse-toggle")
      .hasAria("expanded", "true")
      .hasAria("controls", "setup-body")
      .hasAria("label", i18n("collapse_toggle.collapse", { name: "Setup" }));
    assert.dom(".d-collapse-toggle .d-icon-angle-down").exists();

    await click(".d-collapse-toggle");
    assert.true(state.collapsed, "@onToggle is called");
  });

  test("offers to expand a collapsed region", async function (assert) {
    const noop = () => {};

    await render(
      <template>
        <DCollapseToggle
          @collapsed={{true}}
          @controls="setup-body"
          @label="Setup"
          @onToggle={{noop}}
        />
      </template>
    );

    assert
      .dom(".d-collapse-toggle")
      .hasAria("expanded", "false")
      .hasAria("label", i18n("collapse_toggle.expand", { name: "Setup" }));
    assert.dom(".d-collapse-toggle .d-icon-angle-right").exists();
  });
});

module("Integration | ui-kit | DCollapseAllToggle", function (hooks) {
  setupRenderingTest(hooks);

  test("collapses when all are expanded, otherwise expands", async function (assert) {
    let toggled = 0;
    const toggle = () => toggled++;

    await render(
      <template>
        <DCollapseAllToggle @expanded={{true}} @onToggle={{toggle}} />
        <DCollapseAllToggle @expanded={{false}} @onToggle={{toggle}} />
      </template>
    );

    assert
      .dom(".d-collapse-all-toggle:first-child")
      .hasAttribute("title", i18n("sidebar.collapse_all_sections"));
    assert.dom(".d-collapse-all-toggle:first-child .d-icon-angles-up").exists();
    assert
      .dom(".d-collapse-all-toggle:last-child")
      .hasAttribute("title", i18n("sidebar.expand_all_sections"));
    assert
      .dom(".d-collapse-all-toggle:last-child .d-icon-angles-down")
      .exists();

    await click(".d-collapse-all-toggle:first-child");
    assert.strictEqual(toggled, 1, "@onToggle is called");
  });
});
