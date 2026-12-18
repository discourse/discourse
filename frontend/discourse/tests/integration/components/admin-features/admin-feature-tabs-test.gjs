import { findAll, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureTabs from "discourse/admin/components/admin-feature-tabs";
import {
  featurePage,
  findAdminIaItem,
} from "discourse/admin/lib/admin-ia-registry";
import {
  addAdminFeature,
  resetAdminFeatures,
} from "discourse/lib/admin-ia-plugin-features";
import PreloadStore from "discourse/lib/preload-store";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

const labels = () =>
  findAll(".admin-feature-item__tab").map((tab) => tab.textContent.trim());

module("Integration | Component | AdminFeatureTabs", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.owner.setupRouter();
  });

  hooks.afterEach(() => {
    resetAdminFeatures();
    PreloadStore.remove("adminTabSettings");
  });

  test("lists come first and Settings last, wherever it was declared", async function (assert) {
    addAdminFeature({
      section: "talk-together",
      item: { id: "links", name: "Links", icon: "link" },
      tabs: [
        { id: "settings", name: "Settings", settings: ["links_enabled"] },
        { id: "redirects", name: "Redirects", href: "/admin/redirects" },
        { id: "aliases", name: "Aliases", href: "/admin/aliases" },
      ],
    });
    const item = findAdminIaItem("talk-together", "links");
    const page = featurePage(item);

    await render(
      <template><AdminFeatureTabs @item={{item}} @page={{page}} /></template>
    );

    assert.deepEqual(labels(), ["Redirects", "Aliases", "Settings"]);
    assert
      .dom(".admin-feature-item__tab.--elsewhere")
      .exists({ count: 2 }, "lists that still open today's page are marked");
    assert
      .dom(".admin-feature-item__tab[data-tab-id='settings']")
      .doesNotHaveClass("--elsewhere");
  });

  test("a list is named with its count once it is known", async function (assert) {
    pretender.get("/admin/permalinks.json", () =>
      response([{ id: 1 }, { id: 2 }, { id: 3 }])
    );
    PreloadStore.store("adminTabSettings", {
      "permalinks/settings": { common: ["permalink_normalizations"] },
    });
    const item = findAdminIaItem("organize-and-publish", "permalinks");
    const page = featurePage(item);

    await render(
      <template><AdminFeatureTabs @item={{item}} @page={{page}} /></template>
    );

    assert.deepEqual(labels(), ["Permalinks (3)", "Settings"]);
  });
});
