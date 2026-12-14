import { tracked } from "@glimmer/tracking";
import { trackedSet } from "@ember/reactive/collections";
import Service, { service } from "@ember/service";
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

  get saveLabel() {
    const count = this.hasUnsavedChanges ? "other" : "one";

    return `admin.site_settings.save.${count}`;
  }

  get discardLabel() {
    const count = this.hasUnsavedChanges ? "other" : "one";

    return `admin.site_settings.discard.${count}`;
  }

  get #requiresConfirmation() {
    return [...this.dirtySiteSettings].filter(
      (setting) => setting.requiresConfirmation
    );
  }

  get #affectsExistingUsers() {
    return [...this.dirtySiteSettings].filter(
      (setting) => setting.affectsExistingUsers
    );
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
    const params = {};

    if (!this.validateSettings(this.dirtySiteSettings)) {
      return;
    }

    this.#startSaving();

    try {
      let confirm = true;

      // Settings with custom confirmation messages.
      if (this.#requiresConfirmation.length > 0) {
        for (let setting of this.#requiresConfirmation) {
          confirm = await this.confirmChanges(setting);

          if (!confirm) {
            this.#stopSaving();

            return;
          }
        }
      }

      // Settings requiring confirmation because they
      // affect existing users.
      if (this.#affectsExistingUsers.length > 0) {
        for (let setting of this.#affectsExistingUsers) {
          await this.configureBackfill(setting);
        }
      }

      this.dirtySiteSettings.forEach((setting) => {
        params[setting.setting] = {
          value: setting.pendingValue,
          backfill: !!setting.updateExistingUsers,
        };
      });

      await SiteSetting.bulkUpdate(params);

      const refreshParams = {};

      this.dirtySiteSettings.forEach((setting) => {
        setting.commit();

        if (setting.requiresReload) {
          refreshParams[setting.setting] = setting.value;
        }
      });

      this.#stopSaving();
      this.dirtySiteSettings.clear();

      if (Object.keys(refreshParams).length > 0) {
        this.refreshPage(refreshParams);
      }
    } catch (error) {
      this.#stopSaving();
      popupAjaxError(error);
    }
  }

  discard() {
    this.dirtySiteSettings.forEach((setting) => {
      setting.rollback();
      setting.validationMessage = null;
    });
    this.dirtySiteSettings.clear();
  }

  async confirmChanges(setting, pendingValue = setting.pendingValue) {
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

    if (message === null) {
      return true;
    }

    return new Promise((resolve) => {
      // Fallback is needed in case the setting does not have a custom confirmation
      // prompt/confirm defined.
      this.dialog.alert({
        message,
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
        message: i18n("admin.site_settings.dirty_banner", {
          count: this.count,
        }),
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

  async configureBackfill(setting) {
    const key = setting.setting;

    const data = {
      [key]: setting.pendingValue,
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

  #startSaving() {
    this.dirtySiteSettings.forEach((setting) => {
      setting.isSaving = true;
    });
  }

  #stopSaving() {
    this.dirtySiteSettings.forEach((setting) => {
      setting.isSaving = false;
    });
  }
}
