import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminBadgeGroupings from "discourse/admin/components/admin-badge-groupings";
import DMenus from "discourse/float-kit/components/d-menus";
import Badge from "discourse/models/badge";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { moveVia } from "discourse/tests/helpers/ui-kit/reorderable-list-helper";
import { i18n } from "discourse-i18n";

const grouping = (key) =>
  `.admin-badge-groupings__grouping[data-reorderable-key="${key}"]`;
const badgeToggle = (name) =>
  `.admin-badge-groupings__badge-toggle:has([data-badge-name="${name}"])`;

module("Integration | Component | AdminBadgeGroupings", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.groupings = [
      { id: 1, name: "Getting Started", system: true },
      { id: 5, name: "Other", system: true },
      { id: 6, name: "Custom", system: false },
    ];
    this.badges = [
      { id: 10, name: "Welcome", icon: "certificate", badge_grouping_id: 1 },
      { id: 11, name: "Helper", icon: "certificate", badge_grouping_id: 6 },
    ];
    this.renderEditor = () =>
      render(
        <template>
          <DMenus />
          <AdminBadgeGroupings
            @badges={{this.badges}}
            @groupings={{this.groupings}}
          />
        </template>
      );
  });

  test("lists each grouping with its badges", async function (assert) {
    await this.renderEditor();

    assert.dom(".admin-badge-groupings__grouping").exists({ count: 3 });
    assert
      .dom(`${grouping("grouping-1")} .badge-display-name`)
      .hasText("Welcome");
    assert
      .dom(`${grouping("grouping-6")} .badge-display-name`)
      .hasText("Helper");
    assert
      .dom(`${grouping("grouping-5")} .admin-badge-groupings__empty`)
      .exists();
    assert.dom(".admin-badge-groupings__save").isDisabled();
  });

  test("a grouping's header shows and hides its badges", async function (assert) {
    await this.renderEditor();
    const toggle = `${grouping("grouping-1")} .admin-badge-groupings__collapse`;
    const body = `${grouping("grouping-1")} .admin-badge-groupings__body`;

    assert
      .dom(toggle)
      .hasAria("expanded", "true")
      .hasAria("controls", "admin-badge-groupings-grouping-1")
      .hasAria("label", "Collapse Getting Started");
    assert.dom(body).hasAttribute("id", "admin-badge-groupings-grouping-1");

    await click(toggle);
    assert.dom(toggle).hasAria("expanded", "false");
    assert.dom(body).hasClass("--collapsed").hasAria("hidden", "true");
    assert.dom(`${body} .admin-badge-groupings__badge`).isNotVisible();
    assert
      .dom(`${grouping("grouping-1")} .admin-badge-groupings__count`)
      .hasText("1", "the count stays visible");

    await click(toggle);
    assert.dom(toggle).hasAria("expanded", "true");
    assert.dom(`${body} .admin-badge-groupings__badge`).isVisible();
  });

  test("collapse all, then expand all", async function (assert) {
    await this.renderEditor();
    const toggleAll = ".admin-badge-groupings__toggle-all";

    await click(toggleAll);
    assert.dom(".admin-badge-groupings__body.--collapsed").exists({ count: 3 });
    assert
      .dom(toggleAll)
      .hasAttribute("title", i18n("sidebar.expand_all_sections"));

    await click(`${grouping("grouping-6")} .admin-badge-groupings__collapse`);
    await click(toggleAll);
    assert.dom(".admin-badge-groupings__body.--collapsed").doesNotExist();
    assert
      .dom(toggleAll)
      .hasAttribute("title", i18n("sidebar.collapse_all_sections"));
  });

  test("a badge moved into a collapsed grouping expands it", async function (assert) {
    await this.renderEditor();

    await click(`${grouping("grouping-1")} .admin-badge-groupings__collapse`);
    await moveVia("11", "list", grouping("grouping-6"));

    assert
      .dom(`${grouping("grouping-1")} .admin-badge-groupings__collapse`)
      .hasAria("expanded", "true");
    assert
      .dom(`${grouping("grouping-1")} .admin-badge-groupings__badge`)
      .exists({ count: 2 });
  });

  test("system groupings can't be renamed or deleted", async function (assert) {
    await this.renderEditor();

    assert
      .dom(`${grouping("grouping-1")} .admin-badge-groupings__rename`)
      .doesNotExist();
    assert
      .dom(`${grouping("grouping-1")} .d-reorderable-list__remove`)
      .doesNotExist();
    assert
      .dom(`${grouping("grouping-6")} .admin-badge-groupings__rename`)
      .exists();
    assert
      .dom(`${grouping("grouping-6")} .d-reorderable-list__remove`)
      .exists();
  });

  test("a badge moved to another grouping is saved after the groupings", async function (assert) {
    pretender.post("/admin/badges/badge_groupings", (request) => {
      assert.step(decodeURIComponent(request.requestBody).replaceAll("+", " "));
      return response({ badge_groupings: this.groupings });
    });
    pretender.put("/admin/badges/11", (request) => {
      assert.step(request.requestBody);
      return response({ badge: {} });
    });
    await this.renderEditor();

    await moveVia("11", "list", grouping("grouping-6"));
    assert
      .dom(`${grouping("grouping-1")} .admin-badge-groupings__badge`)
      .exists({ count: 2 });

    await click(".admin-badge-groupings__save");
    assert.verifySteps([
      "ids[]=1&ids[]=5&ids[]=6&names[]=Getting Started&names[]=Other&names[]=Custom",
      "badge_grouping_id=1",
    ]);
    assert.dom(".admin-badge-groupings__save").isDisabled();
  });

  // parity: badges.groupings.reorder
  test("reordered groupings are saved in their new order", async function (assert) {
    pretender.post("/admin/badges/badge_groupings", (request) => {
      assert.step(decodeURIComponent(request.requestBody).replaceAll("+", " "));
      const [first, ...rest] = this.groupings;
      return response({ badge_groupings: [rest[0], first, rest[1]] });
    });
    await this.renderEditor();

    await moveVia("grouping-1", "down");
    await click(".admin-badge-groupings__save");

    assert.verifySteps([
      "ids[]=5&ids[]=1&ids[]=6&names[]=Other&names[]=Getting Started&names[]=Custom",
    ]);
  });

  test("a new grouping is saved with its name", async function (assert) {
    pretender.post("/admin/badges/badge_groupings", (request) => {
      assert.step(decodeURIComponent(request.requestBody).replaceAll("+", " "));
      return response({
        badge_groupings: [...this.groupings, { id: 7, name: "Events" }],
      });
    });
    await this.renderEditor();

    await click(".admin-badge-groupings__add");
    await fillIn(".admin-badge-groupings__name-input", "Events");
    await click(".admin-badge-groupings__save");

    assert.verifySteps([
      "ids[]=1&ids[]=5&ids[]=6&ids[]=-1&names[]=Getting Started&names[]=Other&names[]=Custom&names[]=Events",
    ]);
    assert.dom(".admin-badge-groupings__name-input").doesNotExist();
  });

  test("deleting a grouping moves its badges to Other", async function (assert) {
    await this.renderEditor();

    await click(`${grouping("grouping-6")} .d-reorderable-list__remove`);

    assert.dom(grouping("grouping-6")).doesNotExist();
    assert
      .dom(`${grouping("grouping-5")} .badge-display-name`)
      .hasText("Helper");
    assert.dom(".admin-badge-groupings__save").isEnabled();
  });

  test("a failed save keeps the changes and shows why", async function (assert) {
    pretender.post("/admin/badges/badge_groupings", () =>
      response(422, { errors: ["Name is too long"] })
    );
    await this.renderEditor();

    await click(`${grouping("grouping-6")} .d-reorderable-list__remove`);
    await click(".admin-badge-groupings__save");

    assert
      .dom(".admin-badge-groupings__error")
      .includesText("Name is too long");
    assert.dom(grouping("grouping-6")).doesNotExist();
    assert.dom(".admin-badge-groupings__save").isEnabled();
  });

  module("editing badges in place", function (nestedHooks) {
    nestedHooks.beforeEach(function () {
      const data = {
        admin_badges: { triggers: { none: 0 }, protected_system_fields: [] },
        badge_types: [{ id: 1, name: "Gold" }],
        badge_groupings: this.groupings,
        badges: this.badges.map((badge) => ({
          ...badge,
          badge_type_id: 1,
          enabled: true,
        })),
      };
      const adminBadges = this.owner.lookup("service:admin-badges");
      adminBadges.data = data;
      adminBadges.badges = Badge.createFromJson(data);
      this.badges = adminBadges.badges;
    });

    test("a badge opens its form in place; Cancel closes it", async function (assert) {
      await this.renderEditor();
      await click(badgeToggle("Helper"));

      assert
        .dom(`${grouping("grouping-6")} .admin-badge-groupings__form`)
        .exists();
      assert.dom(badgeToggle("Helper")).hasAria("expanded", "true");
      assert.form().field("name").hasValue("Helper");

      await click(".badge-form__cancel");
      assert.dom(".admin-badge-groupings__form").doesNotExist();
    });

    test("a failed badge save shows why in its form", async function (assert) {
      pretender.put("/admin/badges/11", () =>
        response(422, { errors: ["Name has already been taken"] })
      );
      await this.renderEditor();
      await click(badgeToggle("Helper"));
      await formKit().field("name").fillIn("Welcome");
      await formKit().submit();

      assert
        .dom(".admin-badge-groupings__form .badge-form__error")
        .includesText("Name has already been taken");
      assert.form().field("name").hasValue("Welcome");
    });

    test("a saved badge closes its form and keeps its new name", async function (assert) {
      pretender.put("/admin/badges/11", () =>
        response({
          badge: {
            id: 11,
            name: "Mentor",
            icon: "certificate",
            badge_grouping_id: 6,
            badge_type_id: 1,
          },
        })
      );
      await this.renderEditor();
      await click(badgeToggle("Helper"));
      await formKit().field("name").fillIn("Mentor");
      await formKit().submit();

      assert.dom(".admin-badge-groupings__form").doesNotExist();
      assert
        .dom(`${grouping("grouping-6")} .badge-display-name`)
        .hasText("Mentor");
    });

    test("New badge opens a form in its grouping", async function (assert) {
      await this.renderEditor();
      await click(
        `${grouping("grouping-6")} .admin-badge-groupings__new-badge`
      );

      assert
        .dom(`${grouping("grouping-6")} .admin-badge-groupings__draft`)
        .exists();

      await click(".badge-form__cancel");
      assert.dom(".admin-badge-groupings__draft").doesNotExist();
    });

    test("a filter lists the matching badges without their groupings", async function (assert) {
      await this.renderEditor();
      await fillIn(".d-filter-controls__input", "help");

      assert.dom(".admin-badge-groupings__grouping").doesNotExist();
      assert
        .dom(".admin-badge-groupings__results .badge-display-name")
        .hasText("Helper");

      await click(badgeToggle("Helper"));
      assert.dom(".admin-badge-groupings__results .badge-form").exists();
    });
  });
});
