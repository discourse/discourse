import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";
import { action, getProperties } from "@ember/object";
import { next } from "@ember/runloop";
import { service } from "@ember/service";
import {
  CREATE_CATEGORY_STEP,
  markOnboardingStepCompleted,
} from "discourse/lib/admin-onboarding";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { categoryStyleErrors } from "discourse/lib/category-style-validation";
import { registeredEditCategoryTabs } from "discourse/lib/edit-category-tabs";
import getURL, { withoutPrefix } from "discourse/lib/get-url";
import { homepageNavigationDestination } from "discourse/lib/homepage-router-overrides";
import DiscourseURL from "discourse/lib/url";
import { i18n } from "discourse-i18n";

const SIMPLIFIED_FIELD_LIST = [
  "name",
  "slug",
  "parent_category_id",
  "description",
  "description_mode",
  "simple_description",
  "color",
  "text_color",
  "style_type",
  "emoji",
  "icon",
  "locale",
  "localizations",
  "position",
  "num_featured_topics",
  "search_priority",
  "allow_badges",
  "topic_featured_link_allowed",
  "navigate_to_first_post_after_read",
  "all_topics_wiki",
  "allow_unlimited_owner_edits_on_first_post",
  "moderating_group_ids",
  "topic_posting_review_group_ids",
  "reply_posting_review_group_ids",
  "auto_close_hours",
  "auto_close_based_on_last_post",
  "default_view",
  "default_top_period",
  "sort_order",
  "sort_ascending",
  "default_list_filter",
  "show_subcategory_list",
  "subcategory_list_style",
  "read_only_banner",
  "email_in",
  "email_in_enabled",
  "email_in_allow_strangers",
  "mailinglist_mirror",
  "allowed_tag_groups",
  "allowed_tags",
  "required_tag_groups",
  "minimum_required_tags",
  "allow_global_tags",
  "default_slow_mode_seconds",
  "topic_template",
  "topic_title_placeholder",
  "form_template_ids",
  "uploaded_logo",
  "uploaded_logo_dark",
  "uploaded_background",
  "uploaded_background_dark",
];

function normalizeAcl(acl) {
  return acl
    .map(({ type, id, permission, apply_to_children }) => ({
      type,
      id,
      permission,
      apply_to_children: Boolean(apply_to_children),
    }))
    .sort((a, b) => a.type.localeCompare(b.type) || a.id - b.id);
}

// The tabs a scoped manager can use; everything else is staff-only.
const MANAGED_EDIT_TABS = ["general", "security", "settings", "topic-template"];

const SHOW_ADVANCED_TABS_KEY = "category_edit_show_advanced_tabs";
const DISCUSSION_TYPE_ID = "discussion";

function withoutFields(values, fields = []) {
  const remaining = { ...values };
  for (const field of fields) {
    delete remaining[field.key];
  }
  return remaining;
}

/**
 * @typedef {Record<string, unknown> & { name?: string, color?: string, style_type?: string, emoji?: string | null, icon?: string | null }} CategoryFormData
 */
/**
 * @typedef {Object} CategoryFormApi
 * @property {(name: string, value: unknown) => Promise<void>} set
 * @property {(values: Record<string, unknown>) => Promise<void>} setProperties
 * @property {(name: string) => unknown} get
 * @property {() => void} commit
 * @property {(name: string) => void} commitField
 * @property {(event?: Event) => Promise<void>} submit
 * @property {(event?: Event) => Promise<void>} reset
 * @property {(name: string, error: { title?: string, message?: string }) => void} addError
 * @property {(name: string) => void} removeError
 * @property {() => void} removeErrors
 * @property {boolean} isDirty
 */
export default class EditCategoryTabsController extends Controller {
  @service appEvents;
  @service currentUser;
  @service dialog;
  @service site;
  @service siteSettings;
  @service router;
  @service keyValueStore;
  @service toasts;

  @tracked breadcrumbCategories = this.site.categoriesList;
  @tracked
  showAdvancedTabs =
    this.keyValueStore.getItem(SHOW_ADVANCED_TABS_KEY) === "true";
  @tracked formData;
  @tracked selectedTab = "general";

  /** @type {CategoryFormApi | null} */
  @tracked formApi = null;
  @tracked siteTextsLocale = this.siteSettings.default_locale;
  @tracked isLoadingSiteTextsLocale = false;
  @tracked siteTextEdits = {};
  @tracked siteTextOriginals = {};
  saving = false;
  deleting = false;
  showTooltip = false;
  expandedMenu = false;

  /** @type {{ slug?: string } | null} */
  parentParams = null;
  validators = [];

  /**
   * Callbacks registered by tab components that are invoked when the form
   * is reset, allowing child components to clean up their own state.
   * @type {Function[]}
   */
  afterResetCallbacks = [];

  get isManagedEdit() {
    return !!this.model?.isManagedEdit;
  }

  get managedTabs() {
    return MANAGED_EDIT_TABS;
  }

  get availableLocales() {
    return this.siteSettings.available_locales;
  }

  get #activeCategoryTypes() {
    const types = Object.values(this.model?.categoryTypes ?? {});
    if (!this.model?.isNew || !this.formApi) {
      return types;
    }

    const selected = this.formApi.get("category_type_ids");
    return types.filter((type) => selected.includes(type.id));
  }

  get dynamicCategoryTypeTabs() {
    if (this.isManagedEdit) {
      return [];
    }

    return this.#activeCategoryTypes.filter(
      (type) => type.id !== DISCUSSION_TYPE_ID && type.visible
    );
  }

  get baseTitle() {
    if (this.model.id) {
      return i18n("category.edit_dialog_title", {
        categoryName: this.model.name,
      });
    }

    const types = this.#activeCategoryTypes;
    if (types.length > 0) {
      return i18n("category.create_with_type", {
        typeName: types[0].title,
      });
    }

    return i18n("category.create");
  }

  get isFormDirty() {
    return (this.formApi?.isDirty ?? false) || this.hasPendingSiteTextChanges;
  }

  // True when any locale (visible or stashed) has customizable text that
  // differs from its saved value. The form's own dirty flag only reflects the
  // locale currently on screen, so we track the rest ourselves.
  get hasPendingSiteTextChanges() {
    const entries = this._siteTextEntries;
    if (entries.length === 0) {
      return false;
    }

    const edits = {
      ...this.siteTextEdits,
      [this.siteTextsLocale]: this._visibleSiteTexts,
    };

    return Object.entries(edits).some(([locale, values]) => {
      const originals = this.siteTextOriginals[locale] ?? {};
      return entries.some(
        (entry) => (values[entry.name] ?? "") !== (originals[entry.name] ?? "")
      );
    });
  }

  get _visibleSiteTexts() {
    return this.formApi?.get("site_texts") ?? {};
  }

  get _siteTextEntries() {
    return this.#activeCategoryTypes.flatMap(
      (categoryType) => categoryType.configuration_schema.site_texts ?? []
    );
  }

  @action
  initFormData() {
    const data = getProperties(this.model, ...SIMPLIFIED_FIELD_LIST);
    data.description_mode ??= this.model.isNew ? "simple" : "topic";

    if (!this.model.styleType) {
      data.style_type = "icon";
    }

    data.required_tag_groups = Array.from(
      data.required_tag_groups ?? [],
      (rtg) => ({
        ...rtg,
      })
    );
    if (Array.isArray(this.model.acl)) {
      data.acl = this.model.acl.map((entry) => ({ ...entry }));
    }
    data.category_setting = { ...(this.model.category_setting ?? {}) };
    data.custom_fields = { ...(this.model.custom_fields ?? {}) };

    data.category_type_site_settings = {};
    data.category_type_settings = {
      ...(this.model.category_type_settings ?? {}),
    };
    data.site_texts = {};
    data.category_type_ids = Object.keys(this.model.categoryTypes ?? {});

    if (!data.category_type_ids.includes(DISCUSSION_TYPE_ID)) {
      data.category_type_ids.unshift(DISCUSSION_TYPE_ID);
    }

    Object.values(this.model.categoryTypes ?? {}).forEach((categoryType) => {
      categoryType.configuration_schema.category_custom_fields?.forEach(
        (field) => {
          data.custom_fields[field.key] ??= field.default;
        }
      );

      categoryType.configuration_schema.category_settings?.forEach((field) => {
        data.category_type_settings[field.key] ??= field.default;
      });

      categoryType.configuration_schema.site_settings?.forEach((setting) => {
        data.category_type_site_settings[setting.key] = setting.overridden
          ? setting.current
          : setting.default;
      });

      // Site texts are translation overrides, not stored on the category. The
      // server provides the current value (default locale) so we can seed the
      // field without an extra request, then diff against it on save. Keyed by
      // the dot-free form name (the i18n key itself is not FormKit-safe).
      categoryType.configuration_schema.site_texts?.forEach((text) => {
        data.site_texts[text.name] = text.current ?? "";
      });
    });

    // Customizable text is always seeded with the default locale's value, so
    // reset the editing language to match whenever the form is (re)initialized.
    const defaultLocale = this.siteSettings.default_locale;
    this.siteTextsLocale = defaultLocale;
    this.siteTextOriginals = { [defaultLocale]: { ...data.site_texts } };
    this.siteTextEdits = { [defaultLocale]: { ...data.site_texts } };
    this.formData = data;
  }

  @action
  onRegisterFormApi(api) {
    this.formApi = api;
  }

  @action
  setSelectedTab(tab) {
    if (this.isManagedEdit && !MANAGED_EDIT_TABS.includes(tab)) {
      tab = "general";
    }

    if (tab !== "general") {
      this.showAdvancedTabs = true;
    }

    if (this.selectedTab === tab) {
      return;
    }

    this.selectedTab = tab;
  }

  @action
  navigateToTab(tab) {
    if (this.selectedTab === tab) {
      return;
    }

    this.selectedTab = tab;
    const slug = this.parentParams?.slug;
    DiscourseURL.routeTo(
      getURL(slug ? `/c/${slug}/edit/${tab}` : `/new-category/${tab}`)
    );
  }

  /**
   * Runs all registered validators, then performs built-in validation for
   * the category name and style, including controls absent from the current tab.
   * Both `addError` and `removeError` are passed to validators so they can
   * manage errors bidirectionally.
   *
   * @param {CategoryFormData} data - The current form draft data.
   * @param {Pick<CategoryFormApi, "addError" | "removeError">} helpers
   * @param {CategoryFormApi["addError"]} helpers.addError - Adds a validation error for a field.
   * @param {CategoryFormApi["removeError"]} helpers.removeError - Removes a validation error for a field.
   * @returns {void}
   */
  @action
  validateForm(data, { addError, removeError }) {
    removeError("style_type");
    for (const validator of this.validators) {
      validator(data, { addError, removeError });
    }

    let hasGeneralTabErrors = false;
    if (
      this.selectedTab !== "general" &&
      !this.model.isUncategorizedCategory &&
      !data.name
    ) {
      hasGeneralTabErrors = true;
      addError("name", {
        title: i18n("category.name"),
        message: i18n("form_kit.errors.required"),
      });
    }

    for (const error of categoryStyleErrors(data)) {
      if (
        error.field === "color" &&
        !hasGeneralTabErrors &&
        (this.selectedTab === "images" || data.style_type === "emoji")
      ) {
        this.showAdvancedTabs = true;
        this.navigateToTab("images");
        addError("color", error);
        continue;
      }

      hasGeneralTabErrors = true;
      addError("style_type", error);
    }

    if (hasGeneralTabErrors) {
      this.navigateToTab("general");
    }
  }

  @action
  registerValidator(validator) {
    this.validators.push(validator);
  }

  /**
   * Registers a callback that will be invoked when the form is reset.
   * Tab components use this to synchronize their internal state (e.g.,
   * clearing local selections) when the user resets the form.
   *
   * @param {Function} callback - The function to call on form reset.
   */
  @action
  registerAfterReset(callback) {
    this.afterResetCallbacks.push(callback);
  }

  /**
   * Called by FormKit's `@onReset` hook. Invokes all registered
   * after-reset callbacks so tab components can react to the reset.
   */
  @action
  onFormReset() {
    this.afterResetCallbacks.forEach((callback) => callback());

    const restored = {};
    for (const [locale, values] of Object.entries(this.siteTextOriginals)) {
      restored[locale] = { ...values };
    }
    this.siteTextEdits = restored;

    const current = this.siteTextOriginals[this.siteTextsLocale] ?? {};
    this._siteTextEntries.forEach((entry) => {
      this.formApi?.set(`site_texts.${entry.name}`, current[entry.name] ?? "");
    });
    this.formApi?.commitField("site_texts");
  }

  @action
  isLeavingForm(transition) {
    const name = transition.targetName;
    return (
      !name.startsWith("editCategory.tabs") &&
      !name.startsWith("newCategory.tabs")
    );
  }

  @action
  async saveCategory(data) {
    if (this.validators.some((validator) => validator())) {
      return;
    }

    const { category_type_ids, acl, ...categoryData } = data;
    delete categoryData.visibility;
    delete categoryData.nameEdited;
    delete categoryData.styleEdited;
    delete categoryData.colorEdited;
    delete categoryData.textColorEdited;
    if (this.model.isNew) {
      this.#removeDeselectedTypeSettings(categoryData, category_type_ids);
    }
    this.model.setProperties(categoryData);

    // Category serialization converts an empty permission list to staff-only access.
    if (!this.model.permissions?.length) {
      this.model.set("permissions", []);
    }

    // A scoped manager's reach comes from the grant, which the server keeps.
    let lostAccess;
    try {
      lostAccess = this.isManagedEdit ? false : await this.#wouldLoseAccess();
    } catch (error) {
      popupAjaxError(error);
      return;
    }

    if (lostAccess) {
      const confirmed = await this.dialog.yesNoConfirm({
        message: i18n("category.errors.self_lockout"),
      });

      if (!confirmed) {
        return;
      }
    }

    this.set("saving", true);

    try {
      const isNew = !this.model.id;
      const previousTypes = new Set(
        Object.keys(this.model.categoryTypes ?? {})
      );
      const result = this.isManagedEdit
        ? await this.model.saveAsManager()
        : await this.model.save(category_type_ids, this.#changedAcl(acl));
      const siteTextsChanged = this.isManagedEdit
        ? false
        : await this._saveSiteTexts();
      // The response is authoritative, and the route model may not be the site's cached category.
      if (Array.isArray(result.category.acl)) {
        this.model.set("acl", result.category.acl);
      }
      const updatedModel = this.site.updateCategory(result.category);
      updatedModel.setupGroupsAndPermissions();
      const aboutTopicUrl =
        updatedModel.description_mode === "topic" && updatedModel.topic_url
          ? updatedModel.topic_url
          : null;

      // the server recorded the step when it created the category
      if (isNew && this.currentUser?.show_site_owner_onboarding) {
        markOnboardingStepCompleted(
          { appEvents: this.appEvents, keyValueStore: this.keyValueStore },
          CREATE_CATEGORY_STEP
        );
      }

      if (lostAccess) {
        this.router.transitionTo(homepageNavigationDestination());
        return;
      }

      const newTypes = Object.keys(result.category.category_types ?? {});
      const typeWasAdded = newTypes.some((t) => !previousTypes.has(t));
      // A reload is needed when site texts change
      if (typeWasAdded || siteTextsChanged) {
        if (isNew) {
          DiscourseURL.redirectAbsolute(aboutTopicUrl ?? updatedModel.url);
        } else {
          window.location.reload();
        }

        // Never resolves: keeps the form busy until the page unloads
        return new Promise(() => {});
      }

      this.set("saving", false);
      this.initFormData();

      this.toasts.success({
        duration: "short",
        data: { message: i18n("saved") },
      });

      if (isNew) {
        this.router.transitionTo(
          aboutTopicUrl ? withoutPrefix(aboutTopicUrl) : updatedModel.path
        );
        return;
      }

      // ensure breadcrumbs contain the updated category model
      this.breadcrumbCategories = this.site.categoriesList.map((c) =>
        c.id === this.model.id ? updatedModel : c
      );
    } catch (error) {
      this.set("saving", false);
      popupAjaxError(error);
      this.model.set("parent_category_id", undefined);
    }
  }

  @action
  async switchSiteTextsLocale(locale) {
    if (locale === this.siteTextsLocale) {
      return;
    }

    this._stashVisibleSiteTexts();

    this.isLoadingSiteTextsLocale = true;
    const previousLocale = this.siteTextsLocale;
    this.siteTextsLocale = locale;

    try {
      let values = this.siteTextEdits[locale];
      if (!values) {
        values = await this._fetchSiteTexts(locale);
        this.siteTextOriginals = {
          ...this.siteTextOriginals,
          [locale]: { ...values },
        };
        this.siteTextEdits = { ...this.siteTextEdits, [locale]: { ...values } };
      }

      this._siteTextEntries.forEach((entry) => {
        this.formApi?.set(`site_texts.${entry.name}`, values[entry.name] ?? "");
      });
      this.formApi?.commitField("site_texts");
    } catch (error) {
      this.siteTextsLocale = previousLocale;
      popupAjaxError(error);
    } finally {
      this.isLoadingSiteTextsLocale = false;
    }
  }

  @action
  deleteCategory() {
    if (this.deleting || this.saving || this.isManagedEdit) {
      return;
    }

    this.set("deleting", true);
    this.dialog.deleteConfirm({
      title: i18n("category.delete_confirm"),
      didConfirm: () => {
        this.model
          .destroy()
          .then(() => {
            this.router.transitionTo("discovery.categories");
          })
          .catch(() => {
            this.displayErrors([i18n("category.delete_error")]);
          })
          .finally(() => {
            this.set("deleting", false);
          });
      },
      didCancel: () => this.set("deleting", false),
    });
  }

  @action
  toggleAdvancedTabs() {
    this.showAdvancedTabs = !this.showAdvancedTabs;

    // Save preference to localStorage
    this.keyValueStore.setItem(
      SHOW_ADVANCED_TABS_KEY,
      this.showAdvancedTabs.toString()
    );

    // When collapsing, reset to general unless current tab is still visible
    if (this.showAdvancedTabs || this.selectedTab === "general") {
      return;
    }

    const primaryTab = registeredEditCategoryTabs.find(
      (tab) => tab.id === this.selectedTab && tab.primary
    );
    if (
      primaryTab ||
      this.dynamicCategoryTypeTabs.some((type) => type.id === this.selectedTab)
    ) {
      return;
    }

    next(() => this.navigateToTab("general"));
  }

  #removeDeselectedTypeSettings(data, selectedIds) {
    // Some types use a default custom field to identify matching categories.
    for (const type of Object.values(this.model.categoryTypes ?? {})) {
      if (selectedIds.includes(type.id)) {
        continue;
      }

      const schema = type.configuration_schema;
      data.custom_fields = withoutFields(
        data.custom_fields,
        schema.category_custom_fields
      );
      data.category_type_settings = withoutFields(
        data.category_type_settings,
        schema.category_settings
      );
      data.category_type_site_settings = withoutFields(
        data.category_type_site_settings,
        schema.site_settings
      );
    }
  }

  // The server replaces the whole ACL, so a change sends the complete list.
  #changedAcl(acl) {
    if (!Array.isArray(acl) || !Array.isArray(this.model.acl)) {
      return;
    }

    const current = normalizeAcl(acl);
    const saved = normalizeAcl(this.model.acl);
    return JSON.stringify(current) === JSON.stringify(saved)
      ? undefined
      : current;
  }

  async #wouldLoseAccess(category = this.model) {
    try {
      await ajax("/categories/evaluate_permissions.json", {
        type: "POST",
        contentType: "application/json",
        data: JSON.stringify({
          group_ids: category.permissions.map(
            (permission) => permission.group_id
          ),
        }),
      });
      return false;
    } catch (error) {
      if (error.jqXHR?.responseJSON?.extras?.current_user_will_lose_access) {
        return true;
      }

      throw error;
    }
  }

  _stashVisibleSiteTexts() {
    this.siteTextEdits = {
      ...this.siteTextEdits,
      [this.siteTextsLocale]: { ...this._visibleSiteTexts },
    };
  }

  async _fetchSiteTexts(locale) {
    const entries = this._siteTextEntries;
    const responses = await Promise.all(
      entries.map((entry) =>
        ajax(
          `/admin/customize/site_texts/${encodeURIComponent(entry.key)}.json`,
          { data: { locale } }
        ).catch(() => ({ site_text: { value: "" } }))
      )
    );

    const values = {};
    entries.forEach((entry, index) => {
      values[entry.name] = responses[index].site_text?.value ?? "";
    });
    return values;
  }

  async _saveSiteTexts() {
    this._stashVisibleSiteTexts();

    const entries = this._siteTextEntries;
    let changed = false;

    for (const [locale, values] of Object.entries(this.siteTextEdits)) {
      const originals = this.siteTextOriginals[locale] ?? {};

      for (const entry of entries) {
        const newValue = values[entry.name] ?? "";
        if (newValue === (originals[entry.name] ?? "")) {
          continue;
        }

        const url = `/admin/customize/site_texts/${encodeURIComponent(
          entry.key
        )}?locale=${encodeURIComponent(locale)}`;
        if (newValue.trim() === "") {
          await ajax(url, { type: "DELETE" });
        } else {
          await ajax(url, {
            type: "PUT",
            data: { site_text: { value: newValue, locale } },
          });
        }
        changed = true;
      }
    }

    return changed;
  }
}
