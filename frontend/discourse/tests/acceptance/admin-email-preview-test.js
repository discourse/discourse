import {
  click,
  currentURL,
  fillIn,
  findAll,
  settled,
  visit,
} from "@ember/test-helpers";
import { test } from "qunit";
import sinon from "sinon";
import EmailPreview from "discourse/admin/models/email-preview";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

acceptance("Admin - email-preview", function (needs) {
  needs.user({ locale: "en" });
  needs.settings({
    available_locales: [
      {
        name: "English",
        value: "en",
        native_name: "English",
        localized_name: "English",
      },
      {
        name: "Français",
        value: "fr",
        native_name: "Français",
        localized_name: "Français",
      },
    ],
    default_locale: "en",
  });

  let lastPreview;
  let lastSend;
  let previewHasContent;
  let previewFails;
  let previewMissingTranslations;

  needs.hooks.beforeEach(function () {
    lastPreview = null;
    lastSend = null;
    previewHasContent = true;
    previewFails = false;
    previewMissingTranslations = [];
  });

  needs.pretender((server, helper) => {
    server.get("/u/search/users", () =>
      helper.response({
        users: [{ username: "bob", name: "Bob", avatar_template: "/a/{size}" }],
      })
    );

    server.get("/admin/email/preview.json", (request) => {
      lastPreview = request.queryParams;
      if (
        previewFails ||
        (lastPreview.theme_id && lastPreview.theme_id !== "43")
      ) {
        return helper.response(422, { errors: ["Preview failed"] });
      }
      if (!previewHasContent) {
        return helper.response(200, {
          subject: null,
          html_content: "",
          text_content: "",
        });
      }

      const templatePreview = lastPreview.email_type?.startsWith("template:");
      return helper.response(200, {
        subject: templatePreview ? "Backup failed" : "Greetings",
        html_content: templatePreview
          ? "<span>Log: %{logs}</span>"
          : "<span>Hello world</span>",
        text_content: templatePreview
          ? "Log: %{logs}"
          : "<span>Not actually html</span>",
        missing_translations: previewMissingTranslations,
      });
    });

    server.get("/admin/email/preview-types.json", () =>
      helper.response(200, {
        message_types: ["digest", "password_reset", "test_email"].map((id) => ({
          id,
          title: i18n(`admin.email.preview_types.${id}`),
        })),
        branding_themes: [{ id: 43, title: "Draft theme" }],
        email_templates: [
          { id: "system_messages.backup_failed", title: "Backup failed" },
        ],
      })
    );

    server.post("/admin/email/send-preview.json", (request) => {
      lastSend = helper.parsePostData(request.requestBody);
      return helper.response({ success: "OK" });
    });
  });

  // parity: email.preview.selection-in-url
  test("loads preview selections from canonical and legacy URLs", async function (assert) {
    await visit(
      "/admin/email/preview-digest?email_type=password_reset&locale=fr&theme_id=43"
    );

    assert.strictEqual(
      currentURL().split("?")[0],
      "/admin/email/preview",
      "redirects legacy preview links to the canonical URL"
    );
    assert.strictEqual(lastPreview.email_type, "password_reset");
    assert.strictEqual(lastPreview.locale, "fr");
    assert.strictEqual(lastPreview.theme_id, "43");
    assert.dom("#last-seen").doesNotExist("hides summary-specific controls");

    const themeSelector = selectKit(".email-preview__theme-selector");
    assert.strictEqual(
      themeSelector.header().label(),
      "Draft theme",
      "shows the linked theme by name"
    );

    assert
      .dom(".email-preview__theme-selector .select-kit-header")
      .hasAttribute(
        "aria-label",
        i18n("admin.email.preview_theme"),
        "labels the theme selector"
      );
    await themeSelector.expand();
    const defaultLabel = i18n("admin.email.preview_default_theme");
    const defaultRows = findAll(
      ".email-preview__theme-selector .select-kit-row"
    ).filter((row) => row.textContent.trim() === defaultLabel);
    assert.strictEqual(
      defaultRows.length,
      1,
      "lists Site default only once in the theme picker"
    );

    await themeSelector.selectRowByName("Draft theme");
    assert
      .dom(".email-preview__stale")
      .doesNotExist("reselecting the linked theme keeps the preview current");
  });

  // parity: email.preview.digest-link
  test("previews the summary for the user and date in the URL", async function (assert) {
    await visit(
      "/admin/email/preview?username=eviltrout&last_seen_at=2026-01-05"
    );

    assert.strictEqual(lastPreview.username, "eviltrout");
    assert.strictEqual(lastPreview.last_seen_at, "2026-01-05");
    assert.dom("#last-seen").exists();
  });

  // parity: email.preview.show
  // parity: email.preview.send
  test("renders previews, guards stale sends, and sends refreshed selections", async function (assert) {
    previewMissingTranslations = ["header_cta", "footer_note"];
    await visit("/admin/email/preview");

    assert
      .dom(".email-preview__subject")
      .hasText("Subject: Greetings", "shows the message subject");
    assert.dom(".email-preview__missing-translations.alert-warning").hasText(
      i18n("admin.email.preview_missing_translations", {
        count: 2,
        keys: "header_cta, footer_note",
      }),
      "shows a non-blocking warning for missing theme translations"
    );
    assert
      .dom(".preview-output iframe")
      .hasAttribute("sandbox", "", "isolates preview HTML from the admin page")
      .hasAttribute(
        "referrerpolicy",
        "no-referrer",
        "does not disclose the preview page URL to remote resources"
      )
      .hasAttribute(
        "srcdoc",
        "<span>Hello world</span>",
        "assigns the HTML preview to the iframe"
      );

    await click("a.show-text-link");
    assert
      .dom(".preview-output pre")
      .hasText(
        "<span>Not actually html</span>",
        "escapes plain-text preview content"
      );

    assert.dom("#last-seen").exists("shows summary-specific controls");
    assert
      .dom(".email-preview-digest .controls .btn-default")
      .isDisabled("requires a destination email");

    await fillIn(
      ".email-preview-digest .controls input[type='text']",
      "preview@example.com"
    );
    assert
      .dom(".email-preview-digest .controls .btn-default")
      .isEnabled("enables sending once an email address is entered");

    const typeSelector = selectKit(".email-preview__type-selector");
    await typeSelector.expand();
    assert
      .dom(
        typeSelector.rowByValue("template:system_messages.backup_failed").el()
      )
      .doesNotExist("literal templates do not crowd the general selector");
    await typeSelector.selectRowByValue("password_reset");

    const localeSelector = selectKit(".email-preview__locale-selector");
    await localeSelector.expand();
    await localeSelector.selectRowByValue("fr");

    const themeSelector = selectKit(".email-preview__theme-selector");
    await themeSelector.expand();
    await themeSelector.selectRowByValue("43");

    assert.dom("#last-seen").doesNotExist("hides summary-specific controls");
    assert
      .dom(".email-preview__stale")
      .exists("marks the preview stale after changing selections");
    assert
      .dom(".email-preview-digest .controls .btn-default")
      .isDisabled("blocks sending while selections are stale");

    previewMissingTranslations = [];
    await click(".digest-refresh-button");
    assert.strictEqual(lastPreview.email_type, "password_reset");
    assert.strictEqual(lastPreview.locale, "fr");
    assert.strictEqual(lastPreview.theme_id, "43");
    assert
      .dom(".email-preview__missing-translations")
      .doesNotExist("clears the missing translation warning after refresh");

    await click(".email-preview-digest .controls .btn-default");
    assert.strictEqual(lastSend.email_type, "password_reset");
    assert.strictEqual(lastSend.locale, "fr");
    assert.strictEqual(lastSend.theme_id, "43");
    assert.dom(".result-message").exists("confirms the preview was sent");

    await fillIn(
      ".email-preview-digest .controls input[type='text']",
      "other@example.com"
    );
    assert
      .dom(".result-message")
      .doesNotExist("clears sent confirmation when the recipient changes");

    previewHasContent = false;
    await click(".digest-refresh-button");
    await click("a.show-html-link");
    assert.dom(".email-preview__subject").doesNotExist();
    assert.dom(".email-preview-digest .controls").doesNotExist();
    assert.dom(".preview-output iframe").doesNotExist();
    assert
      .dom(".preview-output")
      .hasText(i18n("admin.email.no_result"), "shows empty state");
  });

  // parity: email.preview.templates
  test("previews literal email templates", async function (assert) {
    await visit(
      "/admin/email/preview?email_type=template%3Asystem_messages.backup_failed"
    );

    assert
      .dom(".email-preview__type-selector")
      .includesText("Template: Backup failed", "names the linked template");
    assert.dom("#last-seen").doesNotExist();
    assert
      .dom(".email-preview__template-notice")
      .exists("explains literal template preview limitations");
    assert.dom(".email-preview__subject").includesText("Backup failed");
    assert
      .dom(".preview-output iframe")
      .hasAttribute("srcdoc", "<span>Log: %{logs}</span>");
  });

  // parity: email.preview.errors
  test("recovers from invalid themes, refresh failures, races, and stale async sends", async function (assert) {
    await visit("/admin/email/preview?theme_id=999");

    assert.dom(".dialog-body").includesText("Preview failed");
    await click(".dialog-footer .btn-primary");
    assert
      .dom(".email-preview__stale")
      .exists("asks for a refresh instead of showing an error page");

    const themeSelector = selectKit(".email-preview__theme-selector");
    await themeSelector.expand();
    await themeSelector.selectRowByName(
      i18n("admin.email.preview_default_theme")
    );
    await click(".digest-refresh-button");
    assert.strictEqual(
      lastPreview.theme_id,
      "",
      "normalizes the cleared theme back to Site default"
    );
    assert.dom(".email-preview__stale").doesNotExist();

    const controller = this.owner.lookup(
      "controller:admin-email.preview-digest"
    );
    const older = Promise.withResolvers();
    const previewStub = sinon.stub(EmailPreview, "findPreview");
    previewStub.onFirstCall().returns(older.promise);
    previewStub.onSecondCall().resolves(
      EmailPreview.create({
        subject: "Newest preview",
        html_content: "Newest",
      })
    );
    try {
      const first = controller.refresh();
      controller.updateLocale("fr");
      await controller.refresh();
      older.resolve(EmailPreview.create({ subject: "Older preview" }));
      await first;
      await settled();
      assert
        .dom(".email-preview__subject")
        .includesText("Newest preview", "discards older refresh responses");
      assert.dom(".email-preview__stale").doesNotExist();
    } finally {
      previewStub.restore();
    }

    previewFails = true;
    await click(".digest-refresh-button");
    assert.dom(".dialog-body").includesText("Preview failed");
    await click(".dialog-footer .btn-primary");
    await fillIn(
      ".email-preview-digest .controls input[type='text']",
      "preview@example.com"
    );
    assert
      .dom(".email-preview-digest .controls .btn-default")
      .isDisabled("failed refreshes cannot send old content");

    previewFails = false;
    await click(".digest-refresh-button");
    assert
      .dom(".email-preview-digest .controls .btn-default")
      .isEnabled("a successful retry restores sending");

    const selection = Promise.withResolvers();
    const exit = Promise.withResolvers();
    const sendStub = sinon.stub(EmailPreview, "sendPreview");
    sendStub.onFirstCall().returns(selection.promise);
    sendStub.onSecondCall().returns(exit.promise);
    try {
      const staleSelection = controller.sendEmail();
      controller.updateLocale("en");
      selection.resolve({ success: "OK" });
      await staleSelection;
      await settled();
      assert
        .dom(".result-message")
        .doesNotExist("ignores stale send success after selection changes");

      controller.updateLocale("fr");
      const staleExit = controller.sendEmail();
      controller.cancelPending();
      exit.resolve({ errors: ["Stale error"] });
      await staleExit;
      await settled();
      assert
        .dom(".dialog-body")
        .doesNotExist("ignores stale send responses after leaving the route");
    } finally {
      sendStub.restore();
    }
  });

  test("previews the chosen user, type, language and theme with the new controls, with a large user field", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    await visit("/admin/email/preview");

    assert.strictEqual(
      getComputedStyle(document.querySelector(".email-preview__user-selector"))
        .width,
      getComputedStyle(document.documentElement).getPropertyValue(
        "--form-kit-large-input"
      ),
      "the user field has the width of a large form field"
    );

    const type = ".email-preview__type-selector";
    const locale = ".email-preview__locale-selector";
    const theme = ".email-preview__theme-selector";

    assert.dSelect(type).hasLabel(i18n("admin.email.preview_types.digest"));
    assert.dSelect(locale).hasLabel(i18n("admin.email.preview_user_locale"));
    assert.dSelect(theme).hasLabel(i18n("admin.email.preview_default_theme"));

    const user = dSelect(".email-preview__user-selector");
    await user.search("bo");
    await user.selectByName("bob");
    await dSelect(type).select("password_reset");
    await dSelect(locale).select("fr");
    await dSelect(theme).select("43");
    await click(".digest-refresh-button");

    assert.strictEqual(lastPreview.username, "bob");
    assert.strictEqual(lastPreview.email_type, "password_reset");
    assert.strictEqual(lastPreview.locale, "fr");
    assert.strictEqual(lastPreview.theme_id, "43");

    await dSelect(locale).selectNone();
    await dSelect(theme).selectNone();
    await click(".digest-refresh-button");

    assert.strictEqual(
      lastPreview.locale,
      "",
      "goes back to the user's locale"
    );
    assert.strictEqual(
      lastPreview.theme_id,
      "",
      "goes back to the default theme"
    );
  });

  test("names the linked selections with the new controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    await visit(
      "/admin/email/preview?email_type=template%3Asystem_messages.backup_failed&locale=fr&theme_id=43"
    );

    assert
      .dSelect(".email-preview__type-selector")
      .hasLabel(
        i18n("admin.email.preview_types.template", { name: "Backup failed" })
      );
    assert.dSelect(".email-preview__locale-selector").hasLabel("Français");
    assert.dSelect(".email-preview__theme-selector").hasLabel("Draft theme");
  });

  // parity: email.preview.other-user
  // parity: email.preview.send.refused
  test("previews for another person, and says why it can't be sent", async function (assert) {
    pretender.get("/u/search/users", () =>
      response({ users: [{ username: "charlie", name: "Charlie" }] })
    );
    pretender.post("/admin/email/send-preview.json", () =>
      response({ errors: "Emails are turned off" })
    );
    await visit("/admin/email/preview");
    const user = selectKit(".email-group-user-chooser");
    await user.expand();
    await user.fillInFilter("charlie");
    await user.selectRowByValue("charlie");
    await click(".digest-refresh-button");
    assert.strictEqual(lastPreview.username, "charlie");

    await fillIn(
      ".email-preview-digest .controls input[type='text']",
      "preview@example.com"
    );
    await click(".email-preview-digest .controls .btn-default");
    assert.dom(".dialog-body").hasText("Emails are turned off");
  });
});
