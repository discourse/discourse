import { getOwner } from "@ember/owner";
import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import WebhooksForm from "discourse/admin/components/admin-config-areas/webhooks-form";
import WebHook from "discourse/admin/models/web-hook";
import Category from "discourse/models/category";
import Site from "discourse/models/site";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";

module(
  "Integration | Component | WebhooksForm | new select controls",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;

      pretender.get("/admin/api/web_hooks", () =>
        response({
          web_hooks: [],
          extras: {
            grouped_event_types: {},
            default_event_types: [],
            content_types: [],
            delivery_statuses: [],
          },
        })
      );
    });

    test("saves the held categories and a picked one by id", async function (assert) {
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
      let saved;
      pretender.put("/admin/api/web_hooks/5", (request) => {
        saved = new URLSearchParams(request.requestBody)
          .getAll("web_hook[category_ids][]")
          .map(Number);
        return response({ web_hook: { id: 5 } });
      });
      sinon.stub(getOwner(this).lookup("service:router"), "transitionTo");
      const webhook = getOwner(this)
        .lookup("service:store")
        .createRecord("web-hook", {
          id: 5,
          payload_url: "https://example.com/hook",
          wildcard_web_hook: true,
          web_hook_event_types: [],
          category_ids: [1, remote.id],
          extras: new WebHook.ExtrasClass({
            categories: [
              { id: 1, name: loaded.name, slug: loaded.slug },
              remote,
            ],
          }),
        });

      await render(<template><WebhooksForm @webhook={{webhook}} /></template>);

      const categories = dSelect("[data-name='category_ids'] .d-select");
      assert
        .dSelect(categories)
        .hasChipNames([loaded.name, remote.name], "the saved categories");

      await categories.select(picked.id);
      await click(".save");

      assert.deepEqual(saved, [1, remote.id, picked.id]);
    });

    test("filters the webhook by the groups picked", async function (assert) {
      const webhook = getOwner(this)
        .lookup("service:store")
        .createRecord("web-hook", { group_names: ["staff"] });

      await render(<template><WebhooksForm @webhook={{webhook}} /></template>);

      const groups = dSelect("[data-name='group_names'] .d-select");
      assert.dSelect(groups).hasChips(["staff"], "the saved groups are held");

      await groups.open();
      assert
        .dSelect(groups)
        .hasNoOption("everyone", "the everyone group isn't offered");
      assert
        .dSelect(groups)
        .hasNoOption(
          "anonymous_users",
          "pseudogroups have no members to match, so they aren't offered"
        );
      assert.dSelect(groups).hasNoOption("logged_in_users");

      await groups.select("custom_group");
      assert
        .dSelect(groups)
        .hasChips(["staff", "custom_group"], "the groups are held by name");
    });
  }
);

module(
  "Integration | Component | WebhooksForm | legacy select controls",
  function (hooks) {
    setupRenderingTest(hooks);

    test("saves the held categories and a picked one by id", async function (assert) {
      this.siteSettings.enable_new_select_controls = false;
      pretender.get("/admin/api/web_hooks", () =>
        response({
          web_hooks: [],
          extras: {
            grouped_event_types: {},
            default_event_types: [],
            content_types: [],
            delivery_statuses: [],
          },
        })
      );
      const held = Category.findById(1);
      let saved;
      pretender.put("/admin/api/web_hooks/5", (request) => {
        saved = new URLSearchParams(request.requestBody)
          .getAll("web_hook[category_ids][]")
          .map(Number);
        return response({ web_hook: { id: 5 } });
      });
      sinon.stub(getOwner(this).lookup("service:router"), "transitionTo");
      const webhook = getOwner(this)
        .lookup("service:store")
        .createRecord("web-hook", {
          id: 5,
          payload_url: "https://example.com/hook",
          wildcard_web_hook: true,
          web_hook_event_types: [],
          category_ids: [held.id],
          extras: new WebHook.ExtrasClass({
            categories: [{ id: held.id, name: held.name, slug: held.slug }],
          }),
        });

      await render(<template><WebhooksForm @webhook={{webhook}} /></template>);

      const categories = selectKit("[data-name='category_ids'] .select-kit");
      assert.strictEqual(
        categories.header().value(),
        String(held.id),
        "the saved category"
      );

      await categories.expand();
      await categories.selectRowByValue(2);
      await click(".save");

      assert.deepEqual(saved, [held.id, 2]);
    });
  }
);
