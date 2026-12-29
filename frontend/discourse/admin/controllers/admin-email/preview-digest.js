import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { isEmpty } from "@ember/utils";
import EmailPreview from "discourse/admin/models/email-preview";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { i18n } from "discourse-i18n";

const TEMPLATE_PREVIEW_PREFIX = "template:";

export default class AdminEmailPreviewDigestController extends Controller {
  @service currentUser;
  @service dialog;
  @service siteSettings;

  /** @type {EmailPreview | null} */
  @tracked model = null;

  /** @type {string | null | undefined} */
  @tracked username = null;

  /** @type {string | null} */
  @tracked lastSeen = null;

  /** @type {string | null} */
  @tracked locale = null;

  /** @type {string | null} */
  @tracked email = null;
  @tracked emailType = "digest";
  @tracked themeId = "";
  @tracked showHtml = true;
  @tracked loading = false;
  @tracked sendingEmail = false;

  /** @type {import("discourse/admin/models/email-preview").EmailPreviewCatalog} */
  @tracked
  previewTypes = {
    message_types: [],
    email_templates: [],
    branding_themes: [],
  };

  queryParams = [
    "username",
    { lastSeen: "last_seen_at" },
    { emailType: "email_type" },
    "locale",
    { themeId: "theme_id" },
  ];

  #renderedKey = tracked(null);
  #sentKey = tracked(null);
  #requestId = 0;

  get availableLocales() {
    return this.siteSettings.available_locales;
  }

  get emailTypes() {
    const types = this.previewTypes.message_types.map((type) => ({
      name: type.title,
      value: type.id,
    }));
    const selectedTemplate =
      this.isTemplatePreview &&
      this.previewTypes.email_templates.find(
        (template) =>
          `${TEMPLATE_PREVIEW_PREFIX}${template.id}` === this.emailType
      );
    if (selectedTemplate) {
      types.push({
        name: i18n("admin.email.preview_types.template", {
          name: selectedTemplate.title,
        }),
        value: this.emailType,
      });
    }
    return types;
  }

  get brandingThemes() {
    return this.previewTypes.branding_themes.map((theme) => ({
      name: theme.title,
      value: String(theme.id),
    }));
  }

  /** The theme for the new select, which holds the default theme as `null` rather than "". */
  get themeValue() {
    return this.themeId || null;
  }

  get #previewParams() {
    return {
      username: this.username,
      lastSeen: this.lastSeen,
      emailType: this.emailType,
      locale: this.locale,
      themeId: this.themeId,
    };
  }

  get previewStale() {
    return this.#renderedKey.value !== this.#previewKey();
  }

  get sentEmail() {
    return this.#sentKey.value === this.#sendKey();
  }

  get isDigest() {
    return this.emailType === "digest";
  }

  get isTemplatePreview() {
    return this.emailType?.startsWith(TEMPLATE_PREVIEW_PREFIX);
  }

  get htmlEmpty() {
    return isEmpty(this.model?.html_content);
  }

  get sendEmailDisabled() {
    return (
      isEmpty(this.email) ||
      this.sendingEmail ||
      this.loading ||
      this.previewStale
    );
  }

  get missingTranslationsWarning() {
    const keys = this.model?.missing_translations;
    if (!keys?.length) {
      return null;
    }
    return i18n("admin.email.preview_missing_translations", {
      count: keys.length,
      keys: keys.join(", "),
    });
  }

  cancelPending() {
    ++this.#requestId;
    this.loading = false;
    this.sendingEmail = false;
    this.#sentKey.value = null;
  }

  resetForPreview(previewParams, previewTypes, hasPreview) {
    this.cancelPending();
    Object.assign(this, previewParams);
    this.previewTypes = previewTypes;
    this.showHtml = true;
    this.#renderedKey.value = hasPreview ? this.#previewKey() : null;
  }

  @action
  toggleShowHtml(event) {
    event?.preventDefault();
    this.showHtml = !this.showHtml;
  }

  @action
  updateEmailType(emailType) {
    this.emailType = emailType;
  }

  @action
  updateLocale(locale) {
    this.locale = locale || null;
  }

  @action
  updateUsername(selected) {
    this.username = selected[0] ?? null;
  }

  @action
  updateTheme(themeId) {
    this.themeId = themeId ? String(themeId) : "";
  }

  @action
  async refresh() {
    this.cancelPending();
    const requestId = this.#requestId;
    this.loading = true;

    if (!this.username) {
      this.username = this.currentUser.username;
    }

    const previewKey = this.#previewKey();
    try {
      const email = await EmailPreview.findPreview(this.#previewParams);
      if (requestId === this.#requestId) {
        this.model = email;
        this.#renderedKey.value = previewKey;
      }
    } catch (error) {
      if (requestId === this.#requestId) {
        this.#renderedKey.value = null;
        popupAjaxError(error);
      }
    } finally {
      if (requestId === this.#requestId) {
        this.loading = false;
      }
    }
  }

  @action
  async sendEmail() {
    if (this.sendEmailDisabled) {
      return;
    }

    const requestId = this.#requestId;
    const sendKey = this.#sendKey();
    this.sendingEmail = true;
    this.#sentKey.value = null;

    try {
      const result = await EmailPreview.sendPreview({
        ...this.#previewParams,
        email: this.email,
      });
      if (requestId !== this.#requestId || sendKey !== this.#sendKey()) {
        return;
      }
      if (result.errors) {
        this.dialog.alert(result.errors);
      } else {
        this.#sentKey.value = sendKey;
      }
    } catch (error) {
      if (requestId === this.#requestId && sendKey === this.#sendKey()) {
        popupAjaxError(error);
      }
    } finally {
      if (requestId === this.#requestId) {
        this.sendingEmail = false;
      }
    }
  }

  #previewKey() {
    return JSON.stringify(this.#previewParams);
  }

  #sendKey() {
    return JSON.stringify([this.#previewParams, this.email]);
  }
}
