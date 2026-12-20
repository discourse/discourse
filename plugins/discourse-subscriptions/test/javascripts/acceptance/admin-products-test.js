import { click, currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import sinon from "sinon";
import DiscourseURL from "discourse/lib/url";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Subscriptions | Admin products", function (needs) {
  needs.user({ admin: true });
  needs.site({ discourse_subscriptions_stripe_configured: true });
  needs.settings({
    discourse_subscriptions_enabled: true,
    discourse_subscriptions_currency: "USD",
  });

  let productBody, planBody;

  needs.hooks.beforeEach(() => {
    productBody = null;
    planBody = null;
  });

  needs.pretender((server, helper) => {
    const product = {
      id: "prod_1",
      name: "Gold",
      active: true,
      metadata: {},
    };

    server.get("/admin/plugins/discourse-subscriptions.json", () =>
      helper.response({
        id: "discourse-subscriptions",
        name: "discourse-subscriptions",
        enabled: true,
      })
    );
    server.get("/s/admin/products", () => helper.response([]));
    server.post("/s/admin/products", (request) => {
      productBody = new URLSearchParams(request.requestBody);
      return helper.response(product);
    });
    server.get("/s/admin/products/prod_1", () => helper.response(product));
    server.get("/s/admin/plans", () => helper.response([]));
    server.post("/s/admin/plans", (request) => {
      planBody = new URLSearchParams(request.requestBody);
      return helper.response({});
    });
  });

  // parity: plugin-subscriptions.products.form
  test("creates a product and opens it", async function (assert) {
    await visit("/admin/plugins/discourse-subscriptions/products/new");
    await fillIn("input[name='name']", "Gold");
    await fillIn("input[name='statement_descriptor']", "GOLD");
    await click("input[name='active']");
    await click(".pull-right .btn-primary");

    assert.strictEqual(productBody.get("name"), "Gold");
    assert.strictEqual(productBody.get("statement_descriptor"), "GOLD");
    assert.strictEqual(productBody.get("active"), "true");
    assert.strictEqual(
      currentURL(),
      "/admin/plugins/discourse-subscriptions/products/prod_1"
    );
  });

  // parity: plugin-subscriptions.plans.form
  test("creates a recurring monthly plan priced in cents", async function (assert) {
    const redirect = sinon.stub(DiscourseURL, "redirectTo");

    await visit(
      "/admin/plugins/discourse-subscriptions/products/prod_1/plans/new"
    );
    // The plan form renders below its product's form.
    const planForm = [...document.querySelectorAll("form.form-horizontal")].at(
      -1
    );
    await fillIn(planForm.querySelector("input[name='name']"), "Monthly");
    await fillIn("input.plan-amount:not(.plan-currency)", "10");
    await click(".pull-right .btn-primary:has(.d-icon-plus)");

    assert.strictEqual(planBody.get("nickname"), "Monthly");
    assert.strictEqual(planBody.get("amount"), "1000");
    assert.strictEqual(planBody.get("currency"), "USD");
    assert.strictEqual(planBody.get("type"), "recurring");
    assert.strictEqual(planBody.get("interval"), "month");
    assert.strictEqual(planBody.get("product"), "prod_1");
    assert.true(
      redirect.calledWith(
        "/admin/plugins/discourse-subscriptions/products/prod_1"
      ),
      "returns to the product"
    );
  });
});
