import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import HouseAdForm from "discourse/plugins/discourse-adplugin/admin/components/house-ad-form";

const PREVIEW = ".house-ad-form .form-kit__actions .btn:not(.btn-primary)";

module("Integration | Component | HouseAdForm", function (hooks) {
  setupRenderingTest(hooks, { stubRouter: true });

  hooks.beforeEach(function () {
    this.owner.lookup("service:router").transitionTo = () => {};
  });

  // parity: plugin-adplugin.house-ads.form.preview
  test("previews the ad's HTML in a modal, once there is HTML", async function (assert) {
    const empty = { name: "Empty", html: "" };
    const model = { id: 1, name: "Sale", html: "<p class='sale'>50% off</p>" };

    await render(<template><HouseAdForm @model={{empty}} /></template>);
    assert.dom(PREVIEW).hasText("Preview").isDisabled("needs HTML");

    await render(
      <template><HouseAdForm @model={{model}} /><ModalContainer /></template>
    );
    await click(PREVIEW);

    assert
      .dom(".d-modal .house-ad-preview .sale")
      .hasText("50% off", "renders the ad's HTML");
  });

  // parity: plugin-adplugin.house-ads.form.route-picker
  test("targets routes picked from the route selector when routes are enabled", async function (assert) {
    let body;
    pretender.post("/admin/plugins/discourse-adplugin/house-ads", (request) => {
      body = new URLSearchParams(request.requestBody);
      return response({ house_ad: { id: 2, name: "Sale" } });
    });
    const model = { name: "Sale", html: "<p>50% off</p>" };
    const houseAds = [];

    await render(<template><HouseAdForm @model={{model}} /></template>);
    assert.form().field("routes").doesNotExist("hidden while routes are off");

    this.siteSettings.ad_plugin_routes_enabled = true;
    await render(
      <template>
        <HouseAdForm @houseAds={{houseAds}} @model={{model}} />
      </template>
    );

    const routes = selectKit(".route-selector");
    await routes.expand();
    await routes.selectRowByValue("discovery.latest");
    await click(".house-ad-form .form-kit__actions .btn-primary");

    assert.deepEqual(
      body.getAll("routes[]"),
      ["discovery.latest"],
      "saves the picked route"
    );
  });
});
