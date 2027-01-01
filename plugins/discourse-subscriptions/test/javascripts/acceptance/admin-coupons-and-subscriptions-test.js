import { click, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import {
  disableLoadMoreObserver,
  enableLoadMoreObserver,
} from "discourse/ui-kit/d-load-more";

acceptance("Subscriptions | Admin coupons and subscriptions", function (needs) {
  needs.user({ admin: true });
  needs.site({ discourse_subscriptions_stripe_configured: true });
  needs.settings({ discourse_subscriptions_enabled: true });

  let coupons, requests, refuse;

  needs.hooks.beforeEach(() => {
    disableLoadMoreObserver();
    refuse = false;
    requests = [];
    coupons = [
      {
        id: "promo_1",
        code: "SAVE10",
        active: true,
        times_redeemed: 3,
        coupon: { id: "coupon_1", percent_off: 10 },
      },
      {
        id: "promo_2",
        code: "FIVER",
        active: false,
        times_redeemed: 0,
        coupon: { id: "coupon_2", amount_off: 500 },
      },
    ];
  });
  needs.hooks.afterEach(() => enableLoadMoreObserver());

  needs.pretender((server, helper) => {
    const subscription = (id, attrs = {}) => ({
      id,
      customer: "cus_1",
      status: "active",
      created: 1764547200,
      plan: { nickname: "Monthly", product: { name: "Gold" } },
      metadata: { user_id: 5, username: "sam" },
      ...attrs,
    });
    const change = (apply) => (request) => {
      const body = Object.fromEntries(new URLSearchParams(request.requestBody));
      requests.push([request.method, request.url, body]);
      if (refuse) {
        return helper.response(422, { errors: ["Stripe said no"] });
      }
      return helper.response(apply?.(body) ?? {});
    };

    server.get("/admin/plugins/discourse-subscriptions.json", () =>
      helper.response({
        id: "discourse-subscriptions",
        name: "discourse-subscriptions",
        enabled: true,
      })
    );
    server.get("/s/admin/coupons", () => helper.response(coupons));
    server.post(
      "/s/admin/coupons",
      change(({ promo }) => {
        coupons = [...coupons, { id: "promo_3", code: promo, coupon: {} }];
      })
    );
    server.put(
      "/s/admin/coupons",
      change(({ id, active }) => {
        coupons = coupons.map((coupon) =>
          coupon.id === id ? { ...coupon, active: active === "true" } : coupon
        );
      })
    );
    server.delete(
      "/s/admin/coupons",
      change(({ coupon_id }) => {
        coupons = coupons.filter(({ coupon }) => coupon.id !== coupon_id);
      })
    );
    server.get("/s/admin/subscriptions", ({ queryParams }) =>
      helper.response(
        queryParams.last_record
          ? { data: [subscription("sub_3")], has_more: false }
          : {
              data: [
                subscription("sub_1"),
                subscription("sub_2", { status: "canceled", metadata: {} }),
              ],
              has_more: true,
              last_record: "sub_2",
            }
      )
    );
    server.delete(
      "/s/admin/subscriptions/:id",
      change(() => ({ id: "sub_1", status: "canceled" }))
    );
  });

  const visitCoupons = () =>
    visit("/admin/plugins/discourse-subscriptions/coupons");
  const visitSubscriptions = () =>
    visit("/admin/plugins/discourse-subscriptions/subscriptions");
  const row = (n) => `.discourse-patrons-table tbody tr:nth-child(${n})`;

  // parity: plugin-subscriptions.coupons.list
  test("lists coupons with their discount and how often they were used", async function (assert) {
    await visitCoupons();

    assert.dom(`${row(1)} td:nth-child(1)`).hasText("SAVE10");
    assert.dom(`${row(1)} td:nth-child(2)`).hasText("10%");
    assert.dom(`${row(1)} td:nth-child(3)`).hasText("3");
    assert.dom(`${row(1)} input`).isChecked();
    assert.dom(`${row(2)} td:nth-child(2)`).hasText("5.00");
    assert.dom(`${row(2)} input`).isNotChecked();
  });

  // parity: plugin-subscriptions.coupons.create
  test("creates a coupon and closes the form", async function (assert) {
    await visitCoupons();
    await click(".create-coupon");
    assert.dom(".create-coupon").doesNotExist();
    await fillIn("input[name='promo_code']", "NEW");
    await fillIn(".discount-amount", "5");
    await click(".create-coupon-form .btn-primary");

    assert.deepEqual(requests, [
      [
        "POST",
        "/s/admin/coupons",
        {
          promo: "NEW",
          discount_type: "amount",
          discount: "5",
          active: "false",
        },
      ],
    ]);
    assert.dom(".create-coupon-form").doesNotExist();
    assert.dom(`${row(3)} td`).hasText("NEW");
  });

  // parity: plugin-subscriptions.coupons.create.refused
  test("a refused coupon keeps the form open", async function (assert) {
    refuse = true;
    await visitCoupons();
    await click(".create-coupon");
    await fillIn("input[name='promo_code']", "NEW");
    await click(".create-coupon-form .btn-primary");

    assert.dom(".dialog-body").includesText("Stripe said no");
    assert.dom("input[name='promo_code']").hasValue("NEW");
  });

  // parity: plugin-subscriptions.coupons.toggle
  test("turns a coupon off", async function (assert) {
    await visitCoupons();
    await click(`${row(1)} input`);

    assert.deepEqual(requests, [
      ["PUT", "/s/admin/coupons", { id: "promo_1", active: "false" }],
    ]);
    assert.dom(`${row(1)} input`).isNotChecked();
  });

  // parity: plugin-subscriptions.coupons.delete
  test("deletes a coupon without asking", async function (assert) {
    await visitCoupons();
    await click(`${row(1)} .btn-danger`);

    assert.deepEqual(requests, [
      ["DELETE", "/s/admin/coupons", { coupon_id: "coupon_1" }],
    ]);
    assert.dom(".discourse-patrons-table tbody tr").exists({ count: 1 });
    assert.dom(`${row(1)} td`).hasText("FIVER");
  });

  // parity: plugin-subscriptions.subscriptions.list.canceled
  test("links to the member and disables Cancel once canceled", async function (assert) {
    await visitSubscriptions();

    assert.dom(`${row(1)} a`).hasAttribute("href", "/admin/users/5/sam");
    assert.dom(`${row(1)} .btn`).isEnabled();
    assert.dom(`${row(2)} a`).doesNotExist();
    assert.dom(`${row(2)} .btn`).isDisabled();
  });

  // parity: plugin-subscriptions.subscriptions.cancel
  test("cancels a subscription and shows its new status", async function (assert) {
    await visitSubscriptions();
    await click(`${row(1)} .btn`);
    await click(".d-modal input[type='checkbox']");
    await click(".d-modal .btn-danger");

    assert.deepEqual(requests, [
      ["DELETE", "/s/admin/subscriptions/sub_1", { refund: "true" }],
    ]);
    assert.dom(".d-modal").doesNotExist();
    assert.dom(".dialog-body").includesText("canceled");
    assert.dom(`${row(1)} td:nth-child(6)`).hasText("canceled");
    assert.dom(`${row(1)} .btn`).isDisabled();
  });

  // parity: plugin-subscriptions.subscriptions.cancel.refused
  test("a refused cancellation says why and changes nothing", async function (assert) {
    refuse = true;
    await visitSubscriptions();
    await click(`${row(1)} .btn`);
    await click(".d-modal .btn-danger");

    assert.dom(".dialog-body").includesText("Stripe said no");
    assert.dom(`${row(1)} td:nth-child(6)`).hasText("active");
  });

  // parity: plugin-subscriptions.subscriptions.list.load-more
  test("loads older subscriptions", async function (assert) {
    enableLoadMoreObserver();
    await visitSubscriptions();

    assert.dom(".discourse-patrons-table tbody tr").exists({ count: 3 });
  });
});
