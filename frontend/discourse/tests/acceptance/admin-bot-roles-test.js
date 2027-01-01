import {
  click,
  currentURL,
  visit,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { test } from "qunit";
import pretender from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

acceptance("Admin - Bot roles", function (needs) {
  needs.user({ admin: true });

  const absent = {
    state: "absent",
    can_grant: true,
    can_change: false,
    can_revoke: false,
    pending: null,
  };
  const moderator = '.admin-bot-role[data-role="moderator"]';

  needs.pretender((server, helper) => {
    let granted = false;
    server.get("/admin/users/-10.json", () =>
      helper.response({
        id: -10,
        username: "helper_bot",
        active: true,
        bot_roles: {
          admin: absent,
          moderator: granted
            ? {
                ...absent,
                state: "managed",
                can_grant: false,
                can_change: true,
                can_revoke: true,
                expires_at: null,
              }
            : absent,
        },
      })
    );
    server.put("/admin/users/-10/bot_roles/moderator.json", () => {
      granted = true;
      return helper.response({ success: "OK" });
    });
    server.put("/admin/users/-10/bot_roles/admin.json", () =>
      helper.response(403, { second_factor_challenge_nonce: "bot-nonce" })
    );
    server.get("/session/2fa.json", () =>
      helper.response({ totp_enabled: true, allowed_methods: [1] })
    );
  });

  // parity: users.pbc.bot-roles
  test("refreshes the role rows after an immediate moderator grant", async function (assert) {
    await visit("/admin/users/-10/helper_bot");
    await click(`${moderator} .bot-role-actions__grant`);
    await formKit().field("timeframe").select("forever");
    await formKit().submit();

    assert
      .dom(`${moderator} .value`)
      .includesText(
        i18n("admin.bot_roles.no_expiry"),
        "the granted state is rendered from the refreshed model"
      );
    assert
      .dom(`${moderator} .bot-role-actions__revoke`)
      .exists("the managed role can be revoked");
    assert
      .dom('.admin-bot-role[data-role="admin"] .bot-role-actions__grant')
      .exists("the admin role is independent");
  });

  // parity: users.pbc.bot-roles
  test("shows an overdue role with only revoke and disables revoke while it is pending", async function (assert) {
    pretender.get("/admin/users/-10.json", () => [
      200,
      { "Content-Type": "application/json" },
      JSON.stringify({
        id: -10,
        username: "helper_bot",
        active: true,
        bot_roles: {
          admin: {
            ...absent,
            state: "managed",
            overdue: true,
            can_grant: false,
            can_revoke: true,
            expires_at: "2026-10-01T12:00:00Z",
            granted_at: "2026-09-30T12:00:00Z",
            granted_by: null,
            key_audit: { count: 0 },
          },
          moderator: absent,
        },
      }),
    ]);
    let pendingRequest;
    pretender.delete(
      "/admin/users/-10/bot_roles/admin.json",
      (request) => {
        pendingRequest = request;
        return [204, {}, ""];
      },
      true
    );
    const admin = '.admin-bot-role[data-role="admin"]';
    const revoke = `${admin} .bot-role-actions__revoke`;
    await visit("/admin/users/-10/helper_bot");

    assert
      .dom(`${admin} .value`)
      .includesText(
        "removal pending",
        "the overdue role is marked as pending removal"
      );
    assert
      .dom(`${admin} .controls`)
      .includesText(
        "Granted on",
        "the grant date survives removal of the granter"
      );
    assert
      .dom(`${admin} .controls a`)
      .doesNotExist("a zero-key audit is not linked");
    assert
      .dom(
        `${admin} .bot-role-actions__grant, ${admin} .bot-role-actions__change`
      )
      .doesNotExist("neither grant nor change is offered");
    const revoking = click(revoke);
    await waitFor(`${revoke}[disabled]`);
    await waitUntil(() => pendingRequest);
    assert.dom(revoke).isDisabled("a second revoke cannot be sent");
    pretender.resolve(pendingRequest);
    await revoking;
  });

  // parity: logs.pbc.bot-role-key-audit-link
  test("ignores blank audit filters and keeps the username filter", async function (assert) {
    const queries = [];
    pretender.get("/admin/api/keys", (request) => {
      queries.push({ ...request.queryParams });
      return [
        200,
        { "Content-Type": "application/json" },
        JSON.stringify({ keys: [] }),
      ];
    });

    await visit(
      "/admin/api/keys?username=%20helper_bot%20&created_by_id=%20&created_from=&created_through=%20"
    );

    assert.deepEqual(
      queries.at(-1),
      { username: "helper_bot" },
      "only the normalized username is sent"
    );
    assert
      .dom(".admin-api_keys__filter")
      .includesText(
        i18n("admin.api_keys.filtered_by_username", { username: "helper_bot" }),
        "the username filter is visible"
      );
    assert
      .dom(".admin-api_keys__filter")
      .doesNotIncludeText(
        i18n("admin.bot_roles.key_filter"),
        "no audit filter is shown"
      );
  });

  test("clears the key audit filters after leaving the key list", async function (assert) {
    const queries = [];
    pretender.get("/admin/api/keys", (request) => {
      queries.push({ ...request.queryParams });
      return [
        200,
        { "Content-Type": "application/json" },
        JSON.stringify({ keys: [] }),
      ];
    });

    await visit(
      "/admin/api/keys?created_by_id=-10&created_from=2026-01-01&created_through=2026-12-01"
    );
    assert.strictEqual(
      queries.at(-1).created_by_id,
      "-10",
      "the key list initially uses the audit filters"
    );

    await visit("/admin/users/-10/helper_bot");
    await visit("/admin/api/keys");
    assert.deepEqual(
      queries.at(-1),
      {},
      "a later visit loads the unfiltered list"
    );
  });

  test("moves to the existing second-factor route when the request returns a nonce", async function (assert) {
    await visit("/admin/users/-10/helper_bot");
    await click('[data-role="admin"].bot-role-actions__grant');
    await formKit().submit();

    assert.strictEqual(
      currentURL(),
      "/session/2fa?nonce=bot-nonce",
      "the server-issued nonce is passed into the second-factor route"
    );
  });
});
