import { click, fillIn, findAll, visit } from "@ember/test-helpers";
import { test } from "qunit";
import sinon from "sinon";
import DiscourseURL from "discourse/lib/url";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import { i18n } from "discourse-i18n";

function visitUser(properties) {
  pretender.get("/admin/users/3.json", () =>
    response({
      id: 3,
      username: "sam",
      name: "Sam",
      title: "Helper",
      avatar_template: "/letter_avatar_proxy/v4/letter/s/f0a364/{size}.png",
      active: true,
      groups: [],
      ...properties,
    })
  );
  return visit("/admin/users/3/sam");
}

function button(label) {
  return findAll(".btn").find(
    (element) => element.textContent.trim() === i18n(label)
  );
}

function row(label) {
  return findAll(".display-row").find(
    (element) =>
      element.querySelector(".field")?.textContent.trim() === i18n(label)
  );
}

acceptance("Admin - User actions", function (needs) {
  needs.user({ admin: true });
  needs.site({
    groups: [
      { id: 42, automatic: false, name: "helpers" },
      { id: 43, automatic: false, name: "writers" },
    ],
  });

  // parity: users.show.log-out
  test("log out", async function (assert) {
    pretender.post("/admin/users/3/log_out", () => {
      assert.step("logged out");
      return response({ success: "OK" });
    });

    await visitUser();
    await click(button("admin.user.log_out"));

    assert.verifySteps(["logged out"]);
    assert.dom(".dialog-body").hasText(i18n("admin.user.logged_out"));
  });

  // parity: users.show.impersonate.button
  test("impersonate", async function (assert) {
    const redirect = sinon.stub(DiscourseURL, "redirectTo");
    pretender.post("/admin/impersonate", ({ requestBody }) => {
      assert.step(parsePostData(requestBody).username_or_email);
      return response({});
    });

    await visitUser({ can_impersonate: true });
    await click(".btn-impersonate");

    assert.verifySteps(["sam"]);
    assert.true(redirect.calledWith("/"));
  });

  // parity: users.show.impersonate.refused
  test("impersonate - says why it was refused", async function (assert) {
    pretender.post("/admin/impersonate", () => response(403, {}));

    await visitUser({ can_impersonate: true });
    await click(".btn-impersonate");

    assert.dom(".dialog-body").hasText(i18n("admin.impersonate.invalid"));
    assert.dom(".btn-impersonate").isEnabled();
  });

  // parity: users.show.deactivate
  test("deactivate, then activate again", async function (assert) {
    pretender.put("/admin/users/3/deactivate", () => response({}));
    pretender.put("/admin/users/3/activate", () => response({}));

    await visitUser({ can_deactivate: true });
    await click(button("admin.user.deactivate_account"));
    assert.dom(".value", row("admin.users.active")).hasText(i18n("no_value"));

    await click(button("admin.user.activate"));
    assert.dom(".value", row("admin.users.active")).hasText(i18n("yes_value"));
    assert.dom(button("admin.user.deactivate_account")).exists();
  });

  // parity: users.show.send-activation-email
  test("send the activation email", async function (assert) {
    pretender.post("/u/action/send_activation_email", ({ requestBody }) => {
      assert.step(parsePostData(requestBody).username);
      return response({});
    });

    await visitUser({ active: false, can_send_activation_email: true });
    await click(button("admin.user.send_activation_email"));

    assert.verifySteps(["sam"]);
    assert
      .dom(".dialog-body")
      .hasText(i18n("admin.user.activation_email_sent"));
  });

  // parity: users.show.reset-bounce-score
  test("reset the bounce score", async function (assert) {
    pretender.post("/admin/users/3/reset-bounce-score", () => response({}));

    await visitUser({
      bounce_score: 5,
      reset_bounce_score_after: "2030-01-01T00:00:00Z",
    });
    await click(button("admin.user.reset_bounce_score.label"));

    assert.strictEqual(
      button("admin.user.reset_bounce_score.label"),
      undefined
    );
    assert.dom(".value", row("admin.user.bounce_score")).hasText("0");
  });

  // parity: users.show.revoke-admin
  test("revoke admin, without a confirmation", async function (assert) {
    pretender.put("/admin/users/3/revoke_admin", () =>
      response({ can_be_anonymized: true })
    );

    await visitUser({ admin: true, can_revoke_admin: true });
    assert.dom(".btn-anonymize").doesNotExist();

    await click(button("admin.user.revoke_admin"));

    assert.dom(".grant-admin").exists();
    assert.dom(".btn-anonymize").exists("what the user can now undergo");
  });

  // parity: users.show.revoke-moderation
  test("revoke moderation, without a confirmation", async function (assert) {
    pretender.put("/admin/users/3/revoke_moderation", () => response({}));

    await visitUser({ moderator: true, can_revoke_moderation: true });
    await click(button("admin.user.revoke_moderation"));

    assert.dom(".grant-moderation").exists();
  });

  // parity: users.show.trust-level.restore
  // parity: users.show.trust-level.refused
  test("a changed trust level can be put back, and a refusal is shown", async function (assert) {
    pretender.put("/admin/users/3/trust_level", () =>
      response(422, { errors: ["Not enough days visited"] })
    );

    await visitUser({ trust_level: 1, can_change_trust_level: true });
    const level = selectKit(".change-trust-level-dropdown");
    await level.expand();
    await level.selectRowByValue(2);
    await click(".display-row .cancel");
    assert.strictEqual(level.header().value(), "1");
    assert.dom(".display-row .cancel").doesNotExist();

    await level.expand();
    await level.selectRowByValue(2);
    await click(".display-row .ok");
    assert.dom(".dialog-body").hasText("Not enough days visited");
  });

  // parity: users.show.clear-penalty-history
  test("clear the penalty history", async function (assert) {
    pretender.delete("/admin/users/3/penalty_history", () => response({}));

    await visitUser({ tl3_requirements: { penalty_counts: { total: 2 } } });
    assert.dom(".clear-penalty-history .value").hasText("2");

    await click(".clear-penalty-history .btn");
    assert.dom(".clear-penalty-history").doesNotExist();
  });

  // parity: users.show.edit-name
  // parity: users.show.edit-title
  test("name and title are saved, and put back when refused", async function (assert) {
    const saved = [];
    let refuse = false;
    pretender.put("/u/sam.json", ({ requestBody }) => {
      saved.push(parsePostData(requestBody));
      return refuse
        ? response(422, { errors: ["Too long"] })
        : response({ user: {} });
    });

    await visitUser();
    const change = async (label, value) => {
      await click(row(label).querySelector(".controls .btn"));
      await fillIn(row(label).querySelector("input"), value);
      await click(row(label).querySelector(".controls .btn"));
    };

    await change("user.name.title", "Samuel");
    await change("user.title.title", "Guide");
    assert.deepEqual(saved, [{ name: "Samuel" }, { title: "Guide" }]);
    assert.dom(".value", row("user.name.title")).hasText("Samuel");
    assert.dom(".value", row("user.title.title")).hasText("Guide");

    refuse = true;
    await change("user.title.title", "Guide of guides");
    assert.dom(".dialog-body").includesText("Too long");
    assert.dom(".value", row("user.title.title")).hasText("Guide");
  });

  // parity: users.show.primary-group
  test("the primary group is saved or put back", async function (assert) {
    pretender.put("/admin/users/3/primary_group", ({ requestBody }) => {
      assert.step(parsePostData(requestBody).primary_group_id);
      return response({});
    });

    await visitUser({
      groups: [
        { id: 42, automatic: false, name: "helpers" },
        { id: 43, automatic: false, name: "writers" },
      ],
      primary_group_id: 42,
    });
    const primary = () => row("admin.groups.primary");
    const choose = async (id) => {
      const group = selectKit(
        ".admin-user__custom-groups + .display-row .combo-box"
      );
      await group.expand();
      await group.selectRowByValue(id);
    };

    await choose(43);
    await click(primary().querySelector(".cancel"));
    assert.dom(".value", primary()).hasText("helpers");

    await choose(43);
    await click(primary().querySelector(".ok"));
    assert.verifySteps(["43"]);
    assert.dom(".ok", primary()).doesNotExist();
    assert.dom(".value", primary()).hasText("writers");
  });

  // parity: users.show.delete-associated-accounts
  test("delete associated accounts after a confirmation", async function (assert) {
    pretender.put("/admin/users/3/delete_associated_accounts", () => {
      assert.step("deleted");
      return response({});
    });

    await visitUser({
      email: "sam@example.com",
      associated_accounts: [{ name: "github", description: "sam-gh" }],
    });
    assert.dom(".associations .value").hasText("github (sam-gh)");

    await click(".associations .btn-danger");
    assert
      .dom(".dialog-body")
      .hasText(i18n("admin.user.delete_associated_accounts_confirm"));
    assert.verifySteps([]);

    await click(".dialog-footer .btn-primary");
    assert.verifySteps(["deleted"]);
  });

  // parity: users.show.anonymize
  test("anonymize asks first and says when it failed", async function (assert) {
    pretender.put("/admin/users/3/anonymize.json", () => {
      assert.step("anonymize");
      return response({ success: false });
    });

    await visitUser({ can_be_anonymized: true });
    await click(".btn-anonymize");
    assert
      .dom(".delete-user-modal .dialog-body")
      .hasText(i18n("admin.user.anonymize_confirm"));
    assert.verifySteps([]);

    await click(".delete-user-modal .btn-danger");
    assert.verifySteps(["anonymize"]);
    assert.dom(".dialog-body").hasText(i18n("admin.user.anonymize_failed"));
  });

  // parity: users.show.delete-posts.confirm
  test("deleting all posts waits for the typed confirmation", async function (assert) {
    await visitUser({ can_delete_all_posts: true, post_count: 4 });
    await click(button("admin.user.delete_posts.button"));

    const text = i18n("admin.user.delete_posts.confirmation.text", {
      username: "sam",
      post_count: 4,
    });
    assert.dom(".d-modal .btn-danger").isDisabled();
    await fillIn(".d-modal input", text);
    assert.dom(".d-modal .btn-danger").isEnabled();
  });

  // parity: users.show.delete-posts.enqueued
  test("deleting many posts happens in the background", async function (assert) {
    pretender.post("/admin/users/3/delete_posts_decider", () =>
      response({ job_enqueued: true })
    );

    await visitUser({ can_delete_all_posts: true, post_count: 400 });
    await click(button("admin.user.delete_posts.button"));
    await fillIn(
      ".d-modal input",
      i18n("admin.user.delete_posts.confirmation.text", {
        username: "sam",
        post_count: 400,
      })
    );
    await click(".d-modal .btn-danger");

    assert.dom(".d-modal").doesNotExist();
    assert
      .dom(".dialog-body")
      .hasText(
        i18n("admin.user.delete_posts.all_enqueued", { username: "sam" })
      );
  });

  // parity: users.show.discourse-connect
  // parity: users.show.discourse-connect.delete
  test("the DiscourseConnect record: details on request, delete after a confirmation", async function (assert) {
    pretender.get("/u/sam/sso-email.json", () =>
      response({ email: "sam@idp.example.com" })
    );
    pretender.get("/u/sam/sso-payload.json", () =>
      response({ payload: "external_id=9&name=Sam" })
    );
    pretender.delete("/admin/users/3/sso_record.json", () => response({}));

    await visitUser({
      can_delete_sso_record: true,
      single_sign_on_record: { external_id: "9", external_username: "sam_idp" },
    });
    const id = () => row("admin.user.discourse_connect.external_id");
    const email = row("admin.user.discourse_connect.external_email");
    const payload = row("admin.user.discourse_connect.last_payload");
    assert.dom(".value", id()).hasText("9");
    assert.dom(".value", email).doesNotExist();

    await click(email.querySelector(".btn"));
    assert.dom(".value", email).hasText("sam@idp.example.com");
    await click(payload.querySelector(".btn"));
    assert.dom(".value", payload).hasText("external_id=9 name=Sam");

    await click(id().querySelector(".btn-danger"));
    assert
      .dom(".dialog-body")
      .hasText(i18n("admin.user.discourse_connect.confirm_delete"));
    await click(".dialog-footer .btn-primary");
    assert.strictEqual(id(), undefined);
  });
});
