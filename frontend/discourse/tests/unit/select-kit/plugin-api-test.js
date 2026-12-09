import { settled } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import { _INTERNAL_SOURCE_KEY } from "discourse/lib/api";
import {
  registerUniversalDeprecationHandler,
  unregisterUniversalDeprecationHandler,
} from "discourse/lib/deprecated";
import { withPluginApi } from "discourse/lib/plugin-api";
import { clearCallbacks } from "discourse/select-kit/lib/plugin-api";
import DeprecationCounter from "discourse/tests/helpers/deprecation-counter";
import {
  disableRaiseOnDeprecation,
  enableRaiseOnDeprecation,
} from "discourse/tests/helpers/raise-on-deprecation";
import SelectEngine from "discourse/ui-kit/select/select-engine";

const CONTENT_ID = "discourse.legacy-select.modify-select-kit-content";
const ON_CHANGE_ID = "discourse.legacy-select.modify-select-kit-on-change";

/** Every deprecation fired in the current test. */
const fired = [];

function record(message, options) {
  fired.push({ message, id: options?.id, source: options?.source });
}

/** Plugin api options that attribute the registrations to the plugin `name`. */
function pluginOpts(name) {
  return { [_INTERNAL_SOURCE_KEY]: Object.freeze({ type: "plugin", name }) };
}

/** Plugin api options that attribute the registrations to the theme `id`. */
function themeOpts(id) {
  return { [_INTERNAL_SOURCE_KEY]: Object.freeze({ type: "theme", id }) };
}

function firedFor(id) {
  return fired.filter((deprecation) => deprecation.id === id);
}

function engineFor({
  kind = "test-select",
  legacyKind,
  multiple = false,
} = {}) {
  return new SelectEngine(
    {
      kind,
      legacyKind,
      options: [{ id: 1, name: "One" }],
      multiple,
      value: multiple ? [] : null,
    },
    { onChange() {} }
  );
}

module(
  "Unit | select-kit | plugin-api | modifySelectKit notice",
  function (hooks) {
    setupTest(hooks);

    hooks.beforeEach(function () {
      this.siteSettings = this.owner.lookup("service:site-settings");
      this.siteSettings.enable_new_select_controls = true;
      // The notices under test must not raise, print or count.
      disableRaiseOnDeprecation();
      sinon.stub(console, "warn");
      sinon.stub(DeprecationCounter.prototype, "incrementCount");
      fired.length = 0;
      registerUniversalDeprecationHandler(record);
    });

    hooks.afterEach(function () {
      unregisterUniversalDeprecationHandler(record);
      clearCallbacks();
      enableRaiseOnDeprecation();
    });

    test("a select that replaces the targeted component runs none of its callbacks and reports them", async function (assert) {
      const content = sinon.spy(() => [{ id: "x", name: "X" }]);
      const change = sinon.spy();
      withPluginApi(
        (api) =>
          api
            .modifySelectKit("mini-tag-chooser")
            .appendContent(content)
            .onChange(change),
        pluginOpts("legacy-plugin")
      );

      const engine = engineFor({ legacyKind: ["mini-tag-chooser"] });
      engine.select({ id: 1, name: "One" });
      await settled();

      assert.false(content.called, "the content callback never runs");
      assert.false(change.called, "the onChange callback never runs");
      assert.deepEqual(
        firedFor(CONTENT_ID).map(({ source }) => source?.name),
        ["legacy-plugin"],
        "the content callback is reported for its plugin"
      );
      assert.deepEqual(
        firedFor(ON_CHANGE_ID).map(({ source }) => source?.name),
        ["legacy-plugin"],
        "the onChange callback is reported for its plugin"
      );
      assert.true(
        firedFor(CONTENT_ID)[0].message.includes(
          'modifySelectKit("mini-tag-chooser")'
        ),
        "the message names the registration that matched"
      );
      assert.true(
        firedFor(CONTENT_ID)[0].message.includes("d-select-extensions"),
        "the message names the replacement"
      );
    });

    test("a select also answers to the kinds every select-kit component inherited", async function (assert) {
      withPluginApi((api) =>
        api.modifySelectKit("select-kit").onChange(() => {})
      );
      withPluginApi((api) =>
        api.modifySelectKit("single-select").onChange(() => {})
      );
      withPluginApi((api) =>
        api.modifySelectKit("multi-select").onChange(() => {})
      );

      engineFor({ legacyKind: "timezone-input" });
      engineFor({ legacyKind: "tag-chooser", multiple: true });
      engineFor();
      await settled();

      assert.deepEqual(
        firedFor(ON_CHANGE_ID).map(
          ({ message }) => message.match(/modifySelectKit\("([^"]+)"\)/)[1]
        ),
        ["select-kit", "single-select", "select-kit", "multi-select"],
        "single and multiple selects that replaced a component are reported; a new one is not"
      );
    });

    test("each source is reported once per select", async function (assert) {
      withPluginApi(
        (api) =>
          api
            .modifySelectKit("test-select")
            .prependContent(() => {})
            .appendContent(() => {}),
        pluginOpts("plugin-a")
      );
      withPluginApi(
        (api) => api.modifySelectKit("test-select").appendContent(() => {}),
        pluginOpts("plugin-b")
      );
      withPluginApi((api) =>
        api.modifySelectKit("test-select").appendContent(() => {})
      );
      withPluginApi(
        (api) => api.modifySelectKit("test-select").appendContent(() => {}),
        themeOpts(7)
      );
      withPluginApi(
        (api) => api.modifySelectKit("test-select").replaceContent(() => {}),
        themeOpts(8)
      );

      engineFor();
      await settled();

      assert.deepEqual(
        firedFor(CONTENT_ID)
          .map(({ source }) =>
            source
              ? `${source.type}:${source.id ?? source.name}`
              : "unattributed"
          )
          .sort(),
        [
          "plugin:plugin-a",
          "plugin:plugin-b",
          "theme:7",
          "theme:8",
          "unattributed",
        ],
        "one report per plugin and theme, replaced content included, and one for core's unattributed callbacks"
      );

      engineFor();
      await settled();

      assert.strictEqual(
        firedFor(CONTENT_ID).length,
        10,
        "another select reports again"
      );
    });

    test("callbacks registered with the new controls off, and selects nothing targets, report nothing", async function (assert) {
      this.siteSettings.enable_new_select_controls = false;
      withPluginApi((api) =>
        api
          .modifySelectKit("mini-tag-chooser")
          .prependContent(() => {})
          .onChange(() => {})
      );
      this.siteSettings.enable_new_select_controls = true;
      withPluginApi((api) =>
        api.modifySelectKit("tag-drop").prependContent(() => {})
      );

      engineFor({ legacyKind: "mini-tag-chooser" });
      engineFor({ legacyKind: "category-chooser" });
      await settled();

      assert.deepEqual(fired, [], "no deprecation fires");
    });
  }
);
