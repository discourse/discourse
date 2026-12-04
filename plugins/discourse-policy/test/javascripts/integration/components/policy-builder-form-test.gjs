import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { AUTO_GROUPS } from "discourse/lib/constants";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/d-select-helper";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import { i18n } from "discourse-i18n";
import PolicyBuilderForm from "discourse/plugins/discourse-policy/discourse/components/policy-builder-form";

module(
  "Discourse Policy | Integration | Component | PolicyBuilderForm",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.site = this.owner.lookup("service:site");
      this.site.groups = [
        AUTO_GROUPS.everyone,
        AUTO_GROUPS.admins,
        AUTO_GROUPS.moderators,
        AUTO_GROUPS.staff,
        AUTO_GROUPS.trust_level_0,
        { id: 100, name: "team" },
      ];

      this.data = { reminder: null, version: 1 };
      this.onRegisterApi = (api) => (this.formApi = api);
      this.onSubmit = (data) => (this.submittedData = data);
    });

    test("submits form data", async function (assert) {
      await render(
        <template>
          <PolicyBuilderForm
            @data={{this.data}}
            @onRegisterApi={{this.onRegisterApi}}
            @onSubmit={{this.onSubmit}}
          />
        </template>
      );

      const groupsChooser = selectKit(
        ".policy-builder-form__groups .group-chooser"
      );
      await groupsChooser.expand();
      await groupsChooser.selectRowByValue("admins");

      await fillIn("input[name='version']", "1");
      await fillIn("input[name='renew']", "1");
      await fillIn("input[name='renewStart']", "2022-06-07");

      const reminderChooser = selectKit(".combo-box");
      assert
        .dom(reminderChooser.header().el())
        .hasText(
          i18n("discourse_policy.builder.reminder.no_reminder"),
          "should be set by default"
        );

      await reminderChooser.expand();
      await reminderChooser.selectRowByValue("weekly");

      await fillIn("input[name='accept']", "foo");
      await fillIn("input[name='revoke']", "bar");

      const addGroupsChooser = selectKit(
        ".policy-builder-form__add-users-to-group .group-chooser"
      );
      await addGroupsChooser.expand();
      assert
        .dom(addGroupsChooser.rowByValue("moderators").el())
        .doesNotExist("automatic groups are not listed");
      await addGroupsChooser.selectRowByValue("team");

      await click("input[name='private']");
      await this.formApi.submit();

      assert.deepEqual(this.submittedData, {
        groups: "admins",
        version: 1,
        renew: 1,
        renewStart: "2022-06-07",
        reminder: "weekly",
        accept: "foo",
        revoke: "bar",
        addUsersToGroup: "team",
        private: true,
      });
    });

    test("with the new select controls, submits the picked group names", async function (assert) {
      this.siteSettings.enable_new_select_controls = true;
      this.data = { groups: "admins", reminder: null, version: 1 };

      await render(
        <template>
          <PolicyBuilderForm
            @data={{this.data}}
            @onRegisterApi={{this.onRegisterApi}}
            @onSubmit={{this.onSubmit}}
          />
        </template>
      );

      const groups = dSelect(".policy-builder-form__groups .d-select");
      await groups.open();
      assert
        .dom(".d-select__option[data-name='everyone']")
        .doesNotExist("everyone is not offered");
      await groups.selectByName("team");
      await groups.close();

      const addGroups = dSelect(
        ".policy-builder-form__add-users-to-group .d-select"
      );
      await addGroups.open();
      assert
        .dom(".d-select__option[data-name='moderators']")
        .doesNotExist("automatic groups are not offered");
      await addGroups.selectByName("team");
      await addGroups.close();

      await fillIn("input[name='accept']", "foo");
      await fillIn("input[name='revoke']", "bar");
      await this.formApi.submit();

      assert.strictEqual(this.submittedData.groups, "admins,team");
      assert.strictEqual(this.submittedData.addUsersToGroup, "team");
    });

    test("with the new select controls, submits the picked reminder", async function (assert) {
      this.siteSettings.enable_new_select_controls = true;
      this.data = { groups: "admins", reminder: null, version: 1 };

      await render(
        <template>
          <PolicyBuilderForm
            @data={{this.data}}
            @onRegisterApi={{this.onRegisterApi}}
            @onSubmit={{this.onSubmit}}
          />
        </template>
      );

      const field = ".form-kit__field[data-name='reminder'] .d-select";
      const reminder = dSelect(field);
      assert
        .dSelect(field)
        .hasLabel(i18n("discourse_policy.builder.reminder.no_reminder"));

      await reminder.select("weekly");
      assert
        .dSelect(field)
        .hasLabel(i18n("discourse_policy.builder.reminder.weekly"));
      await this.formApi.submit();
      assert.strictEqual(this.submittedData.reminder, "weekly");

      await reminder.open();
      await click("[role='option'].--none");
      await this.formApi.submit();
      assert.strictEqual(this.submittedData.reminder, null);
    });

    test("does not submit invalid form data", async function (assert) {
      this.data = { version: 1 };
      this.onSubmit = () => (this.submitted = true);
      this.submitted = false;

      await render(
        <template>
          <PolicyBuilderForm
            @data={{this.data}}
            @onRegisterApi={{this.onRegisterApi}}
            @onSubmit={{this.onSubmit}}
          />
        </template>
      );

      await this.formApi.submit();

      assert.false(this.submitted, "onSubmit is not called");
    });
  }
);
