import { tracked } from "@glimmer/tracking";
import { click, find, findAll, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import loadAccessibleName from "discourse/lib/load-accessible-name";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { DSelect } from "discourse/tests/helpers/d-select-helper";
import DSelectGroup from "discourse/ui-kit/select/recipes/groups/d-select-group";
import { selectOption } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

const SITE_GROUPS = [
  { id: 0, name: "everyone", automatic: true },
  { id: 1, name: "admins", full_name: "Admins", automatic: true },
  { id: 10, name: "support", full_name: "Support crew", automatic: false },
  { id: 11, name: "design", full_name: "design", automatic: false },
  { id: 12, name: "sales", full_name: null, automatic: false },
];

/** The values of the listed options, in order. */
function optionValues() {
  return findAll("[role='option']").map((row) => row.dataset.value);
}

/** The option whose text includes `text`. */
function optionNamed(text) {
  return findAll("[role='option']").find((row) =>
    row.textContent.includes(text)
  );
}

module(
  "Integration | ui-kit | select | recipes | DSelectGroup",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.owner.lookup("service:site").groups = SITE_GROUPS;
    });

    test("lists the site's groups by full name, a different name as the description", async function (assert) {
      await render(<template><DSelectGroup /></template>);
      await new DSelect().open();

      assert.deepEqual(optionValues(), ["1", "11", "0", "12", "10"]);
      assert
        .dom(".d-group-option__name", optionNamed("support"))
        .hasText("Support crew");
      assert
        .dom(".d-select__option-description", optionNamed("support"))
        .hasText("support");
      assert
        .dom(".d-select__option-description", optionNamed("design"))
        .doesNotExist("a name that repeats the full name isn't shown");
      assert
        .dom(".d-group-option__name", optionNamed("sales"))
        .hasText("sales", "a group without a full name shows its name");
      assert
        .dom(".d-select__option-description", optionNamed("sales"))
        .doesNotExist();
      assert
        .dom(".d-group-option .d-icon")
        .doesNotExist("a list of only groups has no group icon");
    });

    test("lists the call site's own groups instead of the site's, under their labels, sorted by the name shown", async function (assert) {
      const cases = [
        {
          name: "sorted by the name shown",
          groups: [
            { id: 20, name: "ants", full_name: "Zoo keepers" },
            selectOption(
              { id: 21, name: "bees", full_name: "Yoga" },
              { label: "Gardeners" }
            ),
            { id: 22, name: "moths", full_name: null },
            { id: 23, name: "wasps", full_name: "Écologie" },
          ],
          values: ["23", "21", "22", "20"],
          labelled: { text: "bees", label: "Gardeners" },
        },
        {
          name: "the call site's own groups",
          groups: [
            { id: 40, name: "partners", full_name: "Partners" },
            selectOption(
              { id: 41, name: "press", full_name: "Press" },
              { label: "Press contacts" }
            ),
          ],
          values: ["40", "41"],
          labelled: { text: "Press", label: "Press contacts" },
        },
      ];

      for (const { name, groups, values, labelled } of cases) {
        await render(<template><DSelectGroup @options={{groups}} /></template>);
        await new DSelect().open();

        assert.deepEqual(optionValues(), values, `${name}: options`);
        assert
          .dom(".d-group-option__name", optionNamed(labelled.text))
          .hasText(labelled.label, `${name}: under the labels it gives them`);
      }
    });

    test("leaves automatic, everyone, excluded and unlisted groups out when asked", async function (assert) {
      const automatic = tracked(undefined);
      const everyone = tracked(undefined);
      const exclude = tracked(undefined);
      const only = tracked(undefined);

      await render(
        <template>
          <DSelectGroup
            @automatic={{automatic.value}}
            @everyone={{everyone.value}}
            @exclude={{exclude.value}}
            @only={{only.value}}
          />
        </template>
      );
      const select = new DSelect();
      await select.open();

      everyone.value = false;
      await settled();
      assert.deepEqual(optionValues(), ["1", "11", "12", "10"]);

      automatic.value = false;
      await settled();
      assert.deepEqual(optionValues(), ["11", "12", "10"]);

      exclude.value = [11];
      await settled();
      assert.deepEqual(optionValues(), ["12", "10"]);

      only.value = [10, 11];
      await settled();
      assert.deepEqual(optionValues(), ["10"]);

      only.value = [];
      await settled();
      assert.deepEqual(optionValues(), [], "an empty allowlist offers none");
    });

    test("finds a group by its full name or its name, in any case and without accents", async function (assert) {
      this.owner.lookup("service:site").groups = [
        ...SITE_GROUPS,
        { id: 13, name: "l10n", full_name: "Équipe de traduction" },
      ];

      await render(<template><DSelectGroup /></template>);
      const select = new DSelect();
      await select.open();

      await select.search("CREW");
      assert.deepEqual(optionValues(), ["10"], "by full name");
      await select.search("l10");
      assert.deepEqual(optionValues(), ["13"], "by name");
      await select.search("equipe");
      assert.deepEqual(optionValues(), ["13"], "without the accent");
      await select.search("équipe");
      assert.deepEqual(optionValues(), ["13"], "with the accent");
      await select.search("sal");
      assert.deepEqual(optionValues(), ["12"], "a group without a full name");
    });

    test("ids in, ids out, in single and multiple mode", async function (assert) {
      const onChange = sinon.spy();
      const held = tracked("10");
      const multiple = tracked(false);
      const change = (value) => {
        onChange(value);
        held.value = value;
      };

      await render(
        <template>
          <DSelectGroup
            @clearMode="button"
            @multiple={{multiple.value}}
            @onChange={{change}}
            @value={{held.value}}
          />
        </template>
      );
      assert
        .dom(".d-select__trigger")
        .includesText("Support crew", "a numeric string selects its group");

      const select = new DSelect();
      await select.open();
      await click(optionNamed("sales"));
      assert.strictEqual(onChange.lastCall.args[0], 12);

      await select.clear();
      assert.strictEqual(onChange.lastCall.args[0], null);

      multiple.value = true;
      held.value = [10];
      await settled();
      await select.open();
      await click(optionNamed("sales"));

      assert.deepEqual(onChange.lastCall.args[0], [10, 12]);
    });

    test("holds and emits names with @emit set to names", async function (assert) {
      const onChange = sinon.spy();

      await render(
        <template>
          <DSelectGroup
            @emit="names"
            @multiple={{true}}
            @onChange={{onChange}}
            @value={{array "support"}}
          />
        </template>
      );
      assert
        .dom(".d-select__chip-label")
        .hasText("Support crew", "a chip shows the full name");

      const select = new DSelect();
      await select.open();
      await click(optionNamed("sales"));

      assert.deepEqual(onChange.lastCall.args[0], ["support", "sales"]);
    });

    test("matches held names to groups in any case", async function (assert) {
      const onChange = sinon.spy();

      await render(
        <template>
          <DSelectGroup
            @emit="names"
            @multiple={{true}}
            @onChange={{onChange}}
            @value={{array "Support" "sales"}}
          />
        </template>
      );
      assert
        .dom(".d-select__chip")
        .exists({ count: 2 }, "a held name resolves to its group");

      const select = new DSelect();
      await select.open();
      assert
        .dom(optionNamed("Support crew"))
        .hasAttribute("aria-selected", "true", "the group's row is selected");

      await click(optionNamed("Support crew"));
      assert.deepEqual(
        onChange.lastCall.args[0],
        ["sales"],
        "picking the row removes the held name instead of adding a second one"
      );
    });

    test("@noneOption offers a first option that clears the group", async function (assert) {
      const onChange = sinon.spy();

      await render(
        <template>
          <DSelectGroup
            @noneOption={{true}}
            @onChange={{onChange}}
            @texts={{hash noneLabel="(none)"}}
            @value={{10}}
          />
        </template>
      );
      await new DSelect().open();

      assert.dom("[role='option']").hasClass("--none").hasText("(none)");

      await click("[role='option'].--none");

      assert.strictEqual(onChange.lastCall.args[0], null);
    });

    test("caps a multiple selection", async function (assert) {
      await render(
        <template>
          <DSelectGroup @maximum={{1}} @multiple={{true}} @value={{array 10}} />
        </template>
      );
      await new DSelect().open();

      assert
        .dom(optionNamed("sales"))
        .hasAttribute("aria-disabled", "true", "another group can't be added");
    });

    test("is named Group while it holds one, otherwise Groups", async function (assert) {
      const accessibleName = await loadAccessibleName();
      const multiple = tracked(false);
      const maximum = tracked(undefined);

      await render(
        <template>
          <DSelectGroup
            @maximum={{maximum.value}}
            @multiple={{multiple.value}}
          />
        </template>
      );
      const name = () => accessibleName(find("[role='combobox']"));

      assert.strictEqual(name(), i18n("select_group.group"));
      multiple.value = true;
      await settled();
      assert.strictEqual(name(), i18n("select_group.groups"));
      maximum.value = 1;
      await settled();
      assert.strictEqual(name(), i18n("select_group.group"));
    });

    test("carries the legacy class it replaces", async function (assert) {
      await render(<template><DSelectGroup /></template>);

      assert.dom(".d-select").hasClass("group-chooser");
    });

    test("forwards the caller's extra options and caret icons", async function (assert) {
      const changes = [];
      const onChange = (value) => changes.push(value);
      const extraOptions = () => [
        selectOption({ name: "*all" }, { label: "All groups" }),
      ];

      await render(
        <template>
          <DSelectGroup
            @caretIcon={{hash open="angle-down" closed="angle-right"}}
            @emit="names"
            @extraOptions={{extraOptions}}
            @onChange={{onChange}}
            @value="support"
            @variant="button"
          />
        </template>
      );

      assert.dom(".d-select__caret").hasClass("d-icon-angle-right");

      await new DSelect().open();

      assert.dom(".d-select__caret").hasClass("d-icon-angle-down");
      assert.strictEqual(
        findAll("[role='option']")[0].textContent.trim(),
        "All groups",
        "the extra option leads the list"
      );

      await click(findAll("[role='option']")[0]);

      assert.deepEqual(changes, ["*all"]);
    });
  }
);
