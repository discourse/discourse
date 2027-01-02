import { getOwner } from "@ember/owner";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import SiteSetting from "discourse/admin/models/site-setting";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

function build(attrs) {
  return SiteSetting.create({
    setting: "x",
    value: "",
    type: "integer",
    ...attrs,
  });
}

module("Unit | Service | admin-site-setting-store", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.store = getOwner(this).lookup("service:admin-site-setting-store");
  });

  test("load fetches settings by filter and registers them", async function (assert) {
    pretender.get("/admin/config/site_settings.json", (request) => {
      const { queryParams } = request;
      assert.deepEqual(
        [queryParams["filter_names[]"] ?? queryParams.filter_names].flat(),
        ["title"]
      );
      return response({
        site_settings: [{ setting: "title", value: "Hi", type: "string" }],
      });
    });

    const [title] = await this.store.load({ filter_names: ["title"] });

    assert.true(title instanceof SiteSetting);
    assert.strictEqual(this.store.get("title"), title);
  });

  test("list dependencies require at least one choice", function (assert) {
    const parent = build({
      setting: "allowed_user_locales",
      type: "list",
      value: "all",
    });
    const child = build({
      setting: "set_locale_from_cookie",
      depends_on: ["allowed_user_locales"],
    });
    this.store.register([parent, child]);

    assert.true(this.store.dependenciesSatisfied(child));
    parent.buffered.set("value", "fr|ja");
    assert.true(this.store.dependenciesSatisfied(child));
    parent.buffered.set("value", "");
    assert.false(this.store.dependenciesSatisfied(child));
  });

  test("a boolean dependency uses the client value when the parent is absent", function (assert) {
    const siteSettings = this.owner.lookup("service:site-settings");
    const setting = build({ depends_on: ["parent_flag"] });

    siteSettings.parent_flag = "false";
    assert.false(
      this.store.dependenciesSatisfied(setting),
      "rejects a false client value"
    );

    siteSettings.parent_flag = "true";
    assert.true(
      this.store.dependenciesSatisfied(setting),
      "accepts a true client value"
    );
  });

  test("a list dependency uses the client value when the parent is absent", function (assert) {
    const siteSettings = this.owner.lookup("service:site-settings");
    const setting = build({ depends_on: ["parent_list"] });

    siteSettings.parent_list = "all";
    assert.true(this.store.dependenciesSatisfied(setting));

    siteSettings.parent_list = "";
    assert.false(this.store.dependenciesSatisfied(setting));
  });

  module("isVisible", function () {
    test("uses the site-wide rollout for an admin outside the audience", function (assert) {
      this.owner.lookup("service:site-settings").mobile_footer_navigation =
        false;
      const setting = build({
        setting: "mobile_footer_navigation_tabs",
        depends_on: ["mobile_footer_navigation"],
        depends_on_values: { mobile_footer_navigation: ["true"] },
        depends_on_upcoming_change_values: { mobile_footer_navigation: true },
        depends_behavior: "hidden",
      });
      this.store.register([setting]);

      assert.true(
        this.store.isVisible(setting),
        "shows the picker to the admin"
      );
      assert.true(
        this.store.dependenciesSatisfied(setting),
        "allows the admin to edit it"
      );
    });

    test("follows a hidden client setting absent from the admin response", function (assert) {
      const siteSettings = this.owner.lookup("service:site-settings");
      siteSettings.mobile_footer_navigation = false;
      const setting = build({
        setting: "mobile_footer_navigation_tabs",
        depends_on: ["mobile_footer_navigation"],
        depends_on_values: { mobile_footer_navigation: [true] },
        depends_behavior: "hidden",
      });
      this.store.register([setting]);

      assert.false(
        this.store.isVisible(setting),
        "hides the setting while the experiment is off"
      );
      siteSettings.mobile_footer_navigation = true;
      assert.true(
        this.store.isVisible(setting),
        "shows the setting when the experiment is on"
      );
      siteSettings.mobile_footer_navigation = false;
      assert.false(
        this.store.isVisible(setting),
        "hides the setting when the experiment is turned off again"
      );
    });

    test("non-hidden settings are always visible", function (assert) {
      const s = build({ depends_behavior: null });
      this.store.register([s]);
      assert.true(this.store.isVisible(s));
      assert.true(this.store.isVisible(s, "anything"));
    });

    test("hidden + revealed is visible", function (assert) {
      const parent = build({ setting: "parent", value: "true" });
      const child = build({
        setting: "child",
        depends_on: ["parent"],
        depends_behavior: "hidden",
      });
      this.store.register([parent, child]);
      assert.true(this.store.isVisible(child));
    });

    test("hidden + unrevealed is not visible without a matching filter", function (assert) {
      const s = build({
        setting: "voting_limit",
        depends_on: ["parent"],
        depends_behavior: "hidden",
      });
      this.store.register([build({ setting: "parent", value: "false" }), s]);
      assert.false(this.store.isVisible(s));
      assert.false(this.store.isVisible(s, ""));
      assert.false(this.store.isVisible(s, "voting"));
    });

    test("hidden + unrevealed is visible when filter matches name exactly", function (assert) {
      const s = build({
        setting: "voting_limit",
        depends_on: ["parent"],
        depends_behavior: "hidden",
      });
      this.store.register([build({ setting: "parent", value: "false" }), s]);
      assert.true(this.store.isVisible(s, "voting_limit"));
      assert.true(this.store.isVisible(s, "voting limit"), "spaces normalize");
      assert.true(
        this.store.isVisible(s, " VOTING_LIMIT "),
        "case + whitespace"
      );
    });

    test("hidden value-dependent settings are visible only when the parent has a matching value", function (assert) {
      const parent = build({ setting: "category_scope", value: "public" });
      const child = build({
        setting: "highlight_categories",
        depends_on: ["category_scope"],
        depends_on_values: {
          category_scope: ["include", "exclude"],
        },
        depends_behavior: "hidden",
      });
      this.store.register([parent, child]);

      assert.false(this.store.isVisible(child));

      parent.buffered.set("value", "include");
      assert.true(this.store.isVisible(child));

      parent.buffered.set("value", "public");
      assert.false(
        this.store.isVisible(child),
        "the dependent setting is hidden again when the parent value no longer matches"
      );
    });

    test("inline dependent settings are hidden from the top-level list", function (assert) {
      const child = build({
        setting: "highlight_categories",
        depends_on: ["category_scope"],
        depends_on_values: {
          category_scope: ["include"],
        },
        depends_behavior: "hidden",
        dependent_setting_display: "inline",
      });
      this.store.register([
        build({ setting: "category_scope", value: "include" }),
        child,
      ]);

      assert.false(this.store.isVisible(child));
      assert.false(this.store.isVisible(child, "highlight_categories"));
    });
  });

  test("a shown setting whose parent is off is not in effect; a hidden one never is", function (assert) {
    const parent = build({ setting: "parent", type: "bool", value: "false" });
    const shown = build({ setting: "shown", depends_on: ["parent"] });
    const hidden = build({
      setting: "hidden",
      depends_on: ["parent"],
      depends_behavior: "hidden",
    });
    this.store.register([parent, shown, hidden, build({ setting: "free" })]);

    assert.true(this.store.isNotInEffect(shown));
    assert.false(this.store.isNotInEffect(hidden));
    assert.false(this.store.isNotInEffect(this.store.get("free")));

    parent.set("value", "true");
    assert.false(this.store.isNotInEffect(shown));
  });

  module("inlineDependentSettings", function () {
    test("returns matching inline dependents for a setting", function (assert) {
      const parent = build({ setting: "category_scope", value: "public" });
      const child = build({
        setting: "highlight_categories",
        depends_on: ["category_scope"],
        depends_on_values: {
          category_scope: ["include"],
        },
        depends_behavior: "hidden",
        dependent_setting_display: "inline",
      });
      const separateChild = build({
        setting: "separate_categories",
        depends_on: ["category_scope"],
        depends_on_values: {
          category_scope: ["include"],
        },
        depends_behavior: "hidden",
      });
      this.store.register([parent, child, separateChild]);

      assert.deepEqual(this.store.inlineDependentSettings(parent), []);

      parent.buffered.set("value", "include");
      assert.deepEqual(this.store.inlineDependentSettings(parent), [child]);
    });
  });

  module("register", function () {
    test("populates byName and latches revealed from parent values", function (assert) {
      const parent = build({ setting: "parent_flag", value: "true" });
      const revealed = build({
        setting: "revealed_child",
        depends_on: ["parent_flag"],
        depends_behavior: "hidden",
      });
      const hidden = build({
        setting: "hidden_child",
        depends_on: ["off_flag"],
        depends_behavior: "hidden",
      });
      this.store.register([
        parent,
        revealed,
        hidden,
        build({ setting: "off_flag", value: "false" }),
      ]);

      assert.strictEqual(this.store.get("parent_flag"), parent);
      assert.true(this.store.isRevealed(revealed));
      assert.false(this.store.isRevealed(hidden));
    });

    test("revealed is true when a parent is missing from the store", function (assert) {
      const orphan = build({
        setting: "orphan",
        depends_on: ["missing_parent"],
        depends_behavior: "hidden",
      });
      this.store.register([orphan]);

      assert.true(this.store.isRevealed(orphan));
    });

    test("multi-parent: revealed only if all parents are truthy", function (assert) {
      const allOn = build({
        setting: "all_on",
        depends_on: ["a", "b"],
        depends_behavior: "hidden",
      });
      const oneOff = build({
        setting: "one_off",
        depends_on: ["a", "b"],
        depends_behavior: "hidden",
      });
      this.store.register([
        build({ setting: "a", value: "true" }),
        build({ setting: "b", value: "true" }),
        allOn,
        oneOff,
      ]);
      assert.true(this.store.isRevealed(allOn));

      this.store.register([
        build({ setting: "a", value: "true" }),
        build({ setting: "b", value: "false" }),
        oneOff,
      ]);
      assert.false(this.store.isRevealed(oneOff));
    });

    test("value-dependent settings are not latched as revealed", function (assert) {
      const parent = build({ setting: "scope", value: "include" });
      const child = build({
        setting: "categories",
        depends_on: ["scope"],
        depends_on_values: {
          scope: ["include"],
        },
        depends_behavior: "hidden",
      });
      this.store.register([parent, child]);

      assert.true(this.store.isRevealed(child));

      parent.buffered.set("value", "public");
      assert.false(this.store.isRevealed(child));
    });
  });

  module("reveal", function () {
    test("reveals hidden-type dependents only", function (assert) {
      const hidden = build({
        setting: "child_a",
        depends_on: ["flag"],
        depends_behavior: "hidden",
      });
      const plain = build({
        setting: "child_b",
        depends_on: ["flag"],
      });
      const unrelated = build({
        setting: "child_c",
        depends_on: ["other"],
        depends_behavior: "hidden",
      });
      this.store.register([
        build({ setting: "flag", value: "false" }),
        build({ setting: "other", value: "false" }),
        hidden,
        plain,
        unrelated,
      ]);

      this.store.reveal("flag");

      assert.true(this.store.isRevealed(hidden), "hidden dependent revealed");
      assert.false(
        this.store.isRevealed(plain),
        "non-hidden dependent untouched"
      );
      assert.false(
        this.store.isRevealed(unrelated),
        "unrelated dependent untouched"
      );
    });
  });
});
