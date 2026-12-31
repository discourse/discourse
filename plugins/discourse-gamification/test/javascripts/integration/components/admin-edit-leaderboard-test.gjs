import { click, find, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import Category from "discourse/models/category";
import Site from "discourse/models/site";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import form from "discourse/tests/helpers/form-kit-helper";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";
import AdminEditLeaderboard from "discourse/plugins/discourse-gamification/admin/components/admin-edit-leaderboard";
import GamificationLeaderboard from "discourse/plugins/discourse-gamification/discourse/models/gamification-leaderboard";

module(
  "Discourse Gamification | Integration | Component | AdminEditLeaderboard",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.afterEach(function () {
      sinon.restore();
    });

    test("loads selected scorable categories asynchronously", async function (assert) {
      const category = Category.findById(1001);

      this.site.lazy_load_categories = true;

      sinon.stub(Category, "findById").returns(null);
      const asyncFindByIdsStub = sinon
        .stub(Category, "asyncFindByIds")
        .resolves([category]);

      this.leaderboard = {
        id: 1,
        name: "Leaderboard",
        fromDate: null,
        toDate: null,
        includedGroupsIds: [],
        excludedGroupsIds: [],
        visibleToGroupsIds: [],
        defaultPeriodId: 0,
        periodFilterDisabled: false,
        scoreOverrides: null,
        scorableCategoryIds: [1001],
      };

      await render(
        <template>
          <AdminEditLeaderboard @leaderboard={{this.leaderboard}} />
        </template>
      );

      assert.true(asyncFindByIdsStub.calledWith([1001]));
    });

    test("preserves the default period when saving another field", async function (assert) {
      this.leaderboard = GamificationLeaderboard.create({
        id: 1,
        name: "Leaderboard",
        default_period: 4,
      });

      const router = this.owner.lookup("service:router");
      sinon.stub(router, "transitionTo").resolves();
      sinon.stub(router, "refresh");

      let savedData;
      pretender.put("/admin/plugins/gamification/leaderboard/1", (request) => {
        savedData = new URLSearchParams(request.requestBody);
        return response({ success: true });
      });

      await render(
        <template>
          <AdminEditLeaderboard @leaderboard={{this.leaderboard}} />
        </template>
      );

      assert.strictEqual(
        selectKit(".period-input").header().value(),
        "4",
        "the saved weekly period is selected"
      );

      await form().field("name").fillIn("Renamed leaderboard");
      await form().submit();

      assert.strictEqual(
        savedData.get("name"),
        "Renamed leaderboard",
        "the name changes"
      );
      assert.strictEqual(
        savedData.get("default_period"),
        "4",
        "the period remains weekly"
      );
    });

    test("with the new select controls, saves the held categories and a picked one by id", async function (assert) {
      this.siteSettings.enable_new_select_controls = true;
      const loaded = Category.findById(1);
      const picked = Category.findById(2);
      const remote = { id: 9990, name: "Remote held", slug: "remote-held" };
      Site.current().set("lazy_load_categories", true);
      Site.current().set("categories", [loaded, picked]);
      Site.current().set("loadedCategoryIds", new Set([1, 2]));
      pretender.get("/categories/find", (request) => {
        // Like the endpoint, it answers every category it was asked for.
        const asked = [request.queryParams.ids].flat().map(Number);
        return response({
          categories: [loaded, picked, remote]
            .filter((category) => asked.includes(category.id))
            .map(({ id, name, slug }) => ({ id, name, slug })),
        });
      });
      this.leaderboard = GamificationLeaderboard.create({
        id: 1,
        name: "Leaderboard",
        scorable_category_ids: [1, remote.id],
      });
      const router = this.owner.lookup("service:router");
      sinon.stub(router, "transitionTo").resolves();
      sinon.stub(router, "refresh");
      let savedData;
      pretender.put("/admin/plugins/gamification/leaderboard/1", (request) => {
        savedData = new URLSearchParams(request.requestBody);
        return response({ success: true });
      });

      await render(
        <template>
          <AdminEditLeaderboard @leaderboard={{this.leaderboard}} />
        </template>
      );

      await click(
        ".leaderboard-scoring .admin-config-area-card-section__header-wrapper"
      );

      const categories = dSelect(
        "[data-name='scorable_category_ids'] .d-select"
      );
      assert
        .dSelect(categories)
        .hasChipNames([loaded.name, remote.name], "the saved categories");

      await categories.select(picked.id);
      await categories.close();
      await form().submit();

      assert.deepEqual(savedData.getAll("scorable_category_ids[]"), [
        "1",
        String(remote.id),
        String(picked.id),
      ]);
    });

    test("with the new select controls, saves the picked group ids", async function (assert) {
      this.siteSettings.enable_new_select_controls = true;
      this.site.groups = [
        { id: 0, name: "everyone", automatic: true },
        { id: 10, name: "support", automatic: false },
        { id: 11, name: "sales", automatic: false },
      ];
      this.leaderboard = GamificationLeaderboard.create({
        id: 1,
        name: "Leaderboard",
        included_groups_ids: [10],
      });

      const router = this.owner.lookup("service:router");
      sinon.stub(router, "transitionTo").resolves();
      sinon.stub(router, "refresh");

      let savedData;
      pretender.put("/admin/plugins/gamification/leaderboard/1", (request) => {
        savedData = new URLSearchParams(request.requestBody);
        return response({ success: true });
      });

      await render(
        <template>
          <AdminEditLeaderboard @leaderboard={{this.leaderboard}} />
        </template>
      );

      const included = dSelect("#leaderboard-edit__included-groups");
      await included.open();
      assert
        .dSelect(included)
        .hasNoOptionName("everyone", "everyone is not offered");
      await included.selectByName("sales");
      await included.close();

      const excluded = dSelect("#leaderboard-edit__excluded-groups");
      await excluded.selectByName("support");
      await excluded.close();

      await form().submit();

      assert.deepEqual(savedData.getAll("included_groups_ids[]"), ["10", "11"]);
      assert.deepEqual(savedData.getAll("excluded_groups_ids[]"), ["10"]);
    });

    test("with the new select controls, saves the picked default period", async function (assert) {
      this.siteSettings.enable_new_select_controls = true;
      this.leaderboard = GamificationLeaderboard.create({
        id: 1,
        name: "Leaderboard",
        default_period: 4,
      });

      const router = this.owner.lookup("service:router");
      sinon.stub(router, "transitionTo").resolves();
      sinon.stub(router, "refresh");

      let savedData;
      pretender.put("/admin/plugins/gamification/leaderboard/1", (request) => {
        savedData = new URLSearchParams(request.requestBody);
        return response({ success: true });
      });

      await render(
        <template>
          <AdminEditLeaderboard @leaderboard={{this.leaderboard}} />
        </template>
      );

      const field = ".form-kit__field[data-name='default_period'] .d-select";
      assert
        .dSelect(field)
        .hasLabel(
          i18n("filters.top.this_week"),
          "named as the leaderboard's own picker names it, without dates"
        );

      await dSelect(field).select("all");
      await form().submit();

      assert.strictEqual(savedData.get("default_period"), "0");
    });

    test("with the new select controls, the categories picker is described by the field's description", async function (assert) {
      this.siteSettings.enable_new_select_controls = true;
      this.leaderboard = GamificationLeaderboard.create({
        id: 1,
        name: "Leaderboard",
      });

      await render(
        <template>
          <AdminEditLeaderboard @leaderboard={{this.leaderboard}} />
        </template>
      );

      await click(
        ".leaderboard-scoring .admin-config-area-card-section__header-wrapper"
      );

      const field = "[data-name='scorable_category_ids']";
      const description = find(`${field} .form-kit__container-description`);
      assert
        .dom(dSelect(`${field} .d-select`).combobox())
        .hasAttribute("aria-describedby", new RegExp(description.id));
    });
  }
);
