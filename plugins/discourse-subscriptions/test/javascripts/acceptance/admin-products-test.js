import { click, currentURL, fillIn, findAll, visit } from "@ember/test-helpers";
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

  let productBody, planBody, products, plans, refuse;

  needs.hooks.beforeEach(() => {
    productBody = null;
    planBody = null;
    products = [];
    plans = [];
    refuse = false;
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
    const save = (request) =>
      refuse
        ? helper.response(422, { errors: ["Stripe said no"] })
        : helper.response({ id: request.params.id });

    server.get("/s/admin/products", () => helper.response(products));
    server.post("/s/admin/products", (request) => {
      productBody = new URLSearchParams(request.requestBody);
      return helper.response(product);
    });
    server.get("/s/admin/products/prod_1", () => helper.response(product));
    server.patch("/s/admin/products/:id", (request) => {
      productBody = new URLSearchParams(request.requestBody);
      return save(request);
    });
    server.delete("/s/admin/products/:id", save);
    server.get("/s/admin/plans", () => helper.response(plans));
    server.get("/s/admin/plans/:id", () => helper.response(plans[0]));
    server.patch("/s/admin/plans/:id", (request) => {
      planBody = new URLSearchParams(request.requestBody);
      return save(request);
    });
    server.post("/s/admin/plans", (request) => {
      planBody = new URLSearchParams(request.requestBody);
      return helper.response({});
    });
  });

  // The plan form renders below its product's form.
  const planName = () =>
    findAll("form.form-horizontal").at(-1).querySelector("input[name='name']");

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
    await fillIn(planName(), "Monthly");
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

  // parity: plugin-subscriptions.products.update
  test("saves a product and returns to the list", async function (assert) {
    await visit("/admin/plugins/discourse-subscriptions/products/prod_1");
    await fillIn("input[name='name']", "Platinum");
    await click(".pull-right .btn-primary");

    assert.strictEqual(productBody.get("name"), "Platinum");
    assert.strictEqual(
      currentURL(),
      "/admin/plugins/discourse-subscriptions/products"
    );
  });

  // parity: plugin-subscriptions.products.update.refused
  test("a refused product keeps the form as typed", async function (assert) {
    refuse = true;
    await visit("/admin/plugins/discourse-subscriptions/products/prod_1");
    await fillIn("input[name='name']", "Platinum");
    await click(".pull-right .btn-primary");

    assert.dom(".dialog-body").includesText("Stripe said no");
    assert.dom("input[name='name']").hasValue("Platinum");
  });

  // parity: plugin-subscriptions.products.delete.refused
  test("a product that can't be deleted stays, with the reason", async function (assert) {
    refuse = true;
    products = [{ id: "prod_1", name: "Gold", active: true }];
    await visit("/admin/plugins/discourse-subscriptions/products");
    await click(".align-buttons .btn-danger");
    await click(".dialog-footer .btn-primary");

    assert.dom(".dialog-body").includesText("Stripe said no");
    assert.dom(".discourse-patrons-table tbody tr").exists({ count: 1 });
  });

  // parity: plugin-subscriptions.plans.update
  test("changes a plan's name, not its price or interval", async function (assert) {
    const redirect = sinon.stub(DiscourseURL, "redirectTo");
    plans = [
      {
        id: "plan_1",
        nickname: "Monthly",
        type: "recurring",
        interval: "month",
        currency: "usd",
        unit_amount: 1000,
        active: true,
        metadata: { group_name: "no-group" },
      },
    ];

    await visit(
      "/admin/plugins/discourse-subscriptions/products/prod_1/plans/plan_1"
    );
    assert.dom("input.plan-amount[name='name']").isDisabled();
    assert.dom("input.plan-amount[name='name']").hasValue("10.00");
    assert.dom("input[name='recurring']").isDisabled();

    await fillIn(planName(), "Yearly");
    await click(findAll(".pull-right .btn-primary").at(-1));

    assert.strictEqual(planBody.get("nickname"), "Yearly");
    assert.true(
      redirect.calledWith(
        "/admin/plugins/discourse-subscriptions/products/prod_1"
      )
    );
  });

  // parity: plugin-subscriptions.plans.one-time
  test("creates a one-time plan", async function (assert) {
    sinon.stub(DiscourseURL, "redirectTo");

    await visit(
      "/admin/plugins/discourse-subscriptions/products/prod_1/plans/new"
    );
    await click("input[name='recurring']");
    assert.dom("input[name='trial']").doesNotExist();
    await click(".pull-right .btn-primary:has(.d-icon-plus)");

    assert.strictEqual(planBody.get("type"), "one_time");
  });
});
