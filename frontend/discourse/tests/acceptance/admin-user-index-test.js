import { click, currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { SECOND_FACTOR_METHODS } from "discourse/models/user";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

const { TOTP, BACKUP_CODE, SECURITY_KEY } = SECOND_FACTOR_METHODS;
let deleteAndBlock;
let deleteData;

acceptance("Admin - User Index", function (needs) {
  needs.user();

  needs.site({
    groups: [
      {
        id: 42,
        automatic: false,
        name: "Macdonald",
        flair_url: null,
        flair_bg_color: null,
        flair_color: null,
      },
    ],
  });

  needs.pretender((server, helper) => {
    server.put("/users/sam/preferences/username", () => {
      return helper.response({ id: 2, username: "new-sam" });
    });

    server.get("/admin/users/-1234.json", () =>
      helper.response({
        id: -1234,
        username: "helper_bot",
        name: "Helper bot",
        sources: [
          { label: "Connected service", url: "/admin/config/about" },
          { label: "Former integration" },
        ],
        active: true,
        admin: false,
        moderator: false,
        avatar_template: "/letter_avatar_proxy/v4/letter/h/f0a364/{size}.png",
      })
    );

    server.get("/admin/users/3.json", () => {
      return helper.response({
        id: 3,
        username: "user1",
        name: null,
        avatar_template: "/letter_avatar_proxy/v4/letter/b/f0a364/{size}.png",
        active: true,
        admin: false,
        moderator: false,
        trust_level: 1,
        can_change_trust_level: true,
        can_grant_admin: true,
        can_revoke_admin: false,
        can_grant_moderation: true,
        can_revoke_moderation: false,
      });
    });

    server.put("/admin/users/3/grant_admin", () => {
      return helper.response({
        success: "OK",
        email_confirmation_required: true,
      });
    });

    server.get("/admin/users/4.json", () => {
      return helper.response({
        id: 4,
        username: "user2",
        name: null,
        avatar_template: "/letter_avatar_proxy/v4/letter/b/f0a364/{size}.png",
        active: true,
        admin: false,
        moderator: false,
        can_grant_admin: true,
        can_revoke_admin: false,
        can_grant_moderation: true,
        can_revoke_moderation: false,
      });
    });

    server.get("/admin/users/7.json", () => {
      return helper.response({
        id: 7,
        username: "jimmy",
        name: "Jimmy Johnson",
        avatar_template: "/letter_avatar_proxy/v4/letter/b/f0a364/{size}.png",
        active: true,
        admin: false,
        moderator: false,
        can_grant_admin: true,
        can_revoke_admin: false,
        can_grant_moderation: true,
        can_revoke_moderation: false,
        second_factor_enabled: true,
        can_disable_second_factor: true,
      });
    });

    server.put("/admin/users/4/grant_admin", () => {
      return helper.response(403, {
        second_factor_challenge_nonce: "some-nonce",
      });
    });

    server.get("/session/2fa.json", () => {
      return helper.response(200, {
        totp_enabled: true,
        backup_enabled: true,
        security_keys_enabled: true,
        allowed_methods: [TOTP, BACKUP_CODE, SECURITY_KEY],
      });
    });

    server.get("/admin/users/5.json", () => {
      return helper.response({
        id: 5,
        username: "user5",
        name: null,
        avatar_template: "/letter_avatar_proxy/v4/letter/b/f0a364/{size}.png",
        active: true,
        can_be_deleted: true,
        post_count: 0,
      });
    });

    server.delete("/admin/users/5.json", (request) => {
      const data = helper.parsePostData(request.requestBody);

      deleteData = data;
      deleteAndBlock = !!(data.block_email || data.block_ip || data.block_urls);

      return helper.response({});
    });

    server.get("/admin/users/6.json", () => {
      return helper.response({
        id: 6,
        username: "user6",
        name: null,
        avatar_template: "/letter_avatar_proxy/v4/letter/b/f0a364/{size}.png",
        active: true,
        admin: false,
        moderator: false,
        can_grant_admin: true,
        can_revoke_admin: false,
      });
    });

    server.put("/admin/users/6/grant_admin", () => {
      return helper.response(403, {
        error: "A message with <strong>bold</strong> text.",
        html_message: true,
      });
    });

    server.put("/admin/users/7/disable_second_factor", () => {
      return helper.response({ success: "OK" });
    });

    server.get("/admin/users/8.json", () => {
      return helper.response({
        id: 8,
        username: "admin_user",
        name: "Admin User",
        avatar_template: "/letter_avatar_proxy/v4/letter/a/f0a364/{size}.png",
        active: true,
        admin: true,
        moderator: false,
        can_be_deleted: false,
        post_count: 10,
      });
    });

    server.get("/admin/users/9.json", () => {
      return helper.response({
        id: 9,
        username: "regular_user",
        name: "Regular User",
        avatar_template: "/letter_avatar_proxy/v4/letter/r/f0a364/{size}.png",
        active: true,
        admin: false,
        moderator: false,
        can_be_deleted: false,
        post_count: 100,
      });
    });

    server.get("/admin/users/10.json", () => {
      return helper.response({
        id: 10,
        username: "moderator_user",
        name: "Moderator User",
        avatar_template: "/letter_avatar_proxy/v4/letter/m/f0a364/{size}.png",
        active: true,
        admin: false,
        moderator: true,
        can_be_deleted: false,
        post_count: 150,
      });
    });

    server.get("/admin/users/11.json", () => {
      return helper.response({
        id: 11,
        username: "admin_with_posts",
        name: "Admin With Posts",
        avatar_template: "/letter_avatar_proxy/v4/letter/a/f0a364/{size}.png",
        active: true,
        admin: true,
        moderator: false,
        can_delete_all_posts: false,
        post_count: 50,
      });
    });

    server.get("/admin/users/12.json", () => {
      return helper.response({
        id: 12,
        username: "moderator_with_posts",
        name: "Moderator With Posts",
        avatar_template: "/letter_avatar_proxy/v4/letter/m/f0a364/{size}.png",
        active: true,
        admin: false,
        moderator: true,
        can_delete_all_posts: false,
        post_count: 50,
      });
    });

    server.get("/admin/users/13.json", () => {
      return helper.response({
        id: 13,
        username: "merge_source",
        name: null,
        avatar_template: "/letter_avatar_proxy/v4/letter/m/f0a364/{size}.png",
        active: true,
        admin: false,
        moderator: false,
        can_be_merged: true,
      });
    });

    server.get("/u/search/users", () => {
      return helper.response({
        users: [
          {
            username: "merge_target",
            name: null,
            avatar_template:
              "/letter_avatar_proxy/v4/letter/m/f0a364/{size}.png",
          },
        ],
      });
    });
  });

  needs.hooks.beforeEach(() => {
    deleteAndBlock = null;
    deleteData = null;
  });

  // parity: users.show.bot.identified
  test("identifies bot accounts on the user details page", async function (assert) {
    await visit("/admin/users/-1234/helper_bot");
    assert
      .dom(".admin-user__bot-indicator .value")
      .hasText(i18n("admin.user.bot"), "the bot account is identified");
    assert
      .dom(".admin-user__bot-indicator .d-icon-robot")
      .exists("the indicator includes the bot icon");

    await visit("/admin/users/2/sam");
    assert
      .dom(".admin-user__bot-indicator")
      .doesNotExist("human accounts have no bot indicator");
    assert
      .dom("section.details:first-of-type .admin-user__api-keys")
      .doesNotExist("human accounts keep API keys out of top details");
    assert
      .dom(".admin-user__api-keys a[href='/admin/api/keys?username=sam']")
      .hasText(
        i18n("admin.api.manage_keys"),
        "filters managed keys to the human account"
      );
  });

  // parity: users.show.bot.sources
  test("shows links and plain labels for a bot's sources", async function (assert) {
    await visit("/admin/users/-1234/helper_bot");

    assert
      .dom(".admin-user__bot-source a")
      .hasText("Connected service", "shows the source label")
      .hasAttribute("href", "/admin/config/about", "links to the source");
    assert
      .dom(".admin-user__bot-source .value")
      .includesText(
        "Former integration",
        "shows sources without a URL as text"
      );
    assert
      .dom(".admin-user__bot-source a")
      .exists({ count: 1 }, "only linked sources have anchors");
  });

  test("lists the trust levels by number and name", async function (assert) {
    await visit("/admin/users/3/user1");

    const trustLevel = selectKit(".change-trust-level-dropdown");
    assert.strictEqual(trustLevel.header().label(), "1: basic user");

    await trustLevel.expand();
    assert
      .dom(".change-trust-level-dropdown .select-kit-row[data-value='0']")
      .hasText("0: new user");
  });

  // parity: users.show.edit-username
  test("can edit username", async function (assert) {
    await visit("/admin/users/2/sam");

    assert.dom(".display-row.username .value").hasText("sam");

    // Trying cancel.
    await click(".display-row.username button");
    await fillIn(".display-row.username .value input", "new-sam");
    await click(".display-row.username a");
    assert.dom(".display-row.username .value").hasText("sam");

    // Doing edit.
    await click(".display-row.username button");
    await fillIn(".display-row.username .value input", "new-sam");
    await click(".display-row.username button");
    assert.dom(".display-row.username .value").hasText("new-sam");
  });

  // parity: users.show.post-edits.count
  test("shows the number of post edits", async function (assert) {
    await visit("/admin/users/1/eviltrout");

    assert.dom(".post-edits-count .value").hasText("6");

    assert
      .dom(".post-edits-count .controls .btn.btn-icon")
      .exists("View edits button exists");
  });

  // parity: users.show.post-edits.report-link
  test("a link to view post edits report exists", async function (assert) {
    await visit("/admin/users/1/eviltrout");

    let filter = encodeURIComponent('{"editor":"eviltrout"}');

    await click(".post-edits-count .controls .btn.btn-icon");

    assert.strictEqual(
      currentURL(),
      `/admin/reports/post_edits?filters=${filter}`,
      "it redirects to the right admin report"
    );
  });

  // parity: users.show.post-edits.hidden-when-zero
  test("hides the 'view Edits' button if the count is zero", async function (assert) {
    await visit("/admin/users/2/sam");

    assert
      .dom(".post-edits-count .controls .btn.btn-icon")
      .doesNotExist("View Edits button not present");
  });

  // parity: users.show.groups.unsaved-cleared
  test("will clear unsaved groups when switching user", async function (assert) {
    await visit("/admin/users/2/sam");

    assert
      .dom(".display-row.username .value")
      .hasText("sam", "the name should be correct");

    const groupChooser = selectKit(".group-chooser");
    await groupChooser.expand();
    await groupChooser.selectRowByValue(42);
    assert.strictEqual(
      groupChooser.header().value(),
      "42",
      "group should be set"
    );

    await visit("/admin/users/1/eviltrout");

    assert
      .dom(".display-row.username .value")
      .hasText("eviltrout", "the name should be correct");

    assert
      .dom('.group-chooser span[title="Macdonald"]')
      .doesNotExist("group should not be set");
  });

  // parity: users.show.grant-admin.confirm
  test("grant admin - shows the confirmation dialog", async function (assert) {
    await visit("/admin/users/3/user1");
    await click(".grant-admin");
    assert.dom(".dialog-content").exists();
    assert.dom(".dialog-body").hasText(i18n("admin.user.grant_admin_confirm"));

    await click(".dialog-footer .btn-primary");
  });

  // parity: users.show.grant-admin.confirm-html
  test("grant admin - optionally allows HTML to be shown in the confirmation dialog", async function (assert) {
    await visit("/admin/users/6/user6");
    await click(".grant-admin");
    assert.dom(".dialog-content").exists();

    assert
      .dom(".dialog-content .dialog-body strong")
      .exists("HTML is rendered in the dialog");
  });

  // parity: users.show.grant-admin.2fa-redirect
  test("grant admin - redirects to the 2fa page", async function (assert) {
    await visit("/admin/users/4/user2");
    await click(".grant-admin");
    assert.strictEqual(
      currentURL(),
      "/session/2fa?nonce=some-nonce",
      "user is redirected to the 2FA page"
    );
  });

  // parity: users.show.disable-2fa
  test("disable 2fa - shows the confirmation dialog", async function (assert) {
    await visit("/admin/users/7/jimmy");
    await click(".disable-second-factor");
    assert.dom(".dialog-content").exists();
    assert
      .dom(".dialog-body")
      .hasText(i18n("admin.user.disable_second_factor_confirm"));

    await click(".dialog-footer .btn-primary");
  });

  // parity: users.show.delete
  test("delete user - delete without blocking works as expected", async function (assert) {
    await visit("/admin/users/5/user5");

    const dropdown = selectKit(".btn-user-delete");
    await dropdown.expand();
    await dropdown.selectRowByValue("delete_dont_block");

    assert
      .dom("#dialog-title")
      .hasText(i18n("admin.user.delete_confirm_title"), "dialog has a title");

    await click(
      ".delete-user-modal.delete-dont-block .dialog-footer .btn-danger"
    );

    assert.false(deleteAndBlock, "user does not get blocked");
  });

  // parity: users.show.delete.block
  test("delete user - delete and block works as expected", async function (assert) {
    await visit("/admin/users/5/user5");

    const dropdown = selectKit(".btn-user-delete");
    await dropdown.expand();
    await dropdown.selectRowByValue("delete_and_block");

    await click(
      ".delete-user-modal.delete-and-block .dialog-footer .btn-danger"
    );

    assert.true(deleteAndBlock, "user does get blocked");
  });

  // parity: users.show.delete.block-email-only
  test("delete user - delete and block email only blocks the email, not the IP", async function (assert) {
    await visit("/admin/users/5/user5");

    const dropdown = selectKit(".btn-user-delete");
    await dropdown.expand();
    await dropdown.selectRowByValue("delete_and_block_email");

    await click(
      ".delete-user-modal.delete-and-block .dialog-footer .btn-danger"
    );

    assert.strictEqual(deleteData.block_email, "true", "blocks the email");
    assert.strictEqual(deleteData.block_ip, undefined, "does not block the IP");
    assert.strictEqual(
      deleteData.block_urls,
      undefined,
      "does not block external URLs"
    );
  });

  // parity: users.show.delete.explanation
  test("delete explanation - shows admin-specific message when admin cannot be deleted", async function (assert) {
    await visit("/admin/users/8/admin_user");

    assert
      .dom(".delete-explanation")
      .hasText(
        i18n("admin.user.delete_forbidden_because_admin"),
        "shows the admin delete forbidden message"
      );
  });

  // parity: users.show.delete.explanation
  test("delete explanation - shows post-based message when moderators cannot be deleted", async function (assert) {
    await visit("/admin/users/10/moderator_user");

    assert.dom(".delete-explanation").includesText(
      i18n("admin.user.delete_forbidden", {
        count: this.siteSettings.delete_user_max_post_age,
      }),
      "moderators get the post-based message"
    );

    assert
      .dom(".delete-explanation")
      .doesNotIncludeText(
        i18n("admin.user.delete_forbidden_because_admin"),
        "moderators don't get the admin-specific message"
      );
  });

  // parity: users.show.delete.explanation
  test("delete explanation - shows post-based message when regular user cannot be deleted", async function (assert) {
    await visit("/admin/users/9/regular_user");

    assert.dom(".delete-explanation").includesText(
      i18n("admin.user.delete_forbidden", {
        count: this.siteSettings.delete_user_max_post_age,
      }),
      "shows the post-based delete forbidden message"
    );
  });

  // parity: users.show.delete.explanation
  test("delete explanation - not shown when user can be deleted", async function (assert) {
    await visit("/admin/users/5/user5");

    assert
      .dom(".delete-explanation")
      .doesNotExist(
        "delete explanation is not shown for users who can be deleted"
      );
  });

  // parity: users.show.delete-posts.explanation
  test("delete all posts explanation - shows admin-specific message when admin's posts cannot be deleted", async function (assert) {
    await visit("/admin/users/11/admin_with_posts");

    assert
      .dom(".delete-all-posts-explanation")
      .hasText(
        i18n("admin.user.delete_posts_forbidden_because_admin"),
        "shows the admin delete posts forbidden message"
      );
  });

  // parity: users.show.delete-posts.explanation
  test("delete all posts explanation - moderators get post-based message, not admin message", async function (assert) {
    await visit("/admin/users/12/moderator_with_posts");

    assert
      .dom(".delete-all-posts-explanation")
      .doesNotIncludeText(
        i18n("admin.user.delete_posts_forbidden_because_admin"),
        "moderators don't get the admin-specific message for delete posts"
      );
  });

  // parity: users.show.delete-posts.too-many
  test("delete all posts explanation - names the limit when the user has more posts", async function (assert) {
    this.siteSettings.delete_all_posts_max = 49;
    await visit("/admin/users/12/moderator_with_posts");

    assert
      .dom(".delete-all-posts-explanation")
      .hasText(
        i18n("admin.user.cant_delete_all_too_many_posts", { count: 49 })
      );
  });

  // parity: users.show.bounce-score
  test("the bounce score is explained against the site's threshold", async function (assert) {
    this.siteSettings.bounce_score_threshold = 4;

    for (const [bounce_score, explanation] of [
      [0, "none"],
      [3.9, "some"],
      [4, "threshold_reached"],
    ]) {
      pretender.get("/admin/users/14.json", () =>
        response({ id: 14, username: "bouncy", bounce_score })
      );
      await visit("/admin");
      await visit("/admin/users/14/bouncy");

      assert
        .dom(".bounce-score .controls")
        .includesText(
          i18n(`admin.user.bounce_score_explanation.${explanation}`)
        );
    }
  });

  // parity: users.show.email.auth-overrides
  test("emails that login overrides say so", async function (assert) {
    await visit("/admin/users/12/moderator_with_posts");
    assert
      .dom(".display-row.email .controls")
      .doesNotIncludeText(i18n("user.email.auth_override_instructions"));

    this.siteSettings.auth_overrides_email = true;
    await visit("/admin");
    await visit("/admin/users/12/moderator_with_posts");
    assert
      .dom(".display-row.email .controls")
      .hasText(i18n("user.email.auth_override_instructions"));
  });

  // parity: users.show.merge
  test("merge user - the chosen target user is carried to the confirmation", async function (assert) {
    await visit("/admin/users/13/merge_source");
    await click(".btn-user-merge");

    assert
      .dom(".d-modal__footer .btn-primary")
      .isDisabled("cannot merge before a target user is chosen");

    const targetUser = selectKit(".d-modal .email-group-user-chooser");
    await targetUser.expand();
    await targetUser.fillInFilter("merge_target");
    await targetUser.selectRowByValue("merge_target");

    assert
      .dom(".d-modal__footer .btn-primary")
      .isEnabled("can merge once a target user is chosen");

    await click(".d-modal__footer .btn-primary");

    assert.dom(".d-modal__body").includesText(
      i18n("admin.user.merge.confirmation.text", {
        username: "merge_source",
        targetUsername: "merge_target",
      }),
      "asks to confirm merging into the chosen user"
    );
  });

  test("will clear unsaved groups when switching user with the new controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    await visit("/admin/users/2/sam");

    const groups = dSelect(".admin-user__custom-groups .d-select");
    await groups.selectByName("Macdonald");
    await groups.close();
    assert.dSelect(groups).hasValue(42, "group should be set");
    assert.dom(".admin-user__custom-groups .controls .ok").exists();

    await visit("/admin/users/1/eviltrout");
    assert.dSelect(groups).hasNoSelection("group should not be set");
  });

  test("merge user - the chosen target user is carried to the confirmation with the new controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    await visit("/admin/users/13/merge_source");
    await click(".btn-user-merge");

    assert.dom(".d-modal__footer .btn-primary").isDisabled();

    const targetUser = dSelect(".d-modal .d-select");
    await targetUser.search("merge_target");
    await targetUser.selectByName("merge_target");
    assert.dom(".d-modal__footer .btn-primary").isEnabled();

    await click(".d-modal__footer .btn-primary");
    assert.dom(".d-modal__body").includesText(
      i18n("admin.user.merge.confirmation.text", {
        username: "merge_source",
        targetUsername: "merge_target",
      })
    );
  });
});

acceptance("Admin - User Index - new select controls", function (needs) {
  needs.user();
  needs.settings({ enable_new_select_controls: true });

  let savedPrimaryGroup;

  needs.pretender((server, helper) => {
    savedPrimaryGroup = undefined;

    server.get("/admin/users/20.json", () =>
      helper.response({
        id: 20,
        username: "night_rider",
        active: true,
        trust_level: 1,
        can_change_trust_level: true,
        primary_group_id: 42,
        groups: [
          { id: 10, name: "trust_level_0", automatic: true },
          { id: 42, name: "riders", full_name: "Night riders" },
          { id: 43, name: "goths", full_name: "Goths" },
        ],
        avatar_template: "/letter_avatar_proxy/v4/letter/n/f0a364/{size}.png",
      })
    );
    server.get("/admin/users/21.json", () =>
      helper.response({
        id: 21,
        username: "locked_rider",
        active: true,
        trust_level: 0,
        can_change_trust_level: false,
        avatar_template: "/letter_avatar_proxy/v4/letter/l/f0a364/{size}.png",
      })
    );
    server.put("/admin/users/20/primary_group", (request) => {
      savedPrimaryGroup = new URLSearchParams(request.requestBody).get(
        "primary_group_id"
      );
      return helper.response({});
    });
  });

  test("picks a trust level, and picks and removes the primary group", async function (assert) {
    const select = ".change-trust-level-dropdown.d-select";
    await visit("/admin/users/20/night_rider");

    assert
      .dom(`${select} .trust-level-option`)
      .hasText("Basic user Level 1", "the field names the level");
    assert
      .dom(dSelect(select).combobox())
      .hasAria("labelledby", /\badmin-user-trust-level-label\b/);

    await dSelect(select).open();
    assert.deepEqual(
      dSelect(select)
        .optionElements()
        .map((option) => option.textContent.trim().replace(/\s+/g, " ")),
      [
        "New user Level 0",
        "Basic user Level 1",
        "Member Level 2",
        "Regular Level 3",
        "Leader Level 4",
      ],
      "the options read like the field"
    );

    await dSelect(select).select(0);
    assert.dom(`${select} .trust-level-option`).hasText("New user Level 0");
    assert
      .dom(".admin-user__trust-level ~ div .ok")
      .exists("offers to save the change");

    await click(".admin-user__trust-level ~ div .cancel");
    assert.dom(`${select} .trust-level-option`).hasText("Basic user Level 1");

    const groupSelect = ".admin-user__primary-group .d-select";

    assert.dSelect(groupSelect).hasValue(42);
    assert
      .dom(dSelect(groupSelect).combobox())
      .hasAria("labelledby", "admin-user-primary-group-label");

    await dSelect(groupSelect).open();
    assert
      .dSelect(groupSelect)
      .hasNoOption(10, "automatic groups can't be primary");
    await dSelect(groupSelect).select(43);
    await click(".admin-user__primary-group .ok");
    assert.strictEqual(savedPrimaryGroup, "43");
    assert
      .dom(".admin-user__primary-group .ok")
      .doesNotExist("nothing left to save");

    await dSelect(groupSelect).clear();
    assert.dSelect(groupSelect).hasPlaceholder(i18n("admin.groups.no_primary"));
    await click(".admin-user__primary-group .ok");
    assert.strictEqual(savedPrimaryGroup, "", "no primary group is saved");
  });

  test("shows a trust level that can't be changed", async function (assert) {
    const select = ".change-trust-level-dropdown.d-select";
    await visit("/admin/users/21/locked_rider");

    assert.dom(`${select} .trust-level-option`).hasText("New user Level 0");
    assert.dSelect(select).isDisabled();
  });
});

const INTERACTIVE_BOT_SWITCH = ".interactive-bot .d-toggle-switch__checkbox";

function botInteractivityFixtures(server, helper) {
  [-1234, -1, 0, 3].forEach((id) => {
    server.get(`/admin/users/${id}.json`, () =>
      helper.response({
        id,
        username: "helper_bot",
        active: true,
        interactive_bot: id === 0,
        avatar_template: "/letter_avatar_proxy/v4/letter/h/f0a364/{size}.png",
      })
    );
  });
}

acceptance("Admin - Bot interactivity", function (needs) {
  needs.user({ admin: true });
  let updates;
  let failUpdate;

  needs.pretender((server, helper) => {
    updates = [];
    failUpdate = false;
    botInteractivityFixtures(server, helper);
    server.put("/admin/users/:id/interactive_bot.json", (request) => {
      updates.push({
        id: request.params.id,
        ...JSON.parse(request.requestBody),
      });
      return failUpdate
        ? helper.response(422, { errors: ["Could not update bot"] })
        : [204, {}, ""];
    });
  });

  // parity: users.show.bot.interactivity
  test("admins can enable and disable interactivity with a 204 response", async function (assert) {
    await visit("/admin/users/-1234/helper_bot");
    assert
      .dom(INTERACTIVE_BOT_SWITCH)
      .hasAttribute(
        "aria-checked",
        "false",
        "reflects the returned admin model"
      );
    await click(INTERACTIVE_BOT_SWITCH);
    assert
      .dom(INTERACTIVE_BOT_SWITCH)
      .hasAttribute("aria-checked", "true", "enables without a response body");
    await click(INTERACTIVE_BOT_SWITCH);
    assert
      .dom(INTERACTIVE_BOT_SWITCH)
      .hasAttribute("aria-checked", "false", "can disable again");
    assert.deepEqual(
      updates,
      [
        { id: "-1234", interactive_bot: true },
        { id: "-1234", interactive_bot: false },
      ],
      "sends explicit boolean values to the bot endpoint"
    );
  });

  // parity: users.show.bot.interactivity.editable
  test("zero-id bots are editable but system and human users are not", async function (assert) {
    await visit("/admin/users/0/helper_bot");
    assert
      .dom(INTERACTIVE_BOT_SWITCH)
      .hasAttribute(
        "aria-checked",
        "true",
        "zero-id bot reflects its enabled state"
      );
    for (const id of [-1, 3]) {
      await visit(`/admin/users/${id}/helper_bot`);
      assert
        .dom(INTERACTIVE_BOT_SWITCH)
        .doesNotExist(`user ${id} has no interactivity control`);
    }
  });

  // parity: users.show.bot.interactivity.error
  test("failed updates retain the previous state and display an error", async function (assert) {
    failUpdate = true;
    await visit("/admin/users/-1234/helper_bot");
    await click(INTERACTIVE_BOT_SWITCH);
    assert
      .dom(INTERACTIVE_BOT_SWITCH)
      .hasAttribute("aria-checked", "false", "the previous state is retained");
    assert
      .dom(".dialog-body")
      .includesText("Could not update bot", "the error is displayed");
  });
});

acceptance("Admin - Bot interactivity - moderator", function (needs) {
  needs.user({ admin: false, moderator: true });
  needs.pretender(botInteractivityFixtures);

  // parity: users.show.bot.interactivity.moderator
  test("moderators cannot toggle bot interactivity", async function (assert) {
    await visit("/admin/users/-1234/helper_bot");
    assert
      .dom(INTERACTIVE_BOT_SWITCH)
      .doesNotExist("only admins see the control");
  });
});
