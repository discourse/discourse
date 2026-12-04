import { click, fillIn, getRootElement, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/d-select-helper";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { i18n } from "discourse-i18n";
import ChannelPrivacyModal from "../../discourse/components/modal/channel-privacy.gjs";
import CreateChannelModal from "../../discourse/components/modal/create-channel.gjs";

const GROUPS = [
  { id: 41, name: "night_riders", full_name: "Night riders" },
  { id: 42, name: "stargazers" },
];
const SECTION = "[data-name='section'] .d-select";
const GROUP = "[data-name='groupIds'] .d-select";
const noop = () => {};

module("Integration | Concord | channel modals", function (hooks) {
  setupRenderingTest(hooks, { stubRouter: true });

  hooks.beforeEach(function () {
    this.siteSettings.enable_new_select_controls = true;
    this.owner.lookup("service:modal").containerElement = getRootElement();
    this.owner.lookup("service:router").transitionTo = noop;
  });

  test("creates a channel in a typed section, for the picked groups", async function (assert) {
    let created;
    const added = [];
    const model = {
      creator: {
        types: ["forum"],
        groups: GROUPS,
        create(data) {
          created = data;
          return { key: "forum-1", route: "discovery", models: [] };
        },
      },
      sidebarSections: {
        canEdit: true,
        sections: [{ name: "Rides" }],
        names: ["Rides"],
        addChannel: (...args) => added.push(args),
      },
      sectionIndex: 0,
    };

    await render(
      <template>
        <CreateChannelModal @closeModal={{noop}} @model={{model}} />
      </template>
    );

    assert.dom(".select-kit").doesNotExist();
    assert.dSelect(SECTION).hasLabel("Rides");

    await dSelect(SECTION).search("Gaming");
    await click("[role='option'].--create");
    assert.dSelect(SECTION).hasLabel("Gaming", "a new name can be held");

    await fillIn("input[name='name']", "secret-plans");
    await formKit().field("isPrivate").toggle();
    await dSelect(GROUP).select(41);
    await dSelect(GROUP).close();
    await click(".d-modal__footer .btn-primary");

    assert.strictEqual(created.section, "Gaming");
    assert.deepEqual(created.groupIds, [41]);
    assert.deepEqual(added, [["Gaming", "forum-1"]]);
  });

  test("a channel can be left out of every section", async function (assert) {
    const model = {
      creator: { types: ["forum"], groups: GROUPS },
      sidebarSections: {
        canEdit: true,
        sections: [{ name: "Rides" }],
        names: ["Rides"],
      },
      sectionIndex: 0,
    };

    await render(
      <template>
        <CreateChannelModal @closeModal={{noop}} @model={{model}} />
      </template>
    );
    await dSelect(SECTION).clear();

    assert
      .dom(`${SECTION} [role='combobox']`)
      .hasAttribute(
        "placeholder",
        i18n(themePrefix("create_channel.no_section"))
      );
  });

  test("offers only the groups a channel's parent allows", async function (assert) {
    let saved;
    const model = {
      name: "secret-plans",
      groups: [...GROUPS, { id: 43, name: "goths" }],
      privacy: {
        kind: "forum",
        load: () => ({
          isPrivate: true,
          groupIds: [41],
          required: [{ id: 43, name: "goths" }],
        }),
        save: (data) => {
          saved = data;
        },
      },
    };

    await render(
      <template>
        <ChannelPrivacyModal @closeModal={{noop}} @model={{model}} />
      </template>
    );

    assert.dom(".select-kit").doesNotExist();
    assert.dom(`${GROUP} .d-select__chip`).exists({ count: 1 });

    await dSelect(GROUP).open();
    assert.dSelect(GROUP).hasOptions([41, 42]);

    await dSelect(GROUP).select(42);
    await dSelect(GROUP).close();
    await click(".d-modal__footer .btn-primary");

    assert.deepEqual(saved.groupIds, [41, 42]);
  });
});
