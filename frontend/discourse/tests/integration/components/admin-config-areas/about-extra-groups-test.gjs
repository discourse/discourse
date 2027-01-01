import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AboutExtraGroups from "discourse/admin/components/admin-config-area-cards/about/extra-groups";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import selectKit from "discourse/tests/helpers/select-kit-helper";

function extraGroupsSettings(groups) {
  return {
    aboutPageExtraGroups: { value: groups },
    aboutPageExtraGroupsInitialMembers: { value: 6 },
    aboutPageExtraGroupsOrder: { value: "alphabetically", choices: [] },
    aboutPageExtraGroupsShowDescription: { value: "false" },
  };
}

module(
  "Integration | Component | AdminConfigAreaCards | About | ExtraGroups",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.owner.lookup("service:site").groups = [
        { id: 0, name: "everyone" },
        { id: 10, name: "support" },
        { id: 11, name: "design" },
      ];

      this.saved = null;
      pretender.put("/admin/config/about.json", (request) => {
        this.saved = parsePostData(request.requestBody);
        return response({});
      });
    });

    // parity: about.extra-groups.empty-setting-holds-saves-no
    test("an empty setting holds and saves no groups", async function (assert) {
      const extraGroups = extraGroupsSettings("");
      const noop = () => {};

      await render(
        <template>
          <AboutExtraGroups
            @extraGroups={{extraGroups}}
            @setGlobalSavingStatus={{noop}}
          />
        </template>
      );

      assert.strictEqual(
        selectKit(".group-chooser").header().value(),
        null,
        "no group is picked"
      );

      await formKit().submit();

      assert.strictEqual(
        this.saved.extra_groups.groups,
        "",
        "the setting stays empty"
      );
    });

    // parity: about.extra-groups.group-picked-empty-setting-saved
    test("a group picked from an empty setting is saved alone", async function (assert) {
      const extraGroups = extraGroupsSettings("");
      const noop = () => {};

      await render(
        <template>
          <AboutExtraGroups
            @extraGroups={{extraGroups}}
            @setGlobalSavingStatus={{noop}}
          />
        </template>
      );

      const chooser = selectKit(".group-chooser");
      await chooser.expand();
      await chooser.selectRowByValue(11);
      await formKit().submit();

      assert.strictEqual(
        this.saved.extra_groups.groups,
        "11",
        "only the picked group is saved"
      );
    });

    // parity: about.extra-groups.saved-groups-kept
    test("saved groups are kept", async function (assert) {
      const extraGroups = extraGroupsSettings("10|11");
      const noop = () => {};

      await render(
        <template>
          <AboutExtraGroups
            @extraGroups={{extraGroups}}
            @setGlobalSavingStatus={{noop}}
          />
        </template>
      );

      await formKit().submit();

      assert.strictEqual(
        this.saved.extra_groups.groups,
        "10|11",
        "both groups are saved"
      );
    });

    // parity: about.extra-groups.refused
    test("a refused change says why and can be saved again", async function (assert) {
      pretender.put("/admin/config/about.json", () =>
        response(422, { errors: ["Too many groups"] })
      );
      const extraGroups = extraGroupsSettings("10");
      const setSaving = (saving) => assert.step(`saving ${saving}`);
      await render(
        <template>
          <AboutExtraGroups
            @extraGroups={{extraGroups}}
            @setGlobalSavingStatus={{setSaving}}
          />
          <DialogHolder />
        </template>
      );
      await formKit().submit();

      assert.dom(".dialog-body").includesText("Too many groups");
      assert.verifySteps(["saving true", "saving false"]);
    });
  }
);
