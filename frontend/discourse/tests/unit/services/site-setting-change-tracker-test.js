import { getOwner } from "@ember/owner";
import { isTrustedHTML } from "@ember/template";
import { waitUntil } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

function stubHandle(overrides = {}) {
  return {
    setting: "title",
    definition: { type: "string" },
    value: "old",
    pendingValue: "new",
    updateExistingUsers: false,
    requiresConfirmation: false,
    affectsExistingUsers: false,
    requiresReload: false,
    isSaving: false,
    validationMessage: null,
    committed: false,
    rolledBack: false,
    commit() {
      this.committed = true;
      this.value = this.pendingValue;
    },
    rollback() {
      this.rolledBack = true;
    },
    ...overrides,
  };
}

module("Unit | Service | site-setting-change-tracker", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.tracker = getOwner(this).lookup("service:site-setting-change-tracker");
  });

  for (const [saved, pending, warns] of [
    ["all", "fr", true],
    ["fr|ja", "fr", true],
    ["fr", "", true],
    ["fr", "ja", true],
    ["fr", "fr|ja", false],
    ["fr", "all", false],
    ["fr|ja", "ja|fr", false],
    ["en|fr", "fr", false],
    ["en", "", false],
    ["", "ja", false],
  ]) {
    test(`language change from '${saved}' to '${pending}' ${warns ? "warns about fallback" : "needs no warning"}`, async function (assert) {
      this.tracker.siteSettings.default_locale = "en";
      this.tracker.siteSettings.available_locales = [
        { value: "en" },
        { value: "fr" },
        { value: "ja" },
      ];
      const alert = sinon
        .stub(this.tracker.dialog, "alert")
        .callsFake(({ buttons }) => buttons[0].action());

      assert.true(
        await this.tracker.confirmChanges({
          setting: "allowed_user_locales",
          value: saved,
          pendingValue: pending,
        })
      );
      assert.strictEqual(alert.calledOnce, warns);
    });
  }

  test("save sends every dirty setting in one bulk update and commits on success", async function (assert) {
    let body;
    pretender.put("/admin/site_settings/bulk_update.json", (request) => {
      body = request.requestBody;
      return response({ success: "OK" });
    });

    const title = stubHandle();
    const backfilled = stubHandle({
      setting: "default_email_digest_frequency",
      pendingValue: "10080",
      updateExistingUsers: true,
    });

    this.tracker.add(title);
    this.tracker.add(backfilled);

    await this.tracker.save();

    const params = new URLSearchParams(body);
    assert.strictEqual(params.get("settings[title][value]"), "new");
    assert.strictEqual(params.get("settings[title][backfill]"), "false");
    assert.strictEqual(
      params.get("settings[default_email_digest_frequency][value]"),
      "10080"
    );
    assert.strictEqual(
      params.get("settings[default_email_digest_frequency][backfill]"),
      "true"
    );
    assert.true(title.committed);
    assert.true(backfilled.committed);
    assert.false(title.isSaving);
    assert.strictEqual(this.tracker.count, 0);
  });

  for (const [userCount, accept] of [
    [5, true],
    [5, false],
    [0, false],
  ]) {
    // parity: user-defaults.backfill
    test(`a default user preference affecting ${userCount} users ${userCount ? (accept ? "is backfilled when accepted" : "is not backfilled when declined") : "saves without asking"}`, async function (assert) {
      let body;
      pretender.put(
        "/admin/site_settings/default_email_digest_frequency/user_count.json",
        () => response({ user_count: userCount })
      );
      pretender.put("/admin/site_settings/bulk_update.json", (request) => {
        body = new URLSearchParams(request.requestBody);
        return response({ success: "OK" });
      });
      const show = sinon
        .stub(this.tracker.modal, "show")
        .callsFake(async (_, { model }) =>
          model.setUpdateExistingUsers(accept)
        );
      const setting = stubHandle({
        setting: "default_email_digest_frequency",
        pendingValue: "10080",
        affectsExistingUsers: true,
      });
      setting.setUpdateExistingUsers = (value) =>
        (setting.updateExistingUsers = value);
      this.tracker.add(setting);

      await this.tracker.save();

      assert.strictEqual(
        show.called,
        userCount > 0,
        "asks only when users are affected"
      );
      assert.strictEqual(
        body.get("settings[default_email_digest_frequency][backfill]"),
        String(accept)
      );
    });
  }

  for (const [choice, leaves] of [
    ["dismiss", false],
    ["discard", true],
    ["save", true],
  ]) {
    test(`leaving a new navigation page with unsaved changes: ${choice} ${leaves ? "leaves" : "stays"}`, async function (assert) {
      let writes = 0;
      pretender.put("/admin/site_settings/bulk_update.json", () => {
        writes++;
        return response({ success: "OK" });
      });
      const loadPluginPages = sinon.spy(
        this.tracker.adminFeatureToggles,
        "loadPluginPages"
      );
      const title = stubHandle();
      this.tracker.add(title);

      const leaving = this.tracker.confirmLeave();
      const dialog = this.tracker.dialog;
      await waitUntil(() => dialog.show);
      assert.true(isTrustedHTML(dialog.message), "the count is bold");
      if (choice === "dismiss") {
        dialog.hide();
      } else {
        dialog.buttons[choice === "save" ? 0 : 1].action();
        dialog.cancel();
      }

      assert.strictEqual(await leaving, leaves);
      assert.strictEqual(writes, choice === "save" ? 1 : 0);
      assert.strictEqual(
        loadPluginPages.calledOnceWith({ title: "new" }, { leaving: true }),
        choice === "save",
        "a plugin's pages load where the click leads"
      );
      assert.strictEqual(title.rolledBack, choice === "discard");
      assert.strictEqual(this.tracker.count, choice === "dismiss" ? 1 : 0);
    });
  }

  test("leaving a new navigation page stays when the save fails", async function (assert) {
    pretender.put("/admin/site_settings/bulk_update.json", () =>
      response(422, { errors: ["nope"] })
    );
    sinon.stub(this.tracker.dialog, "alert");
    this.tracker.add(stubHandle());

    const leaving = this.tracker.confirmLeave();
    const dialog = this.tracker.dialog;
    await waitUntil(() => dialog.show);
    dialog.buttons[0].action();
    dialog.cancel();

    assert.false(await leaving);
    assert.strictEqual(this.tracker.count, 1);
  });

  test("save announces the saved values", async function (assert) {
    pretender.put("/admin/site_settings/bulk_update.json", () =>
      response({ success: "OK" })
    );
    const saved = sinon.spy();
    this.tracker.appEvents.on("site-settings:saved", saved);
    const loadPluginPages = sinon.spy(
      this.tracker.adminFeatureToggles,
      "loadPluginPages"
    );

    this.tracker.add(stubHandle());
    await this.tracker.save();
    this.tracker.appEvents.off("site-settings:saved", saved);

    assert.true(saved.calledOnceWith({ title: "new" }));
    assert.true(loadPluginPages.calledOnceWith({ title: "new" }));
  });

  test("a save lets a switch that needed setup turn on", async function (assert) {
    const toggles = getOwner(this).lookup("service:admin-feature-toggles");
    toggles.values = { enable_discord_logins: false };
    toggles.needsSetupReasons = { enable_discord_logins: "Add the secret." };
    pretender.put("/admin/site_settings/bulk_update.json", () => response({}));
    pretender.get("/admin/features/setup.json", () =>
      response({ needs_setup: {} })
    );

    this.tracker.add(stubHandle({ setting: "discord_secret" }));
    await this.tracker.save();
    await waitUntil(() => !toggles.needsSetup("enable_discord_logins"));

    assert.strictEqual(toggles.needsSetup("enable_discord_logins"), undefined);
  });

  test("a save moves the switch of the feature it turns on", async function (assert) {
    const toggles = getOwner(this).lookup("service:admin-feature-toggles");
    toggles.values = { enable_badges: false };
    pretender.put("/admin/site_settings/bulk_update.json", () => response({}));

    this.tracker.add(
      stubHandle({
        setting: "enable_badges",
        value: "false",
        pendingValue: "true",
      })
    );
    await this.tracker.save();

    assert.true(toggles.isOn("enable_badges"));
  });

  test("a failed bulk update leaves settings dirty and uncommitted", async function (assert) {
    pretender.put("/admin/site_settings/bulk_update.json", () =>
      response(422, { errors: ["nope"] })
    );

    const title = stubHandle();
    this.tracker.add(title);

    await this.tracker.save();

    assert.false(title.committed);
    assert.false(title.isSaving);
    assert.strictEqual(this.tracker.count, 1);
  });

  test("save refreshes page state for settings that require a reload", async function (assert) {
    pretender.put("/admin/site_settings/bulk_update.json", () =>
      response({ success: "OK" })
    );
    const refreshPage = sinon.stub(this.tracker, "refreshPage");

    const font = stubHandle({
      setting: "base_font",
      pendingValue: "arial",
      requiresReload: true,
    });
    this.tracker.add(font);
    this.tracker.add(stubHandle());

    await this.tracker.save();

    assert.true(
      refreshPage.calledWith({ base_font: "arial" }),
      "refreshes with the committed value of reload-requiring settings only"
    );
  });

  test("discard rolls every dirty setting back", function (assert) {
    const title = stubHandle();
    const description = stubHandle({
      setting: "site_description",
      validationMessage: "stale error",
    });

    this.tracker.add(title);
    this.tracker.add(description);

    this.tracker.discard();

    assert.true(title.rolledBack);
    assert.true(description.rolledBack);
    assert.strictEqual(
      description.validationMessage,
      null,
      "clears validation message on discard"
    );
    assert.strictEqual(this.tracker.count, 0);
  });

  test("bulk save validates all changes before the first confirmation", async function (assert) {
    const alert = sinon
      .stub(this.tracker.dialog, "alert")
      .callsFake(({ buttons }) => buttons[1].action());
    const allowlist = stubHandle({
      setting: "api_key_default_allowed_ips",
      definition: { type: "list", list_type: "ip_address" },
      pendingValue: "192.0.2.1|not-an-ip",
    });
    this.tracker.add(stubHandle({ requiresConfirmation: true }));
    this.tracker.add(allowlist);

    await this.tracker.save();

    assert.false(alert.called, "no earlier setting triggered a confirmation");
    assert.strictEqual(
      allowlist.validationMessage,
      i18n("admin.site_settings.ip_address_list.invalid_entry", {
        entry: "not-an-ip",
      }),
      "flags the invalid entry"
    );
    assert.false(allowlist.isSaving, "does not leave the setting stuck saving");
    assert.strictEqual(this.tracker.count, 2, "keeps both changes pending");
  });

  for (const confirm of [false, true]) {
    test(`bulk save ${confirm ? "submits when confirmed" : "cancels when the dialog is dismissed"}`, async function (assert) {
      let writes = 0;
      pretender.get("/admin/api/keys.json", () =>
        response({ total_keys_using_default: 2 })
      );
      pretender.put("/admin/site_settings/bulk_update.json", () => {
        writes++;
        return response({ success: "OK" });
      });
      const setting = stubHandle({
        setting: "api_key_default_allowed_ips",
        definition: { type: "list", list_type: "ip_address" },
        pendingValue: "192.0.2.1",
        requiresConfirmation: true,
      });
      this.tracker.add(setting);

      const saving = this.tracker.save();
      const dialog = this.tracker.dialog;
      await waitUntil(() => dialog.show);
      if (confirm) {
        await dialog.buttons[0].action();
      }
      dialog.hide();
      await waitUntil(() => !setting.isSaving);
      await saving;

      assert.strictEqual(
        writes,
        confirm ? 1 : 0,
        "only confirmation sends the update"
      );
      assert.strictEqual(
        setting.committed,
        confirm,
        "only confirmation commits the setting"
      );
      assert.strictEqual(
        this.tracker.count,
        confirm ? 0 : 1,
        "a dismissed draft remains pending"
      );
    });
  }

  test("IP confirmation uses the full affected count or falls back without using visible rows", async function (assert) {
    let count = 0;
    pretender.get("/admin/api/keys.json", ({ queryParams }) => {
      assert.deepEqual(
        queryParams,
        { uses_default: "true", limit: "0" },
        "requests only the count"
      );
      return count === null
        ? response(500, {})
        : response({ total_rows_keys: 0, total_keys_using_default: count });
    });
    const alert = sinon
      .stub(this.tracker.dialog, "alert")
      .callsFake(({ buttons }) => buttons[0].action());
    const setting = "api_key_default_allowed_ips";

    assert.true(
      await this.tracker.confirmChanges({ setting, pendingValue: "192.0.2.1" }),
      "allows saving when no active keys use the default"
    );
    assert.false(alert.called, "skips confirmation for an unused default");

    for (const [pendingValue, total, prompt] of [
      ["", 1, "clear_with_count"],
      ["0.0.0.0/0|::/0", 3, "open_with_count"],
      ["192.0.2.1", 3, "prompt_with_count"],
      ["192.0.2.1", undefined, "prompt"],
      ["", null, "clear"],
    ]) {
      count = total;
      await this.tracker.confirmChanges({ setting, pendingValue });
      assert.strictEqual(
        alert.lastCall.args[0].message,
        i18n(
          `admin.site_settings.requires_confirmation_messages.${setting}.${prompt}`,
          { count }
        ),
        prompt
      );
    }
  });
});
