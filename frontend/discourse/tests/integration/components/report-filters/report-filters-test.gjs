import { tracked } from "@glimmer/tracking";
import { click, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import Bool from "discourse/admin/components/report-filters/bool";
import ReportCategory from "discourse/admin/components/report-filters/category";
import Group from "discourse/admin/components/report-filters/group";
import List from "discourse/admin/components/report-filters/list";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

module("Integration | Component | ReportFilters", function (hooks) {
  setupRenderingTest(hooks);

  test("a bool filter applies the toggled value and follows the report", async function (assert) {
    const filter = tracked({ id: "include_subcategories", default: false });
    const applied = [];
    const applyFilter = (id, value) => applied.push([id, value]);

    await render(
      <template>
        <Bool @applyFilter={{applyFilter}} @filter={{filter.value}} />
      </template>
    );

    assert.dom("input[type='checkbox']").isNotChecked();

    await click("input[type='checkbox']");

    assert.deepEqual(
      applied,
      [["include_subcategories", true]],
      "applies the checked value"
    );

    filter.value = { id: "include_subcategories", default: true };
    await settled();

    assert
      .dom("input[type='checkbox']")
      .isChecked("shows the value the report applied");

    filter.value = { id: "include_subcategories", default: false };
    await settled();

    assert
      .dom("input[type='checkbox']")
      .isNotChecked("follows the report when it changes the value");
  });

  test("a list filter applies the picked choice", async function (assert) {
    const applied = [];
    const applyFilter = (id, value) => applied.push([id, value]);
    const filter = {
      id: "flag_type",
      default: null,
      choices: [
        { id: "spam", name: "Spam" },
        { id: "off_topic", name: "Off topic" },
      ],
    };

    await render(
      <template>
        <List @applyFilter={{applyFilter}} @filter={{filter}} />
      </template>
    );

    await selectKit().expand();
    await selectKit().selectRowByValue("spam");

    assert.deepEqual(applied, [["flag_type", "spam"]]);
  });

  module("with the new select controls", function (selectHooks) {
    selectHooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
      this.applied = [];
      this.applyFilter = (id, value) => this.applied.push([id, value]);
    });

    test("a list filter applies and removes the picked choice", async function (assert) {
      const { applied, applyFilter } = this;
      const filter = tracked({
        id: "file_extension",
        default: null,
        choices: [
          { id: "jpg", name: "JPEG image" },
          { id: "png", name: "PNG image" },
        ],
      });

      await render(
        <template>
          <List @applyFilter={{applyFilter}} @filter={{filter.value}} />
        </template>
      );

      assert
        .dSelect()
        .hasLabel(i18n("admin.dashboard.report_filter_any"), "starts on any");
      assert
        .dom(dSelect().combobox())
        .hasAria(
          "label",
          i18n("admin.dashboard.reports.filters.file_extension.label")
        );

      await dSelect().select("jpg");
      filter.value = { ...filter.value, default: "jpg" };
      await settled();
      assert.dSelect().hasLabel("JPEG image");

      await dSelect().selectNone();

      assert.deepEqual(applied, [
        ["file_extension", "jpg"],
        ["file_extension", null],
      ]);
    });

    test("a list filter takes plain strings and a default that isn't a choice", async function (assert) {
      const { applied, applyFilter } = this;
      const filter = {
        id: "file_extension",
        default: "any",
        choices: ["jpg", "png"],
      };

      await render(
        <template>
          <List @applyFilter={{applyFilter}} @filter={{filter}} />
        </template>
      );

      assert.dSelect().hasNoSelection("the default stands for no filter");

      await dSelect().select("png");
      assert.deepEqual(applied, [["file_extension", "png"]]);
    });

    test("a list filter whose choices cover every case has no any row", async function (assert) {
      const { applyFilter } = this;
      const filter = {
        id: "user_type",
        default: "all",
        choices: [
          { id: "all", name: "All users" },
          { id: "anonymous", name: "Anonymous users" },
        ],
        auto_insert_none_item: false,
      };

      await render(
        <template>
          <List @applyFilter={{applyFilter}} @filter={{filter}} />
        </template>
      );

      assert.dSelect().hasLabel("All users");
      await dSelect().open();
      assert.strictEqual(dSelect().options().length, 2);
    });

    test("a list filter can be disabled", async function (assert) {
      const filter = { id: "a", choices: ["b"], disabled: true };

      await render(<template><List @filter={{filter}} /></template>);

      assert.dSelect().isDisabled();
    });

    test("a group filter applies and removes the picked group", async function (assert) {
      this.site.groups = [
        { id: 88, name: "riders", full_name: "Night riders" },
        { id: 89, name: "goths", full_name: "Goths" },
      ];
      const { applied, applyFilter } = this;
      const filter = { id: "group", default: "88" };

      await render(
        <template>
          <Group @applyFilter={{applyFilter}} @filter={{filter}} />
        </template>
      );

      assert.dSelect().hasName("Night riders");

      await dSelect().select(89);
      await dSelect().open();
      assert.strictEqual(
        dSelect()
          .options()
          .find((option) => option.kind === "none")?.label,
        i18n("admin.dashboard.reports.groups")
      );
      await dSelect().selectNone();

      assert.deepEqual(applied, [
        ["group", 89],
        ["group", null],
      ]);
    });

    test("a category filter uses a placeholder and applies ids, and nothing when cleared", async function (assert) {
      const applyFilter = sinon.spy();
      const filter = { id: "category", default: 1 };
      await render(
        <template>
          <ReportCategory @applyFilter={{applyFilter}} @filter={{filter}} />
        </template>
      );
      const picker = dSelect();
      await picker.clear();
      assert.true(
        applyFilter.calledOnceWithExactly("category", undefined),
        "clearing removes the report filter"
      );
      await picker.open();
      assert
        .dSelect(picker)
        .hasNoOption(
          "category-none",
          "the all-categories text is a placeholder"
        );
      await picker.select(2);
      assert.true(
        applyFilter.calledWithExactly("category", 2),
        "the filter receives an id"
      );
    });

    test("a disabled category filter cannot open", async function (assert) {
      const filter = { id: "category", disabled: true };
      await render(<template><ReportCategory @filter={{filter}} /></template>);
      const picker = dSelect();
      assert.dSelect(picker).isDisabled("the argument locks the control");
      assert
        .dSelect(picker)
        .hasPlaceholder(
          i18n("category.all"),
          "the translated empty label is preserved"
        );
      await picker.open();
      assert.dSelect(picker).isClosed("the disabled control stays closed");
    });
  });
});
