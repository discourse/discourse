import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { setOwner } from "@ember/owner";
import { service } from "@ember/service";
import { isEmpty } from "@ember/utils";
import EmailPreview, { oneWeekAgo } from "discourse/admin/models/email-preview";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { i18n } from "discourse-i18n";

const TEMPLATE_PREVIEW_PREFIX = "template:";

/**
 * Loads the email types and the preview for `params`, or the defaults.
 *
 * @param {{ username?: string | null, lastSeen?: string | null, emailType?: string | null, locale?: string | null, themeId?: string | number | null }} params
 * @param {{ username: string }} currentUser
 */
export async function loadEmailPreview(params, currentUser) {
  const previewParams = {
    username: params.username || currentUser.username,
    lastSeen: params.lastSeen || oneWeekAgo(),
    emailType: params.emailType || "digest",
    locale: params.locale || null,
    themeId: params.themeId ? String(params.themeId) : "",
  };
  const [emailPreview, previewTypes] = await Promise.all([
    // A link whose user, theme or locale no longer exists still opens the page.
    EmailPreview.findPreview(previewParams).catch((error) => {
      popupAjaxError(error);
      return null;
    }),
    EmailPreview.findTypes(),
  ]);
  return { emailPreview, previewTypes, previewParams };
}

/**
 * The email preview form and its rendered preview, for today's email preview
 * page (its controller) and the Email › Preview tab.
 *
 * @param {any} Base A class with an owner.
 * @returns {any}
 */
export function withEmailPreview(Base) {
  return class EmailPreviewForm extends Base {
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

    /** The theme for the new select, which holds the default theme as `null` rather than "". */
    get themeValue() {
      return this.themeId || null;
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

    // Hears about each preview the admin asks for, with its params.
    previewRequested() {}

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
      this.previewRequested(this.#previewParams);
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
  };
}

/**
 * The tab's email preview: `onRefresh(params)` gets each preview the admin
 * asks for, which it keeps in the tab's URL.
 */
export default class EmailPreviewState extends withEmailPreview(class {}) {
  #onRefresh;

  /**
   * @param {import("@ember/owner").default} owner
   * @param {{ onRefresh?: (params: object) => void }} [options]
   */
  constructor(owner, { onRefresh } = {}) {
    super();
    setOwner(this, owner);
    this.#onRefresh = onRefresh;
  }

  previewRequested(params) {
    this.#onRefresh?.(params);
  }
}
