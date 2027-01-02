import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureUpcomingChange from "discourse/admin/components/admin-feature-upcoming-change";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

const CHECKBOX = ".admin-feature-upcoming-change input[type='checkbox']";
const SAVE = ".admin-feature-upcoming-change .btn-primary";

const change = (overrides = {}) => ({
  setting: "discourse_rewind_enabled",
  humanized_name: "Discourse rewind enabled",
  description: "Enable Discourse Rewind for a fun end-of-year summary.",
  value: false,
  groups: "",
  upcoming_change: {
    status: "alpha",
    enabled_for: "no_one",
    allow_enabled_for: ["logged_in_users"],
    learn_more_url: "https://meta.discourse.org/t/-/418257",
  },
  ...overrides,
});

module(
  "Integration | Component | AdminFeatureUpcomingChange",
  function (hooks) {
    setupRenderingTest(hooks);

    test("shows the change as one card with its checkbox and announcement", async function (assert) {
      pretender.get("/admin/config/upcoming-changes", ({ queryParams }) => {
        assert.step(queryParams.filter_statuses);
        return response({
          upcoming_changes: [change({ setting: "other_change" }), change()],
        });
      });

      await render(
        <template>
          <AdminFeatureUpcomingChange
            @heading="admin.upcoming_changes.title"
            @setting="discourse_rewind_enabled"
          />
        </template>
      );

      assert
        .dom(".admin-feature-upcoming-change")
        .exists({ count: 1 })
        .hasAttribute("data-setting", "discourse_rewind_enabled");
      assert
        .dom(".admin-config-area-card__title")
        .hasText(i18n("admin.upcoming_changes.title"));
      assert.dom(".form-kit").includesText("fun end-of-year summary");
      assert
        .dom(".admin-feature-upcoming-change__learn-more")
        .hasText(i18n("admin.new_navigation.upcoming_change.learn_more"))
        .hasAttribute("href", "https://meta.discourse.org/t/-/418257")
        .hasAttribute("target", "_blank");
      assert.dom(CHECKBOX).isNotChecked();
      assert.verifySteps(
        ["experimental,alpha,beta,stable"],
        "asks for the changes the Upcoming changes page lists"
      );
    });

    test("turns the change on for the audience it's locked to, and off", async function (assert) {
      pretender.get("/admin/config/upcoming-changes", () =>
        response({ upcoming_changes: [change()] })
      );
      pretender.put("/admin/config/upcoming-changes/toggle", (request) => {
        assert.step(request.requestBody);
        return response({ success: "OK" });
      });

      await render(
        <template>
          <AdminFeatureUpcomingChange @setting="discourse_rewind_enabled" />
        </template>
      );
      assert
        .dom(".admin-config-area-card__title")
        .hasText("Discourse rewind enabled", "falls back to the change's name");

      await click(CHECKBOX);
      assert.verifySteps([], "saves with the form");
      await click(SAVE);
      assert.dom(CHECKBOX).isChecked();

      await click(CHECKBOX);
      await click(SAVE);
      assert.dom(CHECKBOX).isNotChecked();

      assert.verifySteps([
        JSON.stringify({
          enabled: true,
          setting_name: "discourse_rewind_enabled",
          group_names: [],
        }),
        JSON.stringify({
          enabled: false,
          setting_name: "discourse_rewind_enabled",
        }),
      ]);
    });

    test("keeps the groups of a change scoped to groups", async function (assert) {
      pretender.get("/admin/config/upcoming-changes", () =>
        response({
          upcoming_changes: [
            change({
              groups: "trust_level_2",
              upcoming_change: {
                enabled_for: "no_one",
                allow_enabled_for: ["specific_groups", "staff"],
              },
            }),
          ],
        })
      );
      pretender.put("/admin/config/upcoming-changes/toggle", (request) => {
        assert.step(request.requestBody);
        return response({ success: "OK" });
      });

      await render(
        <template>
          <AdminFeatureUpcomingChange @setting="discourse_rewind_enabled" />
        </template>
      );
      assert
        .dom(".admin-feature-upcoming-change__learn-more")
        .doesNotExist("without an announcement there's no link");

      await click(CHECKBOX);
      await click(SAVE);
      assert.verifySteps([
        JSON.stringify({
          enabled: true,
          setting_name: "discourse_rewind_enabled",
        }),
      ]);
    });

    test("says why when the change can't be saved", async function (assert) {
      pretender.get("/admin/config/upcoming-changes", () =>
        response({ upcoming_changes: [change()] })
      );
      pretender.put("/admin/config/upcoming-changes/toggle", () =>
        response(422, { errors: ["Not allowed"] })
      );

      await render(
        <template>
          <DialogHolder />
          <AdminFeatureUpcomingChange @setting="discourse_rewind_enabled" />
        </template>
      );
      await click(CHECKBOX);
      await click(SAVE);

      assert.dom(".dialog-body").includesText("Not allowed");
    });

    test("says so when the change can't load, and tries again", async function (assert) {
      pretender.get("/admin/config/upcoming-changes", () => response(500, {}));
      await render(
        <template>
          <AdminFeatureUpcomingChange @setting="discourse_rewind_enabled" />
        </template>
      );
      assert.dom(".admin-load-error").exists();

      pretender.get("/admin/config/upcoming-changes", () =>
        response({ upcoming_changes: [change()] })
      );
      await click(".admin-load-error .btn-primary");
      assert.dom(CHECKBOX).exists();
    });

    test("shows nothing for a change the site doesn't list", async function (assert) {
      pretender.get("/admin/config/upcoming-changes", () =>
        response({ upcoming_changes: [change({ setting: "other_change" })] })
      );

      await render(
        <template>
          <AdminFeatureUpcomingChange @setting="discourse_rewind_enabled" />
        </template>
      );

      assert.dom(".admin-feature-upcoming-change").doesNotExist();
    });
  }
);
