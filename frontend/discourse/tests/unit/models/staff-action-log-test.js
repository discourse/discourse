import { getOwner } from "@ember/owner";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";

module("Unit | Model | staff-action-log", function (hooks) {
  setupTest(hooks);

  test("shows multiline values and keeps embedded markup as text", function (assert) {
    const model = getOwner(this)
      .lookup("service:store")
      .createRecord("staff-action-log", {
        action_name: "change_site_setting",
        new_value: "one\n<b>two</b>",
        previous_value: false,
      });

    assert.strictEqual(
      model.formattedDetails,
      "<b>New:</b><br/>one<br/>&lt;b&gt;two&lt;/b&gt;<br/><b>Previous:</b>  false<br/>",
      "only generated line breaks become markup and false stays visible"
    );
  });

  test("shows the scheduled duration and expiry alongside the reason", function (assert) {
    const model = getOwner(this)
      .lookup("service:store")
      .createRecord("staff-action-log", {
        created_at: "2026-10-01T12:00:00Z",
        expires_at: "2026-10-08T12:00:00Z",
        details: "Spamming",
      });

    assert.true(model.formattedDetails.includes("Spamming"));
    assert.true(
      model.formattedDetails.includes("<b>Scheduled duration:</b>  7 days")
    );
    assert.true(model.formattedDetails.includes("<b>Scheduled expiry:</b>"));

    model.set("expires_at", null);
    assert.strictEqual(model.formattedDetails, "Spamming<br/>");
  });

  test("shows indefinite restrictions without a far-future date", function (assert) {
    const model = getOwner(this)
      .lookup("service:store")
      .createRecord("staff-action-log", {
        created_at: "2026-10-01T12:00:00Z",
        expires_at: "3026-10-01T12:00:00Z",
      });

    assert.true(model.formattedDetails.includes("Indefinite"));
    assert.false(model.formattedDetails.includes("Scheduled expiry"));
  });

  test("ignores invalid expiry intervals", function (assert) {
    const model = getOwner(this)
      .lookup("service:store")
      .createRecord("staff-action-log", {
        created_at: "2026-10-01T12:00:00Z",
        expires_at: "2026-09-01T12:00:00Z",
      });

    assert.strictEqual(model.formattedDetails, "");
    model.set("expires_at", "invalid");
    assert.strictEqual(model.formattedDetails, "");
  });

  test("create", function (assert) {
    const store = getOwner(this).lookup("service:store");
    assert.true(
      !!store.createRecord("staff-action-log"),
      "can be created without arguments"
    );
  });

  test("useModalForDetails - should return true when details is > 100 characters long", function (assert) {
    const store = getOwner(this).lookup("service:store");
    const model = store.createRecord("staff-action-log", {
      details: "a".repeat(101),
    });
    assert.true(
      model.useModalForDetails,
      "should return true when details is > 100 characters long"
    );

    model.set("details", "a".repeat(100));
    assert.false(
      model.useModalForDetails,
      "should return false when details is <= 100 characters long"
    );
  });

  test("useModalForDetails - should return true when details includes a \n", function (assert) {
    const store = getOwner(this).lookup("service:store");
    const model = store.createRecord("staff-action-log", {
      details: "important information\nthat doesn't exceed the limit",
    });
    assert.true(
      model.useModalForDetails,
      "should return true when details includes a newline character"
    );
  });

  test("formats empty IP lists on creation without rewriting the description", function (assert) {
    const store = getOwner(this).lookup("service:store");
    const model = store.createRecord("staff-action-log", {
      action_name: "api_key_create",
      new_value: "allowed_ips: , description: default key",
    });

    assert.strictEqual(
      model.formattedDetails,
      "<b>New:</b>  Allowed IPs: None, description: default key<br/>",
      "only the empty IP field is localized"
    );
  });

  test("localizes default tokens and escapes API key updates", function (assert) {
    const store = getOwner(this).lookup("service:store");
    const model = store.createRecord("staff-action-log", {
      action_name: "api_key_update",
      previous_value:
        "allowed_ips: 2001:db8::/32, default, description: uses default",
      new_value: "allowed_ips: default, description: <script>alert(1)</script>",
    });

    assert.strictEqual(
      model.formattedDetails,
      "<b>New:</b>  Allowed IPs: Site default, description: &lt;script&gt;alert(1)&lt;/script&gt;<br/>" +
        "<b>Previous:</b>  Allowed IPs: 2001:db8::/32, Site default, description: uses default<br/>",
      "preserves CIDRs and description text without emitting raw HTML"
    );
  });

  test("does not rewrite allowed_ips text inside descriptions or unrelated actions", function (assert) {
    const store = getOwner(this).lookup("service:store");
    const descriptionOnly = store.createRecord("staff-action-log", {
      action_name: "api_key_update",
      new_value: "description: mentions allowed_ips: default",
    });
    const otherAction = store.createRecord("staff-action-log", {
      action_name: "change_site_setting",
      new_value: "allowed_ips: ",
    });

    assert.true(
      descriptionOnly.formattedDetails.includes(
        "<b>New:</b>  description: mentions allowed_ips: default"
      ),
      "does not rewrite allowed_ips when it is part of another field"
    );
    assert.true(
      otherAction.formattedDetails.includes("<b>New:</b>  allowed_ips: "),
      "does not alter non-API-key actions"
    );
  });
});
