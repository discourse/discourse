import {
  click,
  currentRouteName,
  fillIn,
  focus,
  visit,
} from "@ember/test-helpers";
import { test } from "qunit";
import sinon from "sinon";
import { cloneJSON } from "discourse/lib/object";
import DiscourseURL from "discourse/lib/url";
import pretender, {
  fixturesByUrl,
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

acceptance("User Preferences - Account", function (needs) {
  needs.user({ can_upload_avatar: true });

  let customUserProps = {};
  let pickAvatarRequestData = null;
  const gravatarUploadId = 123456789;
  const associatedAccountAvatars = [
    {
      id: 12,
      name: "facebook",
      upload_id: 42,
      avatar_template: "/images/provider.png",
    },
    {
      id: 13,
      name: "github",
      upload_id: 43,
      avatar_template: "/images/another-provider.png",
    },
  ];

  needs.pretender((server, helper) => {
    server.get("/u/eviltrout.json", () => {
      const json = cloneJSON(fixturesByUrl["/u/eviltrout.json"]);
      Object.assign(json.user, {
        can_edit: true,
        can_edit_avatar: true,
        can_upload_avatar: true,
        associated_account_avatars: associatedAccountAvatars,
        ...customUserProps,
      });

      return helper.response(json);
    });

    server.delete("/u/eviltrout.json", () =>
      helper.response({ success: true })
    );

    server.post("/u/eviltrout/preferences/revoke-account", () => {
      return helper.response({
        success: true,
      });
    });

    server.put("/u/eviltrout/preferences/avatar/pick", (request) => {
      pickAvatarRequestData = helper.parsePostData(request.requestBody);
      return helper.response({ success: true });
    });

    server.post("/user_avatar/eviltrout/refresh_gravatar.json", () => {
      return helper.response({
        gravatar_upload_id: gravatarUploadId,
        gravatar_avatar_template: "/images/gravatar_is_not_avatar.png",
      });
    });
  });

  needs.hooks.afterEach(() => {
    customUserProps = {};
    pickAvatarRequestData = null;
  });

  test("changing username", async function (assert) {
    const stub = sinon
      .stub(DiscourseURL, "redirectTo")
      .withArgs("/u/good_trout/preferences");

    pretender.put("/u/eviltrout/preferences/username", (data) => {
      assert.strictEqual(data.requestBody, "new_username=good_trout");

      return response({
        id: fixturesByUrl["/u/eviltrout.json"].user.id,
        username: "good_trout",
      });
    });

    await visit("/u/eviltrout/preferences/account");

    assert.dom(".username-preference__current-username").hasText("eviltrout");

    await click(".username-preference__edit-username");

    assert.dom(".username-preference__input").hasValue("eviltrout");
    assert.dom(".username-preference__submit").isDisabled();

    await fillIn(".username-preference__input", "taken");
    assert.dom(".username-preference__submit").isDisabled();
    assert
      .dom(".pref-username .instructions")
      .includesText(i18n("user.change_username.taken"));

    await fillIn(".username-preference__input", "good_trout");
    assert.dom(".username-preference__submit").isEnabled();
    assert
      .dom(".pref-username .instructions")
      .doesNotIncludeText(i18n("user.change_username.taken"));

    await click(".username-preference__submit");
    await click(".dialog-container .btn-primary");

    sinon.assert.calledOnce(stub);
  });

  test("disables the settings only the user can use on another user's account", async function (assert) {
    await visit("/u/charlie/preferences/account");

    assert
      .dom(".pref-data-export .access-notice.--self")
      .exists("explains only the user can export their data");
    assert
      .dom(".btn-request-archive")
      .isDisabled("disables requesting an archive");

    await click(".user-nav__preferences-calendar-subscriptions a");

    assert.strictEqual(
      currentRouteName(),
      "preferences.calendar-subscriptions",
      "opens the calendar subscriptions page"
    );
    assert
      .dom(".calendar-subscriptions .access-notice.--self")
      .exists("explains only the user can subscribe");
    assert
      .dom(".calendar-subscriptions .btn-primary")
      .isDisabled("disables generating subscription URLs");
  });

  test("explains once that only the user can connect accounts", async function (assert) {
    const site = this.owner.lookup("service:site");
    site.set("auth_providers", [
      ...site.auth_providers,
      { name: "github", can_connect: true, can_revoke: true },
    ]);
    pretender.get("/u/charlie/emails.json", () =>
      response({ email: "charlie@example.com", associated_accounts: [] })
    );

    await visit("/u/charlie/preferences/account");
    await click(".pref-associated-accounts .btn");

    assert
      .dom(".pref-associated-accounts .access-notice.--self")
      .exists({ count: 1 }, "shows the notice once");
    assert
      .dom(".pref-associated-accounts .associated-account__actions .btn")
      .exists({ count: 2 })
      .isDisabled("disables connecting accounts");
  });

  test("loads your calendar subscription after viewing another user's", async function (assert) {
    pretender.get("/calendar-subscriptions.json", () =>
      response({ has_subscription: true })
    );

    await visit("/u/charlie/preferences/calendar-subscriptions");
    await visit("/u/eviltrout/preferences/calendar-subscriptions");

    assert
      .dom(".calendar-subscriptions__active")
      .exists("shows your active subscription");
  });

  test("Delete dialog", async function (assert) {
    sinon.stub(DiscourseURL, "redirectAbsolute");

    customUserProps = {
      can_delete_account: true,
    };

    await visit("/u/eviltrout/preferences/account");
    await click(".delete-account .btn-danger");
    await click(".dialog-footer .btn-danger");

    assert
      .dom(".dialog-body")
      .hasText(i18n("user.deleted_yourself"), "confirmation dialog is shown");

    await click(".dialog-footer .btn-primary");

    assert.true(
      DiscourseURL.redirectAbsolute.calledWith("/"),
      "redirects to home after deleting"
    );
  });

  test("connected accounts", async function (assert) {
    await visit("/u/eviltrout/preferences/account");

    assert
      .dom(".pref-associated-accounts")
      .exists("has the connected accounts section");

    assert
      .dom(
        ".pref-associated-accounts table tr.facebook .associated-account__name"
      )
      .includesHtml("Facebook", "lists facebook");

    await click(
      ".pref-associated-accounts table tr.facebook .associated-account__actions .btn"
    );

    assert
      .dom(
        ".pref-associated-accounts table tr.facebook .associated-account__actions"
      )
      .includesHtml("Connect");
  });

  [
    { mode: "staff", user: { moderator: true }, access: "allowed" },
    { mode: "staff", user: {}, access: "restricted" },
    { mode: "no_one", user: { admin: true }, access: "restricted" },
    { mode: "tl3", user: { trust_level: 3 }, access: "allowed" },
    { mode: "tl3", user: { trust_level: 2 }, access: "restricted" },
    {
      mode: "tl3",
      user: { trust_level: 2, moderator: true },
      access: "allowed",
    },
  ].forEach(({ mode, user, access }) => {
    test(`avatar sources are ${access} in ${mode} mode for ${JSON.stringify(user)}`, async function (assert) {
      this.siteSettings.selectable_avatars_mode = mode;
      customUserProps = { admin: false, moderator: false, ...user };

      await visit("/u/eviltrout/preferences/account");
      await click(".pref-avatar .btn");

      assert.dom(".selectable-avatars").exists("offers the preset list");

      if (access === "allowed") {
        assert.dom("#uploaded-avatar").exists("allows uploaded pictures");
        assert
          .dom(".avatar-choice--associated-account")
          .exists({ count: 2 }, "allows provider pictures");
      } else {
        assert
          .dom("#uploaded-avatar")
          .doesNotExist("restricts uploaded pictures");
        assert
          .dom(".avatar-choice--associated-account")
          .doesNotExist("restricts provider pictures");
      }
    });
  });

  test("default avatar selector", async function (assert) {
    await visit("/u/eviltrout/preferences/account");
    await click(".pref-avatar .btn");

    assert.dom(".avatar-choice").exists("opens the avatar selection modal");

    await click(".avatar-selector-refresh-gravatar");

    assert
      .dom(".avatar[src='/images/gravatar_is_not_avatar.png']")
      .exists("displays the new gravatar image");

    await click("#gravatar");
    await click(".d-modal__footer .btn");

    assert.deepEqual(
      pickAvatarRequestData,
      {
        type: "gravatar",
        upload_id: `${gravatarUploadId}`,
      },
      "includes the right pick avatar request params"
    );
  });

  test("switching between connected accounts and an uploaded picture", async function (assert) {
    const avatarTemplate = associatedAccountAvatars[0].avatar_template;
    customUserProps = {
      avatar_template: avatarTemplate,
      custom_avatar_template: avatarTemplate,
      selected_user_associated_account_id: 12,
    };

    await visit("/u/eviltrout/preferences/account");
    await click(".pref-avatar .btn");

    assert
      .dom("#associated-account-avatar-12")
      .isChecked("prefers the recorded source over a matching upload");
    assert
      .dom("#current-avatar")
      .doesNotExist("does not duplicate the current picture");
    assert
      .dom('label[for="associated-account-avatar-12"]')
      .includesText("Facebook", "identifies the provider");
    assert
      .dom('label[for="associated-account-avatar-12"] img')
      .hasAttribute("src", avatarTemplate, "shows the provider preview");
    assert
      .dom(".avatar-choice--upload img")
      .hasAttribute("src", avatarTemplate, "keeps the uploaded preview");

    await click("#associated-account-avatar-13");
    await click(".d-modal__footer .btn-primary");

    assert.deepEqual(
      pickAvatarRequestData,
      {
        type: "associated_account",
        upload_id: "43",
        associated_account_id: "13",
      },
      "saves the other provider and its upload"
    );

    await click("#uploaded-avatar");
    await click(".d-modal__footer .btn-primary");

    assert.deepEqual(
      pickAvatarRequestData,
      {
        type: "custom",
        upload_id: "1573",
      },
      "switches back to the upload without retaining the provider selection"
    );
  });

  test("saving a current picture preserves it without replacing the uploaded picture", async function (assert) {
    this.siteSettings.selectable_avatars_mode = "everyone";
    this.siteSettings.selectable_avatars = ["/images/current.png"];
    customUserProps = {
      avatar_template: "/images/current.png",
      uploaded_avatar_id: 42,
      custom_avatar_template: "/images/uploaded.png",
      custom_avatar_upload_id: 43,
    };

    await visit("/u/eviltrout/preferences/account");
    await click(".pref-avatar .btn");

    assert
      .dom("#current-avatar")
      .isChecked("keeps the current picture selected");
    assert
      .dom('label[for="current-avatar"] img')
      .hasAttribute("src", "/images/current.png", "shows the current picture");
    await click(".d-modal__footer .btn-primary");

    assert.deepEqual(
      pickAvatarRequestData,
      { type: "current", upload_id: "42" },
      "preserves the current picture without replacing the saved upload"
    );
  });

  test("a site default picture stays selected with an empty preset list", async function (assert) {
    this.siteSettings.selectable_avatars_mode = "everyone";
    this.siteSettings.selectable_avatars = [];
    customUserProps = {
      avatar_template: "/images/site-default.png",
      uploaded_avatar_id: null,
      system_avatar_template: "/images/letter-avatar.png",
    };

    await visit("/u/eviltrout/preferences/account");
    await click(".pref-avatar .btn");

    assert.dom("#system-avatar").isChecked("selects the system source");
    assert
      .dom("#current-avatar")
      .doesNotExist("does not offer an empty current upload");
  });

  test("connected account avatars require avatar upload permission", async function (assert) {
    customUserProps = { can_upload_avatar: false };

    await visit("/u/eviltrout/preferences/account");
    await click(".pref-avatar .btn");

    assert
      .dom(".avatar-choice--associated-account")
      .doesNotExist("provider choices require the same permission as uploads");
  });

  test("picks a flair with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    customUserProps = {
      flair_group_id: null,
      groups: [
        {
          id: 44,
          name: "ubuntu",
          automatic: false,
          flair_url: "rocket",
          flair_bg_color: "cc0000",
          flair_color: "ffffff",
        },
        {
          id: 47,
          name: "discourse",
          automatic: false,
          flair_url: "/images/discourse-logo-sketch-small.png",
        },
        { id: 50, name: "plain", automatic: false },
      ],
    };

    let savedUserData;
    pretender.put("/u/eviltrout.json", (request) => {
      savedUserData = parsePostData(request.requestBody);
      return response({ user: {} });
    });

    await visit("/u/eviltrout/preferences/account");

    const FLAIR = "[data-identifier='flair-chooser'][data-trigger]";
    assert
      .dom(`${FLAIR} [role='combobox']`)
      .hasAttribute(
        "aria-labelledby",
        document.querySelector(".pref-flair .control-label").id,
        "the field's label names it"
      );
    assert
      .dom(`${FLAIR} [role='combobox']`)
      .hasAttribute("placeholder", i18n("user.flair.none"));

    const flair = dSelect(FLAIR);
    await flair.open();

    assert
      .dom(
        ".d-select__content [role='option'][data-value='44'] .d-select__glyph .avatar-flair .d-icon-rocket"
      )
      .exists("an icon flair is drawn before its group");
    assert
      .dom(
        ".d-select__content [role='option'][data-value='47'] .d-select__glyph .avatar-flair"
      )
      .exists("an image flair is drawn before its group");
    assert
      .dom(".d-select__content [role='option'][data-value='50']")
      .doesNotExist("a group without flair isn't offered");

    await flair.select(44);
    // A focused typeahead shows its input in place of the selection.
    await focus(".save-changes");

    assert
      .dom(`${FLAIR} .d-select__glyph .avatar-flair .d-icon-rocket`)
      .exists("the held flair is drawn in the field");

    await click(".save-changes");

    assert.strictEqual(savedUserData.flair_group_id, "44", "saves the flair");

    await flair.clear();
    await click(".save-changes");

    assert.strictEqual(savedUserData.flair_group_id, "", "clears the flair");
  });

  test("saves the selected primary group", async function (assert) {
    this.siteSettings.user_selected_primary_groups = true;
    customUserProps = {
      primary_group_id: null,
      groups: [
        { id: 44, name: "ubuntu", automatic: false },
        { id: 47, name: "discourse", automatic: false },
      ],
    };

    let savedUserData;
    pretender.put("/u/eviltrout.json", (request) => {
      savedUserData = parsePostData(request.requestBody);
      return response({ user: {} });
    });

    await visit("/u/eviltrout/preferences/account");

    const primaryGroup = selectKit(".pref-primary-group .combo-box");
    await primaryGroup.expand();
    await primaryGroup.selectRowByValue(47);

    assert.strictEqual(
      primaryGroup.header().value(),
      "47",
      "shows the selected group"
    );

    await click(".save-changes");

    assert.strictEqual(
      savedUserData.primary_group_id,
      "47",
      "saves the selected group as the primary group"
    );
  });

  test("shows a title with special characters as written", async function (assert) {
    customUserProps = {
      title: null,
      groups: [
        {
          id: 44,
          name: "ubuntu",
          automatic: false,
          title: "<b>Ubuntu</b> & friends",
        },
      ],
    };

    await visit("/u/eviltrout/preferences/account");
    await selectKit(".pref-title .combo-box").expand();

    assert
      .dom(".pref-title .select-kit-row[data-value='<b>Ubuntu</b> & friends']")
      .hasText("<b>Ubuntu</b> & friends");
    assert
      .dom(".pref-title .select-kit-row b")
      .doesNotExist("renders the title's markup as text");
  });

  test("picks a title and a primary group with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    this.siteSettings.user_selected_primary_groups = true;
    customUserProps = {
      title: null,
      primary_group_id: null,
      groups: [
        {
          id: 44,
          name: "ubuntu",
          automatic: false,
          title: "<b>Ubuntu</b> & friends",
        },
        { id: 47, name: "discourse", automatic: false },
      ],
    };

    let savedUserData;
    pretender.put("/u/eviltrout.json", (request) => {
      savedUserData = parsePostData(request.requestBody);
      return response({ user: {} });
    });

    await visit("/u/eviltrout/preferences/account");

    const TITLE = ".pref-title .d-select";
    const PRIMARY_GROUP = ".pref-primary-group .d-select";

    assert
      .dom(`${TITLE} [role='combobox']`)
      .hasAria("labelledby", "user-title-label");
    assert
      .dom(`${PRIMARY_GROUP} [role='combobox']`)
      .hasAria("labelledby", "user-primary-group-label");
    assert
      .dom(`${TITLE} [role='combobox']`)
      .hasAttribute("placeholder", i18n("user.title.none"));
    assert
      .dom(`${PRIMARY_GROUP} [role='combobox']`)
      .hasAttribute("placeholder", i18n("user.primary_group.none"));

    await dSelect(TITLE).open();
    assert
      .dom("[role='option'][data-value='<b>Ubuntu</b> & friends']")
      .hasText("<b>Ubuntu</b> & friends", "shows the title as written");
    await dSelect(TITLE).select("<b>Ubuntu</b> & friends");
    await dSelect(PRIMARY_GROUP).open();
    assert
      .dom("[role='option'][data-value='47'] .d-group-option__name")
      .hasText("discourse", "lists groups as the group picker does");
    await dSelect(PRIMARY_GROUP).select(47);
    await click(".save-changes");

    assert.strictEqual(
      savedUserData.title,
      "<b>Ubuntu</b> & friends",
      "saves the title as written"
    );
    assert.strictEqual(
      savedUserData.primary_group_id,
      "47",
      "saves the primary group"
    );

    await dSelect(TITLE).clear();
    await dSelect(PRIMARY_GROUP).clear();
    await click(".save-changes");

    assert.strictEqual(savedUserData.title, "", "clears the title");
    assert.strictEqual(
      savedUserData.primary_group_id,
      "",
      "clears the primary group"
    );
  });
});

acceptance("User Preferences — Account - Download Archive", function (needs) {
  const currentUser = "eviltrout";
  needs.user();
  needs.pretender((server, helper) => {
    server.post("/export_csv/export_entity.json", () => {
      return helper.response({});
    });
  });

  test("Can see and trigger download for account data", async function (assert) {
    await visit(`/u/${currentUser}/preferences/account`);

    assert.dom(".btn-request-archive").exists("button exists");

    await click(".btn-request-archive");
    await click("#dialog-holder .btn-primary");

    assert.dom(".dialog-body").hasText(i18n("user.download_archive.success"));

    await click("#dialog-holder .btn-primary");
  });
});
