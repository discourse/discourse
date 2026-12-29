import { tracked } from "@glimmer/tracking";
import { render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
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

/** The open select's row whose text includes `text`. */
function optionNamed(text) {
  return dSelect()
    .optionElements()
    .find((row) => row.textContent.includes(text));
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
      const select = dSelect();
      await select.open();

      assert.dSelect(select).hasOptions([1, 11, 0, 12, 10]);
      assert
        .dom(".d-group-option__name", optionNamed("support"))
        .hasText("Support crew");
      assert.dSelect(select).hasOptionDescription(10, "support");
      assert
        .dSelect(select)
        .hasNoOptionDescription(
          11,
          "a name that repeats the full name isn't shown"
        );
      assert
        .dom(".d-group-option__name", optionNamed("sales"))
        .hasText("sales", "a group without a full name shows its name");
      assert.dSelect(select).hasNoOptionDescription(12);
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
        const select = dSelect();
        await select.open();

        assert.dSelect(select).hasOptions(values, `${name}: options`);
        assert
          .dom(".d-group-option__name", optionNamed(labelled.text))
          .hasText(labelled.label, `${name}: under the labels it gives them`);
      }
    });

    test("leaves automatic, everyone, pseudogroups, excluded and unlisted groups out when asked", async function (assert) {
      this.owner.lookup("service:site").groups = [
        ...SITE_GROUPS,
        {
          id: 4,
          name: "anonymous_users",
          full_name: "Anonymous users",
          automatic: true,
        },
        {
          id: 5,
          name: "logged_in_users",
          full_name: "Logged in users",
          automatic: true,
        },
      ];
      const automatic = tracked(undefined);
      const everyone = tracked(undefined);
      const pseudogroups = tracked(undefined);
      const exclude = tracked(undefined);
      const only = tracked(undefined);

      await render(
        <template>
          <DSelectGroup
            @automatic={{automatic.value}}
            @everyone={{everyone.value}}
            @exclude={{exclude.value}}
            @only={{only.value}}
            @pseudogroups={{pseudogroups.value}}
          />
        </template>
      );
      const select = dSelect();
      await select.open();
      assert
        .dSelect(select)
        .hasOptions([1, 4, 11, 0, 5, 12, 10], "every group by default");

      pseudogroups.value = false;
      await settled();
      assert
        .dSelect(select)
        .hasOptions(
          [1, 11, 0, 12, 10],
          "without the pseudogroups, as the server's group search leaves them out"
        );

      everyone.value = false;
      await settled();
      assert.dSelect(select).hasOptions([1, 11, 12, 10]);

      automatic.value = false;
      await settled();
      assert.dSelect(select).hasOptions([11, 12, 10]);

      exclude.value = [11];
      await settled();
      assert.dSelect(select).hasOptions([12, 10]);

      only.value = [10, 11];
      await settled();
      assert.dSelect(select).hasOptions([10]);

      only.value = [];
      await settled();
      assert.dSelect(select).hasOptions([], "an empty allowlist offers none");
    });

    test("names a held group that a filter leaves out", async function (assert) {
      await render(
        <template>
          <DSelectGroup
            @everyone={{false}}
            @exclude={{array 10}}
            @multiple={{true}}
            @value={{array 10 0 11}}
          />
        </template>
      );
      const select = dSelect();

      assert
        .dSelect(select)
        .hasChipNames(
          ["Support crew", "everyone", "design"],
          "held groups keep their names though they aren't offered"
        );
      await select.open();
      assert.dSelect(select).hasNoOption(10);
      assert.dSelect(select).hasNoOption(0);
    });

    test("finds a group by its full name or its name, in any case and without accents", async function (assert) {
      this.owner.lookup("service:site").groups = [
        ...SITE_GROUPS,
        { id: 13, name: "l10n", full_name: "Équipe de traduction" },
      ];

      await render(<template><DSelectGroup /></template>);
      const select = dSelect();
      await select.open();

      await select.search("CREW");
      assert.dSelect(select).hasOptions([10], "by full name");
      await select.search("l10");
      assert.dSelect(select).hasOptions([13], "by name");
      await select.search("equipe");
      assert.dSelect(select).hasOptions([13], "without the accent");
      await select.search("équipe");
      assert.dSelect(select).hasOptions([13], "with the accent");
      await select.search("sal");
      assert.dSelect(select).hasOptions([12], "a group without a full name");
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
        .dSelect()
        .hasLabel("Support crew", "a numeric string selects its group");

      const select = dSelect();
      await select.selectByText("sales");
      assert.strictEqual(onChange.lastCall.args[0], 12);

      await select.clear();
      assert.strictEqual(onChange.lastCall.args[0], null);

      multiple.value = true;
      held.value = [10];
      await settled();
      await select.selectByText("sales");

      assert.deepEqual(onChange.lastCall.args[0], [10, 12]);
    });

    test("holds and emits names with @emit set to names, matching held names in any case", async function (assert) {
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
      const select = dSelect();
      assert.strictEqual(
        select.chips()[0].label,
        "Support crew",
        "a chip shows the full name"
      );

      await select.selectByText("sales");

      assert.deepEqual(onChange.lastCall.args[0], ["support", "sales"]);

      const cased = sinon.spy();
      await render(
        <template>
          <DSelectGroup
            @emit="names"
            @multiple={{true}}
            @onChange={{cased}}
            @value={{array "Support" "sales"}}
          />
        </template>
      );
      const resolved = dSelect();
      assert.strictEqual(
        resolved.chips().length,
        2,
        "a held name resolves to its group"
      );

      await resolved.open();
      assert.true(
        resolved.options().find((option) => option.label === "Support crew")
          .selected,
        "the group's row is selected"
      );

      await resolved.selectByText("Support crew");
      assert.deepEqual(
        cased.lastCall.args[0],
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
      const select = dSelect();
      await select.open();

      const [first] = select.options();
      assert.strictEqual(first.kind, "none");
      assert.strictEqual(first.label, "(none)");

      await select.selectNone();

      assert.strictEqual(onChange.lastCall.args[0], null);
    });

    test("caps a multiple selection", async function (assert) {
      await render(
        <template>
          <DSelectGroup @maximum={{1}} @multiple={{true}} @value={{array 10}} />
        </template>
      );
      const select = dSelect();
      await select.open();

      assert
        .dSelect(select)
        .hasDisabledOption(12, "another group can't be added");
    });

    test("is named Group while it holds one, otherwise Groups", async function (assert) {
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
      assert.dSelect().hasAccessibleName(i18n("select_group.group"));
      multiple.value = true;
      await settled();
      assert.dSelect().hasAccessibleName(i18n("select_group.groups"));
      maximum.value = 1;
      await settled();
      assert.dSelect().hasAccessibleName(i18n("select_group.group"));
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

      const select = dSelect();
      assert.dSelect(select).hasCaret("angle-right");
      await select.open();

      assert.dSelect(select).hasCaret("angle-right");
      assert.strictEqual(
        getComputedStyle(select.caretElement()).rotate,
        "90deg",
        "the caret turns to point down"
      );
      assert.strictEqual(
        select.options()[0].label,
        "All groups",
        "the extra option leads the list"
      );

      await select.selectByIndex(0);

      assert.deepEqual(changes, ["*all"]);
    });
  }
);
