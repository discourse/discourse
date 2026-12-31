import Component from "@glimmer/component";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import PluginOutlet from "discourse/components/plugin-outlet";
import CategoryNameStyle from "discourse/components/upsert-category/name-style";
import DTooltip from "discourse/float-kit/components/d-tooltip";
import lazyHash from "discourse/helpers/lazy-hash";
import { popupAjaxError } from "discourse/lib/ajax-error";
import {
  availableCategoryType,
  unavailableBadgeText,
} from "discourse/lib/category-type-utils";
import {
  AUTO_GROUPS,
  USER_OPTION_COMPOSITION_MODES,
} from "discourse/lib/constants";
import { bind } from "discourse/lib/decorators";
import getURL, { withoutPrefix } from "discourse/lib/get-url";
import { deepEqual } from "discourse/lib/object";
import { runOnBeforeCategoryTypesChange } from "discourse/lib/on-before-category-types-change";
import {
  applyBehaviorTransformer,
  applyValueTransformer,
} from "discourse/lib/transformer";
import Category from "discourse/models/category";
import PermissionType from "discourse/models/permission-type";
import CategoryChooser from "discourse/select-kit/components/category-chooser";
import GroupChooser from "discourse/select-kit/components/group-chooser";
import DInterpolatedTranslation from "discourse/ui-kit/d-interpolated-translation";
import DMultiSelect from "discourse/ui-kit/d-multi-select";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dEmoji from "discourse/ui-kit/helpers/d-emoji";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelect from "discourse/ui-kit/select/d-select";
import DSelectCategory from "discourse/ui-kit/select/recipes/categories/d-select-category";
import DSelectGroup from "discourse/ui-kit/select/recipes/groups/d-select-group";
import I18n, { i18n } from "discourse-i18n";

const DISCUSSION_TYPE_ID = "discussion";
const RICH_EDITOR_MODE = USER_OPTION_COMPOSITION_MODES.rich;

/**
 * The discussion type can't be removed, so it is locked while held.
 *
 * @param {string[]} typeIds - The held category type ids.
 * @returns {string[]} The held ids that can't be removed.
 */
function lockedCategoryTypeIds(typeIds) {
  return typeIds?.includes(DISCUSSION_TYPE_ID) ? [DISCUSSION_TYPE_ID] : [];
}

export default class UpsertCategoryGeneral extends Component {
  @service router;
  @service site;
  @service siteSettings;
  @service categoryTypeChooser;

  uncategorizedSiteSettingLink = getURL(
    "/admin/site_settings/category/all_results?filter=allow_uncategorized_topics"
  );

  customizeTextContentLink = getURL(
    "/admin/customize/site_texts?q=uncategorized"
  );

  #previousPermissions = null;

  constructor() {
    super(...arguments);

    this.categoryTypes = [...this.categoryTypeChooser.allTypes].map((type) => ({
      ...type,
      preventRemoval: type.id === DISCUSSION_TYPE_ID,
    }));
  }

  get #permissionDefaults() {
    return this.categoryTypeChooser.permissionDefaultsFor(
      this.isEditingExistingCategory
        ? []
        : this.args.transientData.category_type_ids
    );
  }

  get #parentPermissions() {
    const parentId = this.args.transientData.parent_category_id;
    return parentId ? Category.findById(parentId)?.permissions : undefined;
  }

  get isParentRestricted() {
    const permissions = this.#parentPermissions;
    return (
      !!permissions?.length &&
      !permissions.some((p) => p.group_id === AUTO_GROUPS.everyone.id)
    );
  }

  get permissions() {
    return (
      this.args.transientData?.permissions ?? this.args.category.permissions
    );
  }

  get isPrivateCategory() {
    if (!this.permissions || this.permissions.length === 0) {
      return true;
    }

    return !this.permissions.some(
      (p) => p.group_id === AUTO_GROUPS.everyone.id
    );
  }

  get accessGroups() {
    return (this.permissions || []).map((p) => p.group_id);
  }

  get availableAccessGroups() {
    const groups = this.site.groups.filter(
      (g) => g.id !== AUTO_GROUPS.everyone.id
    );

    if (!this.isParentRestricted) {
      return groups;
    }

    const parentGroupIds = new Set(
      this.#parentPermissions.map((p) => p.group_id)
    );

    return groups.filter((g) => parentGroupIds.has(g.id));
  }

  get allowSubCategoriesAsParent() {
    // If max_category_nesting is 2, only top-level categories can be parents
    // If max_category_nesting is 3, subcategories can also be parents
    return this.siteSettings.max_category_nesting > 2;
  }

  get categoryVisibility() {
    const visibility = this.args.transientData?.visibility;
    if (visibility) {
      return visibility;
    }

    if (this.isParentRestricted) {
      return "group_restricted";
    }

    return this.isPrivateCategory ? "group_restricted" : "public";
  }

  get publicVisibilityLabel() {
    return this.siteSettings.login_required
      ? "category.visibility.all_members"
      : "category.visibility.public";
  }

  get privateVisibilityLocked() {
    return applyValueTransformer("category-visibility-private-locked", false, {
      category: this.args.category,
      form: this.args.form,
      transientData: this.args.transientData,
    });
  }

  get showWarning() {
    return this.args.category.isUncategorizedCategory;
  }

  get permissionHint() {
    const key = this.isParentRestricted
      ? "category.visibility.inherited_from_parent"
      : "category.visibility.more_options_hint";
    return trustHTML(i18n(key));
  }

  get publicPermissionHintKey() {
    const { typeId, permissions } = this.#permissionDefaults;
    if (!typeId || !deepEqual(this.permissions, permissions)) {
      return;
    }

    const key = `category_types.${typeId}.permission_hint`;
    return I18n.findTranslationWithFallback(key, {}) ? key : undefined;
  }

  get #currentPermissionsArePrivate() {
    const currentPermissions = this.permissions || [];
    return (
      currentPermissions.length > 0 &&
      !currentPermissions.some((p) => p.group_id === AUTO_GROUPS.everyone.id)
    );
  }

  get isEditingExistingCategory() {
    return this.args.category.id != null;
  }

  get descriptionModeHelp() {
    if (this.args.transientData.description_mode !== "topic") {
      return;
    }

    if (this.args.category.topic_url) {
      return i18n("category.description_mode.topic_help");
    }

    return this.isEditingExistingCategory
      ? i18n("category.description_mode.topic_after_save")
      : i18n("category.description_mode.topic_after_create");
  }

  get #typeDefaults() {
    if (this.isEditingExistingCategory) {
      return;
    }

    const { category_type_ids, parent_category_id } = this.args.transientData;
    return this.categoryTypeChooser.defaultsFor(
      category_type_ids.at(-1),
      parent_category_id
    );
  }

  /**
   * The types the select offers. Discussion is always held and locked, so it isn't listed.
   *
   * @returns {Array<object>} Every category type except discussion.
   */
  get selectableCategoryTypes() {
    return this.categoryTypes.filter((type) => type.id !== DISCUSSION_TYPE_ID);
  }

  @bind
  mapCategoryTypeIdsToTypes(ids) {
    if (!ids?.length) {
      return [];
    }

    return ids
      .map((id) => this.categoryTypes.find((type) => type.id === id))
      .filter(Boolean);
  }

  @action
  editAboutTopic() {
    const transition = this.router.transitionTo(
      withoutPrefix(this.args.category.topic_url)
    );
    transition.data.editFirstPost = true;
  }

  @action
  onChangeAccessGroups(groupIds) {
    const existingPermissions = this.permissions || [];

    const newPermissions = groupIds.map((groupId) => {
      const existingPermission = existingPermissions.find(
        (p) => p.group_id === groupId
      );

      if (existingPermission) {
        return existingPermission;
      }

      return {
        group_id: groupId,
        group_name: this.site.groupsById[groupId]?.name,
        permission_type: PermissionType.FULL,
      };
    });

    this.#setFormPermissions(newPermissions);
  }

  @action
  onChangeVisibility(value) {
    // Wrapped so consumers can intercept the change; skipping `next` vetoes it.
    return applyBehaviorTransformer(
      "category-visibility-change",
      () => this.#applyVisibilityChange(value),
      {
        nextVisibility: value,
        previousVisibility: this.categoryVisibility,
        category: this.args.category,
        form: this.args.form,
        transientData: this.args.transientData,
      }
    );
  }

  @bind
  async loadTypes(term) {
    return this.categoryTypes.filter((type) => {
      if (type.id === DISCUSSION_TYPE_ID) {
        return false;
      }

      return type.name.toLowerCase().includes(term.toLowerCase());
    });
  }

  @action
  async onChangeCategoryTypes(field, newSelectedTypes) {
    const nextTypes = [...newSelectedTypes];

    const previousTypes = this.mapCategoryTypeIdsToTypes(field.value);

    const allowed = await runOnBeforeCategoryTypesChange({
      nextTypes,
      previousTypes,
      category: this.args.category,
      form: this.args.form,
      transientData: this.args.transientData,
    });

    if (!allowed) {
      this.typeSelectorDMenuApi?.close();
      return;
    }

    const previousPermissions = this.#permissionDefaults.permissions;
    await field.set(nextTypes.map((type) => type.id));
    await this.#updateTypeDefaults(previousPermissions);
  }

  /**
   * Applies the picked types through the same path as the old dropdown, so the registered
   * change callbacks can still refuse the change.
   *
   * @param {object} field - The form field holding the type ids.
   * @param {string[]} _ids - The picked type ids.
   * @param {Array<object>} types - The picked types.
   * @returns {Promise<void>} Resolves once the change is applied or refused.
   */
  @action
  onChangeCategoryTypeIds(field, _ids, types) {
    return this.onChangeCategoryTypes(field, types);
  }

  @action
  onRegisterTypeSelectorDMenuApi(api) {
    this.typeSelectorDMenuApi = api;
  }

  @action
  async onParentCategorySet(value, { set, name, index }) {
    const wasInheritingPermissions =
      !this.isEditingExistingCategory &&
      this.isParentRestricted &&
      deepEqual(this.permissions, this.#parentPermissions);

    await set(name, value, { index });
    if (
      !this.isEditingExistingCategory &&
      !this.args.transientData.nameEdited
    ) {
      await set("name", this.#typeDefaults.name);
    }

    if (value) {
      try {
        const result = await Category.reloadById(value);
        this.site.updateCategory(result.category).setupGroupsAndPermissions();
      } catch (error) {
        popupAjaxError(error);
        return;
      }
    }

    if (!this.isParentRestricted) {
      if (wasInheritingPermissions) {
        this.#setFormPermissions(this.#permissionDefaults.permissions);
      }
      return;
    }

    this.args.form.set("visibility", null);
    const permissions = this.#parentPermissions;
    if (!this.#shouldRetainPermissionsForParent(permissions)) {
      this.#setFormPermissions(
        permissions.map((permission) => ({ ...permission }))
      );
    }
  }

  @action
  goToSecurityTab(event) {
    if (event.target.tagName === "A") {
      event.preventDefault();
      this.args.setSelectedTab?.("security");
      if (!this.isEditingExistingCategory) {
        this.router.transitionTo("newCategory.tabs", "security");
      }
    }
  }

  #applyVisibilityChange(value) {
    // Save current permissions before switching to public
    if (value === "public" && this.isPrivateCategory) {
      this.#previousPermissions = (this.permissions || []).map((p) => ({
        ...p,
      }));
    }

    this.args.form.set("visibility", value);

    if (value === "public") {
      this.#setFormPermissions(this.#permissionDefaults.permissions);
    } else if (value === "group_restricted") {
      if (this.#previousPermissions?.length) {
        this.#setFormPermissions(this.#previousPermissions);
        this.#previousPermissions = null;
      } else {
        this.#setFormPermissions([]);
      }
    }
  }

  #currentPermissionsAreSubsetOf(parentPermissions) {
    const parentGroupIds = new Set(parentPermissions.map((p) => p.group_id));
    return (this.permissions || []).every((p) =>
      parentGroupIds.has(p.group_id)
    );
  }

  #shouldRetainPermissionsForParent(parentPermissions) {
    if (!this.isEditingExistingCategory) {
      return false;
    }

    return (
      this.#currentPermissionsArePrivate &&
      this.#currentPermissionsAreSubsetOf(parentPermissions)
    );
  }

  #setFormPermissions(permissions) {
    this.args.form.set("permissions", permissions);
  }

  #updateTypeDefaults(previousPermissions) {
    const next = this.#typeDefaults;
    if (!next) {
      return;
    }

    const data = this.args.transientData;
    const changes = {};
    if (deepEqual(this.permissions, previousPermissions)) {
      changes.permissions = this.#permissionDefaults.permissions;
    }

    if (!data.nameEdited && data.name !== next.name) {
      changes.name = next.name;
    }

    if (!data.styleEdited) {
      changes.style_type = next.style_type;
      changes.emoji = next.emoji;
      changes.icon = next.icon;
    }

    if (!data.colorEdited) {
      changes.color = next.color;
      if (!data.textColorEdited) {
        changes.text_color = next.text_color;
      }
    }

    return this.args.form.setProperties(changes);
  }

  <template>
    {{#if
      (and
        (not @category.isManagedEdit)
        (or this.isEditingExistingCategory @showAdvancedTabs)
      )
    }}
      <@form.Field
        @format="max"
        @name="category_type_ids"
        @showOptional={{false}}
        @title={{i18n "category.category_types"}}
        @type="custom"
        as |field|
      >
        <field.Control>
          {{! TODO (select-kit-replacement-cleanup) }}
          {{#if this.siteSettings.enable_new_select_controls}}
            <DSelect
              class="category-type-selector"
              @contentClass="category-type-selector__content"
              @describedBy={{field.describedBy}}
              @descriptionField="description"
              @id={{field.id}}
              @lockedValues={{lockedCategoryTypeIds field.value}}
              @multiple={{true}}
              @onChange={{fn this.onChangeCategoryTypeIds field}}
              @options={{this.selectableCategoryTypes}}
              @texts={{hash
                ariaLabel=field.title
                noResults=(i18n "category.category_types_no_results")
              }}
              @value={{field.value}}
              @valueRecords={{this.mapCategoryTypeIdsToTypes field.value}}
            >
              <:option as |option|>
                {{#let option.record as |type|}}
                  {{! Drawn here because the select draws only icon IDs, and a type may have just an emoji. }}
                  <span class="d-select__glyph category-type-selector__icon">
                    {{~#if type.svg_icon~}}
                      {{dIcon type.svg_icon}}
                    {{~else~}}
                      {{dEmoji type.icon alt="" skipTitle=true}}
                    {{~/if~}}
                  </span>
                  {{~#let (availableCategoryType type) as |available|~}}
                    <span
                      class={{dConcatClass
                        "category-type-selector__result"
                        (unless available "--unavailable")
                        (concat "--category-type-" type.id)
                      }}
                    >
                      {{~option.label}}
                      {{#unless available}}
                        <span class="category-type-selector__result-badge">
                          <PluginOutlet
                            @name="category-type-selector-result-badge"
                            @outletArgs={{lazyHash type=type}}
                          >
                            {{unavailableBadgeText type}}
                          </PluginOutlet>
                        </span>
                      {{/unless}}
                    </span>
                  {{~/let~}}
                {{/let}}
              </:option>
            </DSelect>
          {{else}}
            {{! TODO (select-kit-replacement-cleanup) }}
            <DMultiSelect
              class="category-type-selector"
              id={{field.id}}
              @contentClass="category-type-selector__content"
              @loadFn={{this.loadTypes}}
              @noResultsLabel={{i18n "category.category_types_no_results"}}
              @onChange={{fn this.onChangeCategoryTypes field}}
              @onRegisterDMenuApi={{this.onRegisterTypeSelectorDMenuApi}}
              @selection={{this.mapCategoryTypeIdsToTypes field.value}}
            >
              <:result as |type|>
                <div
                  class={{dConcatClass
                    "category-type-selector__result"
                    (unless (availableCategoryType type) "--unavailable")
                    (concat "--category-type-" type.id)
                  }}
                >
                  <div class="category-type-selector__name">
                    <span class="category-type-selector__icon">
                      {{#if type.svg_icon}}
                        {{dIcon type.svg_icon}}
                      {{else}}
                        {{dEmoji type.icon alt="" skipTitle=true}}
                      {{/if}}
                    </span>

                    {{type.name}}

                    {{#unless (availableCategoryType type)}}
                      <span class="category-type-selector__result-badge">
                        <PluginOutlet
                          @name="category-type-selector-result-badge"
                          @outletArgs={{lazyHash type=type}}
                        >
                          {{unavailableBadgeText type}}
                        </PluginOutlet>
                      </span>
                    {{/unless}}
                  </div>
                  <div class="category-type-selector__description">
                    {{type.description}}
                  </div>
                </div>
              </:result>
              <:selection as |type|>
                {{type.name}}
              </:selection>
            </DMultiSelect>
          {{/if}}
        </field.Control>
      </@form.Field>
    {{/if}}

    <@form.Section
      class={{dConcatClass
        "edit-category-tab"
        "edit-category-tab-general"
        (if (eq @selectedTab "general") "active")
      }}
    >
      {{#if this.showWarning}}
        <@form.Alert @icon="triangle-exclamation" @type="warning">
          {{trustHTML
            (i18n
              "category.uncategorized_general_warning"
              settingLink=this.uncategorizedSiteSettingLink
              customizeLink=this.customizeTextContentLink
            )
          }}
        </@form.Alert>
      {{/if}}

      <CategoryNameStyle
        @category={{@category}}
        @data={{@transientData}}
        @form={{@form}}
      />

      {{#unless (or @category.isUncategorizedCategory @category.isManagedEdit)}}
        <@form.Field
          class="edit-category-page__description-mode"
          @format="max"
          @helpText={{this.descriptionModeHelp}}
          @name="description_mode"
          @showOptional={{false}}
          @title={{i18n "category.description"}}
          @type="radio-group"
          as |field|
        >
          <field.Control
            aria-labelledby={{field.labelId}}
            class="--radio-cards"
            as |group|
          >
            <div class="form-kit__inline-radio">
              <group.Radio @value="simple" as |radio|>
                <radio.Title>
                  {{dIcon "check"}}
                  {{i18n "category.description_mode.simple"}}
                </radio.Title>
              </group.Radio>
              <group.Radio @value="topic" as |radio|>
                <radio.Title>
                  {{dIcon "check"}}
                  {{i18n "category.description_mode.topic"}}
                </radio.Title>
              </group.Radio>
            </div>
          </field.Control>
        </@form.Field>

        {{#if (eq @transientData.description_mode "simple")}}
          <@form.Field
            @format="max"
            @name="simple_description"
            @showTitle={{false}}
            @title={{i18n "category.description_mode.editor_label"}}
            @type="composer"
            as |field|
          >
            <field.Control
              @forceEditorMode={{RICH_EDITOR_MODE}}
              @placeholder={{i18n "category.description_mode.placeholder"}}
            />
          </@form.Field>
        {{else if @category.topic_url}}
          <@form.Button
            class="btn-default btn-small edit-category-description"
            @action={{this.editAboutTopic}}
            @icon="pencil"
            @label="category.description_mode.edit_topic"
          />
        {{/if}}

        <@form.Field
          @format="max"
          @name="parent_category_id"
          @onSet={{this.onParentCategorySet}}
          @title={{i18n "category.subcategory_of"}}
          @type="custom"
          as |field|
        >
          <field.Control>
            {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
            {{#if this.siteSettings.enable_new_select_controls}}
              <DSelectCategory
                @clearMode="button"
                @describedBy={{field.describedBy}}
                @descriptions={{false}}
                @disabled={{field.disabled}}
                @emit="ids"
                @exclude={{if @category.id (array @category.id)}}
                @id={{field.id}}
                @invalid={{if field.error true false}}
                @onChange={{field.set}}
                @permission="see"
                @subcategories={{this.allowSubCategoriesAsParent}}
                @texts={{hash
                  ariaLabel=field.title
                  placeholder=(i18n "category.none_subcategory_text")
                }}
                @uncategorized={{false}}
                @value={{@transientData.parent_category_id}}
              />
            {{else}}
              <CategoryChooser
                @onChange={{field.set}}
                @options={{hash
                  allowSubCategories=this.allowSubCategoriesAsParent
                  allowRestrictedCategories=true
                  allowUncategorized=false
                  excludeCategoryId=@category.id
                  none="category.none_subcategory_text"
                  clearable=true
                  caretUpIcon="chevron-up"
                  caretDownIcon="chevron-down"
                  displayCategoryDescription=false
                }}
                @value={{@transientData.parent_category_id}}
              />
            {{/if}}
          </field.Control>
        </@form.Field>
      {{/unless}}

      {{#if @category.is_special}}
        <@form.Container
          @format="max"
          @title={{i18n "category.visibility.title"}}
        >
          <@form.Alert @type="warning">
            {{#if @category.isUncategorizedCategory}}
              {{i18n "category.uncategorized_security_warning"}}
            {{else}}
              {{i18n "category.special_warning"}}
            {{/if}}
          </@form.Alert>
        </@form.Container>
      {{else if (not @category.isManagedEdit)}}
        <@form.Container
          class="--radio-cards"
          @format="max"
          @title={{i18n "category.visibility.title"}}
        >
          <@form.ConditionalContent
            @activeName={{this.categoryVisibility}}
            @onChange={{this.onChangeVisibility}}
            as |cc|
          >
            <cc.Conditions as |Condition|>
              {{#if this.isParentRestricted}}
                <DTooltip
                  @content={{i18n "category.subcategory_permissions_warning"}}
                >
                  <:trigger>
                    <Condition @disabled={{true}} @name="public">
                      {{dIcon "ban"}}
                      {{i18n this.publicVisibilityLabel}}
                    </Condition>
                  </:trigger>
                </DTooltip>
              {{else}}
                <Condition @name="public">
                  {{dIcon "check"}}
                  {{i18n this.publicVisibilityLabel}}
                </Condition>
              {{/if}}
              <Condition
                @locked={{this.privateVisibilityLocked}}
                @name="group_restricted"
              >
                {{#if this.privateVisibilityLocked}}
                  {{dIcon "lock"}}
                {{else}}
                  {{dIcon "check"}}
                {{/if}}
                {{i18n "category.visibility.group_restricted"}}
              </Condition>
            </cc.Conditions>

            <cc.Contents as |Content|>
              {{#if this.publicPermissionHintKey}}
                <Content @name="public">
                  <span class="category-permission-hint">
                    <DInterpolatedTranslation
                      @key={{this.publicPermissionHintKey}}
                      as |Placeholder|
                    >
                      <Placeholder @name="settings">
                        <a
                          href={{getURL "/new-category/security"}}
                          {{on "click" this.goToSecurityTab}}
                        >{{i18n "category.show_advanced"}}</a>
                      </Placeholder>
                    </DInterpolatedTranslation>
                  </span>
                </Content>
              {{/if}}
              <Content @name="group_restricted">
                <@form.Container
                  @format="max"
                  @title={{i18n "category.visibility.which_groups_can_access"}}
                >
                  {{! TODO (select-kit-replacement-cleanup) }}
                  {{#if this.siteSettings.enable_new_select_controls}}
                    <DSelectGroup
                      @disabled={{this.isParentRestricted}}
                      @multiple={{true}}
                      @onChange={{this.onChangeAccessGroups}}
                      @options={{this.availableAccessGroups}}
                      @texts={{hash
                        ariaLabel=(i18n
                          "category.visibility.which_groups_can_access"
                        )
                      }}
                      @value={{this.accessGroups}}
                    />
                  {{else}}
                    {{! TODO (select-kit-replacement-cleanup) }}
                    <GroupChooser
                      @content={{this.availableAccessGroups}}
                      @onChange={{this.onChangeAccessGroups}}
                      @options={{hash disabled=this.isParentRestricted}}
                      @value={{this.accessGroups}}
                    />
                  {{/if}}
                  {{! eslint-disable ember/template-no-invalid-interactive }}
                  <span
                    class="category-permission-hint"
                    {{on "click" this.goToSecurityTab}}
                  >
                    {{this.permissionHint}}
                  </span>
                </@form.Container>
              </Content>
            </cc.Contents>
          </@form.ConditionalContent>
        </@form.Container>
      {{/if}}
    </@form.Section>
  </template>
}
