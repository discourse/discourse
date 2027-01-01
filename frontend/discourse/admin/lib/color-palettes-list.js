import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { setOwner } from "@ember/owner";
import { trackedArray } from "@ember/reactive/collections";
import { service } from "@ember/service";
import ColorSchemeSelectBaseModal from "discourse/admin/components/modal/color-scheme-select-base";
import { adminPageRoute } from "discourse/admin/lib/admin-detail-routes";
import { setDefaultColorScheme } from "discourse/admin/lib/color-scheme-manager";
import ColorScheme from "discourse/admin/models/color-scheme";
import Theme from "discourse/admin/models/theme";
import { removeValueFromArray } from "discourse/lib/array-tools";
import { currentThemeId } from "discourse/lib/theme-selector";
import { i18n } from "discourse-i18n";

// The color palettes list: its palettes, the default theme and their actions.
export default class ColorPalettesList {
  @service router;
  @service modal;
  @service dialog;
  @service toasts;
  @service session;
  @service interfaceColor;
  @service siteSettings;

  /** @type {import("discourse/admin/models/theme").default | null} */
  @tracked defaultTheme = null;

  @tracked model = null;

  isDefaultThemeLightColorScheme = (scheme) => {
    return this.defaultTheme?.color_scheme_id === scheme.id;
  };

  isDefaultThemeDarkColorScheme = (scheme) => {
    return this.defaultTheme?.dark_color_scheme_id === scheme.id;
  };

  /** @type {number | undefined} */
  _initialUserLightColorSchemeId = undefined;

  /** @type {number | undefined} */
  _initialUserDarkColorSchemeId = undefined;

  /** @type {number | null | undefined} */
  _initialDefaultThemeLightColorSchemeId = null;

  /** @type {number | null | undefined} */
  _initialDefaultThemeDarkColorSchemeId = null;

  constructor(owner) {
    setOwner(this, owner);
  }

  get allBaseColorSchemes() {
    return this.model?.filter((scheme) => scheme.is_base) || [];
  }

  get userColorSchemeDifferences() {
    const userLightDiffersFromDefault =
      this._initialUserLightColorSchemeId !== -1 &&
      this._initialUserLightColorSchemeId !==
        this._initialDefaultThemeLightColorSchemeId;

    const userDarkDiffersFromDefault =
      this._initialUserDarkColorSchemeId !== -1 &&
      this._initialUserDarkColorSchemeId !==
        this._initialDefaultThemeDarkColorSchemeId;

    return { userLightDiffersFromDefault, userDarkDiffersFromDefault };
  }

  get userPreferencesDifferFromDefaults() {
    if (!this.defaultTheme) {
      return false;
    }

    const usingDefaultTheme = currentThemeId() === this.defaultTheme.id;
    if (!usingDefaultTheme) {
      return true;
    }

    // only check color scheme preferences if using the default theme
    // because if they're not using the default theme, that's the higher priority warning
    const { userLightDiffersFromDefault, userDarkDiffersFromDefault } =
      this.userColorSchemeDifferences;

    return userLightDiffersFromDefault || userDarkDiffersFromDefault;
  }

  get preferencesWarningMessage() {
    if (!this.userPreferencesDifferFromDefaults) {
      return null;
    }

    const themeName = this.defaultTheme?.name || "default theme";
    const usingNonDefaultTheme = currentThemeId() !== this.defaultTheme?.id;

    if (usingNonDefaultTheme) {
      return {
        themeName,
        usingNonDefaultTheme: true,
      };
    }

    const { userLightDiffersFromDefault, userDarkDiffersFromDefault } =
      this.userColorSchemeDifferences;

    const affectedModes = [];
    if (userLightDiffersFromDefault) {
      affectedModes.push("light");
    }
    if (userDarkDiffersFromDefault) {
      affectedModes.push("dark");
    }

    let colorModesText;
    if (affectedModes.length === 2) {
      colorModesText = ""; // intentionally left empty
    } else if (affectedModes[0] === "light") {
      colorModesText = i18n("admin.customize.colors.light");
    } else {
      colorModesText = i18n("admin.customize.colors.dark");
    }

    return {
      themeName,
      colorModes: colorModesText,
      usingNonDefaultTheme: false,
    };
  }

  get isUsingDarkMode() {
    return (
      this.interfaceColor.darkModeForced ||
      (this.interfaceColor.colorModeIsAuto &&
        window.matchMedia("(prefers-color-scheme: dark)").matches) ||
      this.session.defaultColorSchemeIsDark
    );
  }

  get displayedPalettes() {
    return this.model.filter(
      (palette) => !palette.is_base || palette.is_builtin_default
    );
  }

  get searchableProps() {
    return ["name", "theme_name"];
  }

  get dropdownOptions() {
    return [
      {
        value: "all",
        label: i18n("admin.customize.colors.filters.all"),
        filterFn: () => true,
      },
      {
        value: "user_selectable",
        label: i18n("admin.customize.colors.filters.user_selectable"),
        filterFn: (scheme) => scheme.user_selectable,
      },
      {
        value: "from_theme",
        label: i18n("admin.customize.colors.filters.from_theme"),
        filterFn: (scheme) => scheme.theme_id,
      },
    ];
  }

  canPreviewColorScheme(mode) {
    const usingDefaultTheme = currentThemeId() === this.defaultTheme?.id;

    // -1 means they're using the theme default scheme
    const usingDefaultLightScheme =
      this._initialUserLightColorSchemeId === -1 ||
      this._initialUserLightColorSchemeId ===
        this._initialDefaultThemeLightColorSchemeId;
    const usingDefaultDarkScheme =
      this._initialUserDarkColorSchemeId === -1 ||
      this._initialUserDarkColorSchemeId ===
        this._initialDefaultThemeDarkColorSchemeId;

    return (
      usingDefaultTheme &&
      ((mode === "dark" && this.isUsingDarkMode && usingDefaultDarkScheme) ||
        (mode === "light" && !this.isUsingDarkMode && usingDefaultLightScheme))
    );
  }

  @action
  newColorSchemeWithBase(baseKey) {
    const base = this.model.find((palette) => palette.id === baseKey);

    const newColorScheme = base.copy();
    newColorScheme.setProperties({
      name: i18n("admin.customize.colors.new_name"),
      base_scheme_id: base.get("id"),
    });
    newColorScheme.save().then(() => {
      newColorScheme.colors.forEach((color) => {
        color.default_hex = color.originals.hex;
      });
      this.model.push(newColorScheme);
      newColorScheme.set("savingStatus", null);

      const { route } = adminPageRoute(
        "adminConfig.colorPalettes.show",
        [],
        this.siteSettings
      );
      this.router.replaceWith(route, newColorScheme);
    });
  }

  @action
  newColorScheme() {
    // If a base palette exists in database, it should be removed from the list in the modal as potential base to not display duplicated names.
    const deduplicatedColorPalettes = this.model.filter((base) => {
      if (
        base.id < 0 &&
        this.model.find((palette) => {
          return (
            palette.name === base.name &&
            palette.base_scheme_id === base.base_scheme_id &&
            palette.id > 0
          );
        })
      ) {
        return false;
      }
      return true;
    });

    this.modal.show(ColorSchemeSelectBaseModal, {
      model: {
        activeColorSchemeIds: [
          this.defaultTheme?.color_scheme_id,
          this.defaultTheme?.dark_color_scheme_id,
        ].filter((id) => id != null),
        colorSchemes: deduplicatedColorPalettes,
        newColorSchemeWithBase: this.newColorSchemeWithBase,
      },
    });
  }

  @action
  toggleUserSelectable(scheme) {
    scheme.set("user_selectable", !scheme.get("user_selectable"));
    return scheme.updateUserSelectable(scheme.get("user_selectable"));
  }

  @action
  async setAsDefaultThemePalette(scheme, mode) {
    try {
      let previewMode;
      if (scheme.is_builtin_default) {
        previewMode = "reload";
      } else if (this.canPreviewColorScheme(mode)) {
        previewMode = "live";
      } else {
        previewMode = "none";
      }

      this.defaultTheme = await setDefaultColorScheme(
        scheme,
        this.defaultTheme,
        {
          previewMode,
          mode,
        }
      );

      if (!this.canPreviewColorScheme(mode)) {
        const schemeName = scheme.description || scheme.name;
        const themeName = this.defaultTheme.name;
        this.toasts.success({
          data: {
            message: i18n("admin.customize.colors.set_default_success", {
              schemeName,
              themeName,
            }),
          },
          duration: "short",
        });
      }
    } catch (error) {
      // eslint-disable-next-line no-console
      console.error("Error setting default theme palette", error);
      this.dialog.alert({
        message: i18n("admin.customize.colors.default_error", {
          defaultValue: "Error setting color palette as active",
        }),
      });
    }
  }

  @action
  deleteColorScheme(scheme) {
    return new Promise((resolve, reject) => {
      this.dialog.deleteConfirm({
        title: i18n("admin.customize.colors.delete_confirm"),
        didConfirm: async () => {
          try {
            await scheme.destroy();
            removeValueFromArray(this.model, scheme);
            resolve();
          } catch (error) {
            reject(error);
          }
        },
        didCancel: () => {
          reject(new Error("Deletion cancelled"));
        },
      });
    });
  }

  /** @param {{ palettes: object[], extras: { default_theme?: object } }} data */
  setPalettes({ palettes, extras }) {
    this.model = trackedArray(
      palettes.map((palette) => ColorScheme.create(palette))
    );
    this.defaultTheme = extras.default_theme
      ? Theme.create(extras.default_theme)
      : null;

    if (this.defaultTheme) {
      this._captureInitialState();
    }
  }

  _captureInitialState() {
    this._initialUserLightColorSchemeId = this.session.userColorSchemeId;
    this._initialUserDarkColorSchemeId = this.session.userDarkSchemeId;
    this._initialDefaultThemeLightColorSchemeId =
      this.defaultTheme?.color_scheme_id;
    this._initialDefaultThemeDarkColorSchemeId =
      this.defaultTheme?.dark_color_scheme_id;
  }
}
