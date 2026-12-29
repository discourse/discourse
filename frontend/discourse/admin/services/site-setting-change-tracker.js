import { tracked } from "@glimmer/tracking";
import { trackedSet } from "@ember/reactive/collections";
import Service, { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import "discourse/admin/lib/setting-field-types";
import { apiKeyIpConfirmation } from "discourse/admin/lib/api-key-ip-confirmation";
import { DEFAULT_TEXT_SIZES } from "discourse/admin/lib/constants";
import SiteSetting from "discourse/admin/models/site-setting";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { interfaceLanguageOptions } from "discourse/lib/content-localization";
import { resolveSettingFieldType } from "discourse/lib/setting-field-registry";
import { i18n } from "discourse-i18n";
import SiteSettingDefaultCategoriesModal from "../components/modal/site-setting-default-categories.gjs";

export default class SiteSettingChangeTracker extends Service {
  @service adminFeatureToggles;
  @service appEvents;
  @service dialog;
  @service modal;
  @service session;
  @service site;
  @service siteSettings;

  @tracked dirtySiteSettings = trackedSet();

  get count() {
    return this.dirtySiteSettings.size;
  }

  get hasUnsavedChanges() {
    return this.count > 0;
  }

  get isSaving() {
    return [...this.dirtySiteSettings].some((setting) => setting.isSaving);
  }

  get saveLabel() {
    const count = this.hasUnsavedChanges ? "other" : "one";

    return `admin.site_settings.save.${count}`;
  }

  get discardLabel() {
    const count = this.hasUnsavedChanges ? "other" : "one";

    return `admin.site_settings.discard.${count}`;
  }

  add(setting) {
    this.dirtySiteSettings.add(setting);
  }

  remove(setting) {
    this.dirtySiteSettings.delete(setting);
  }

  validateSettings(settings) {
    let valid = true;

    for (const setting of settings) {
      const { validate } = resolveSettingFieldType(setting.definition);
      if (validate) {
        setting.validationMessage = validate(setting.pendingValue);
        if (setting.validationMessage) {
          valid = false;
        }
      }
    }

    return valid;
  }

  async save() {
    const settings = [...this.dirtySiteSettings];
    if (
      settings.length === 0 ||
      this.isSaving ||
      !this.validateSettings(settings)
    ) {
      return;
    }

    const values = new Map(
      settings.map((setting) => [setting, setting.pendingValue])
    );
    settings.forEach((setting) => (setting.isSaving = true));

    try {
      for (const setting of settings.filter(
        (item) => item.requiresConfirmation
      )) {
        if (!(await this.confirmChanges(setting, values.get(setting)))) {
          return;
        }
      }

      for (const setting of settings.filter(
        (item) => item.affectsExistingUsers
      )) {
        await this.configureBackfill(setting, values.get(setting));
      }

      const params = {};
      for (const [setting, value] of values) {
        params[setting.setting] = {
          value,
          backfill: !!setting.updateExistingUsers,
        };
      }
      await SiteSetting.bulkUpdate(params);
      this.adminFeatureToggles.saved(
        Object.fromEntries(
          [...values].map(([{ setting }, value]) => [setting, value])
        )
      );

      const refreshParams = {};
      for (const [setting, value] of values) {
        setting.commit(value);
        if (!setting.hasPendingChanges) {
          this.remove(setting);
        } else {
          this.add(setting);
        }
        if (setting.requiresReload) {
          refreshParams[setting.setting] = setting.value;
        }
      }

      if (Object.keys(refreshParams).length > 0) {
        this.refreshPage(refreshParams);
      }

      // Lets a page react to what was saved, e.g. leave a feature switched off.
      this.appEvents.trigger(
        "site-settings:saved",
        Object.fromEntries(
          [...values].map(([setting, value]) => [setting.setting, value])
        )
      );
    } catch (error) {
      popupAjaxError(error);
    } finally {
      settings.forEach((setting) => (setting.isSaving = false));
    }
  }

  discard() {
    if (this.isSaving) {
      return;
    }

    this.dirtySiteSettings.forEach((setting) => {
      setting.rollback();
      setting.validationMessage = null;
    });
    this.dirtySiteSettings.clear();
  }

  async confirmChanges(
    setting,
    pendingValue = setting.pendingValue,
    { isCancelled } = {}
  ) {
    const settingKey = setting.setting;

    if (settingKey === "allowed_user_locales") {
      const localeSettings = {
        available_locales: this.siteSettings.available_locales,
        default_locale: this.siteSettings.default_locale,
      };
      const previous = interfaceLanguageOptions({
        ...localeSettings,
        allowed_user_locales: setting.value,
      });
      const allowed = new Set(
        interfaceLanguageOptions({
          ...localeSettings,
          allowed_user_locales: pendingValue,
        }).map(({ value }) => value)
      );
      if (previous.every(({ value }) => allowed.has(value))) {
        return true;
      }
    }

    const prefix = "admin.site_settings.requires_confirmation_messages";
    const message =
      settingKey === "api_key_default_allowed_ips"
        ? await apiKeyIpConfirmation(pendingValue)
        : i18n(`${prefix}.${settingKey}.prompt`, {
            translatedFallback: i18n(`${prefix}.default.prompt`),
          });

    // the row that asked may have left the page while the count loaded
    if (isCancelled?.()) {
      return false;
    }

    if (message === null) {
      return true;
    }

    return new Promise((resolve) => {
      // Fallback is needed in case the setting does not have a custom confirmation
      // prompt/confirm defined.
      this.dialog.alert({
        message,
        didCancel: () => resolve(false),
        buttons: [
          {
            label: i18n(`${prefix}.${settingKey}.confirm`, {
              translatedFallback: i18n(`${prefix}.default.confirm`),
            }),
            class: "btn-primary",
            action: () => resolve(true),
          },
          {
            label: i18n("no_value"),
            class: "btn-default",
            action: () => resolve(false),
          },
        ],
      });
    });
  }

  async confirmTransition() {
    await new Promise((resolve) => {
      this.dialog.confirm({
        message: trustHTML(
          i18n("admin.site_settings.dirty_banner", {
            count: this.count,
          })
        ),
        confirmButtonLabel: this.saveLabel,
        cancelButtonLabel: this.discardLabel,
        didConfirm: async () => {
          await this.save();
          resolve(true);
        },
        didCancel: () => {
          this.discard();
          resolve(false);
        },
      });
    });
  }

  /**
   * Asks what to do with unsaved changes before leaving a page of the new
   * admin navigation. Dismissing the dialog (clicking outside it, Escape)
   * keeps the user on the page, as does a failed save.
   *
   * @returns {Promise<boolean>} whether the transition may go ahead
   */
  async confirmLeave() {
    const choice = await new Promise((resolve) => {
      let picked = null;
      this.dialog.dialog({
        type: "confirm",
        message: trustHTML(
          i18n("admin.site_settings.dirty_banner", { count: this.count })
        ),
        buttons: [
          {
            label: i18n("admin.site_settings.save", { count: this.count }),
            class: "btn-primary",
            action: () => (picked = "save"),
          },
          {
            label: i18n("admin.site_settings.discard", { count: this.count }),
            class: "btn-default",
            action: () => (picked = "discard"),
          },
        ],
        // Called on every close, button or dismissal; the choice is acted on
        // after the dialog is gone, so saving can open its own confirmations.
        didCancel: () => resolve(picked),
      });
    });

    if (choice === "save") {
      await this.save();
      return !this.hasUnsavedChanges;
    }
    if (choice === "discard") {
      this.discard();
      return true;
    }
    return false;
  }

  async configureBackfill(setting, pendingValue = setting.pendingValue) {
    const key = setting.setting;

    const data = {
      [key]: pendingValue,
    };

    const result = await ajax(`/admin/site_settings/${key}/user_count.json`, {
      type: "PUT",
      data,
    });

    const count = result.user_count;

    if (count > 0) {
      await this.modal.show(SiteSettingDefaultCategoriesModal, {
        model: {
          siteSetting: { count, key: key.replaceAll("_", " ") },
          setUpdateExistingUsers: setting.setUpdateExistingUsers,
        },
      });
    }
  }

  refreshPage(params) {
    if (params.base_font) {
      document.documentElement.style.setProperty(
        "--font-family",
        params.base_font
      );
    }
    if (params.heading_font) {
      document.documentElement.style.setProperty(
        "--heading-font-family",
        params.heading_font
      );
    }
    if (params.default_text_size) {
      DEFAULT_TEXT_SIZES.forEach((size) => {
        document.documentElement.classList.remove(`text-size-${size}`);
      });
      document.documentElement.classList.add(
        `text-size-${params.default_text_size}`
      );
    }

    let logo;

    if (this.site.mobileView) {
      if (
        this.session.defaultColorSchemeIsDark ||
        this.session.darkModeAvailable
      ) {
        logo = params.mobile_logo_dark;
      } else {
        logo = params.mobile_logo;
      }
    }

    if (!logo && this.session.defaultColorSchemeIsDark) {
      logo = params.logo_dark;
    }

    if (!logo) {
      logo = params.logo;
    }

    // Force reload when switching from text logo to image logo and vice versa
    if (
      (!this.siteSettings.logo && document.getElementById("site-logo")) ||
      (this.siteSettings.logo && !document.getElementById("site-logo"))
    ) {
      window.location.reload();
    } else if (logo) {
      document.getElementById("site-logo").setAttribute("src", logo);
    }
  }
}
