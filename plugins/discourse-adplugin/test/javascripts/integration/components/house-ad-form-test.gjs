import { find, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import Category from "discourse/models/category";
import Site from "discourse/models/site";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import HouseAdForm from "discourse/plugins/discourse-adplugin/admin/components/house-ad-form";

module("Integration | Component | HouseAdForm", function (hooks) {
  setupRenderingTest(hooks);

  test("with the new select controls, saves the picked group ids", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    this.owner.lookup("service:site").groups = [
      { id: 10, name: "support", automatic: false },
      { id: 11, name: "sales", automatic: false },
    ];
    sinon.stub(this.owner.lookup("service:router"), "transitionTo");
    let body;
    pretender.put(
      "/admin/plugins/discourse-adplugin/house-ads/3",
      (request) => {
        body = parsePostData(request.requestBody);
        return response({ house_ad: { id: 3 } });
      }
    );
    const model = {
      id: 3,
      name: "Ad",
      html: "<p>Ad</p>",
      visible_to_logged_in_users: true,
      visible_to_anons: true,
      categories: [],
      groups: [10],
      routes: [],
    };
    const houseAds = [model];

    await render(
      <template>
        <HouseAdForm @houseAds={{houseAds}} @model={{model}} />
      </template>
    );

    const groups = dSelect(".d-select-group");
    await groups.selectByName("sales");
    await groups.close();
    await formKit().submit();

    assert.deepEqual(body["group_ids[]"], ["10", "11"]);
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
    sinon.stub(this.owner.lookup("service:router"), "transitionTo");
    let body;
    pretender.put(
      "/admin/plugins/discourse-adplugin/house-ads/3",
      (request) => {
        body = parsePostData(request.requestBody);
        return response({ house_ad: { id: 3 } });
      }
    );
    const model = {
      id: 3,
      name: "Ad",
      html: "<p>Ad</p>",
      visible_to_logged_in_users: true,
      visible_to_anons: true,
      categories: [loaded, remote],
      groups: [],
      routes: [],
    };
    const houseAds = [model];

    await render(
      <template>
        <HouseAdForm @houseAds={{houseAds}} @model={{model}} />
      </template>
    );

    const categories = dSelect("[data-name='category_ids'] .d-select");
    assert
      .dSelect(categories)
      .hasChipNames([loaded.name, remote.name], "the saved categories");

    await categories.select(picked.id);
    await categories.close();
    await formKit().submit();

    assert.deepEqual(body["category_ids[]"], ["1", "9990", "2"]);
    assert.deepEqual(
      houseAds[0].categories.map((category) => category.id),
      [1, remote.id, picked.id],
      "the listed ad keeps every category"
    );
  });

  test("with the legacy select controls, saves the held categories and a picked one by id", async function (assert) {
    this.siteSettings.enable_new_select_controls = false;
    sinon.stub(this.owner.lookup("service:router"), "transitionTo");
    let body;
    pretender.put(
      "/admin/plugins/discourse-adplugin/house-ads/3",
      (request) => {
        body = parsePostData(request.requestBody);
        return response({ house_ad: { id: 3 } });
      }
    );
    const model = {
      id: 3,
      name: "Ad",
      html: "<p>Ad</p>",
      visible_to_logged_in_users: true,
      visible_to_anons: true,
      categories: [Category.findById(1)],
      groups: [],
      routes: [],
    };
    const houseAds = [model];

    await render(
      <template>
        <HouseAdForm @houseAds={{houseAds}} @model={{model}} />
      </template>
    );

    const categories = selectKit("[data-name='category_ids'] .select-kit");
    assert.strictEqual(categories.header().value(), "1", "the saved category");

    await categories.expand();
    await categories.selectRowByValue(2);
    await formKit().submit();

    assert.deepEqual(body["category_ids[]"], ["1", "2"]);
  });

  test("with the new select controls, saves the picked routes", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    this.siteSettings.ad_plugin_routes_enabled = true;
    let body;
    pretender.put(
      "/admin/plugins/discourse-adplugin/house-ads/3",
      (request) => {
        body = parsePostData(request.requestBody);
        return response({ house_ad: { id: 3 } });
      }
    );
    const model = {
      id: 3,
      name: "Ad",
      html: "<p>Ad</p>",
      categories: [],
      groups: [],
      routes: ["discovery.latest"],
    };
    const houseAds = [model];

    await render(
      <template>
        <HouseAdForm @houseAds={{houseAds}} @model={{model}} />
      </template>
    );

    assert.dom(".select-kit").doesNotExist();
    await dSelect(".route-selector").select("discovery.categories");
    await dSelect(".route-selector").close();
    await formKit().submit();

    assert.deepEqual(body["routes[]"], [
      "discovery.latest",
      "discovery.categories",
    ]);
  });

  test("with the new select controls, the categories picker is described by the field's description", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    const model = {
      id: 3,
      name: "Ad",
      html: "<p>Ad</p>",
      categories: [],
      groups: [],
      routes: [],
    };
    const houseAds = [model];

    await render(
      <template>
        <HouseAdForm @houseAds={{houseAds}} @model={{model}} />
      </template>
    );

    const field = "[data-name='category_ids']";
    const description = find(`${field} .form-kit__container-description`);
    assert
      .dom(dSelect(`${field} .d-select`).combobox())
      .hasAttribute("aria-describedby", new RegExp(description.id));
  });
});
