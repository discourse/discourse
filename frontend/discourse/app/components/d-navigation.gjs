import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import { untrack } from "@glimmer/validator";
import { action, get } from "@ember/object";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { service } from "@ember/service";
import BreadCrumbs from "discourse/components/bread-crumbs";
import BulkSelectToggle from "discourse/components/bulk-select-toggle";
import CategoryNotificationsTracking from "discourse/components/category-notifications-tracking";
import CreateTopicButton from "discourse/components/create-topic-button";
import MobileTabBarViews from "discourse/components/mobile-tab-bar/views";
import NavigationBar from "discourse/components/navigation-bar";
import NavigationOptionsMenu from "discourse/components/navigation-options-menu";
import PluginOutlet from "discourse/components/plugin-outlet";
import TagInfoButton from "discourse/components/tag-info-button";
import TagNotificationsTracking from "discourse/components/tag-notifications-tracking";
import TopicDismissButtons from "discourse/components/topic-dismiss-buttons";
import lazyHash from "discourse/helpers/lazy-hash";
import { filterTypeForMode } from "discourse/lib/filter-mode";
import { NotificationLevels } from "discourse/lib/notification-levels";
import {
  applyBehaviorTransformer,
  applyValueTransformer,
} from "discourse/lib/transformer";
import NavItem from "discourse/models/nav-item";
import CategoriesAdminDropdown from "discourse/select-kit/components/categories-admin-dropdown";
import TagCategoryAdminDropdown from "discourse/select-kit/components/tag-category-admin-dropdown";
import DButton from "discourse/ui-kit/d-button";
import dOnResize from "discourse/ui-kit/modifiers/d-on-resize";
import dScrollEdges from "discourse/ui-kit/modifiers/d-scroll-edges";

export default class DNavigation extends Component {
  @service router;
  @service site;
  @service siteSettings;
  @service currentUser;
  @service discovery;
  @service mobileTabBar;

  #topicCreator = {
    canCreate: () => this.args.canCreateTopic,
    create: () => this.clickCreateTopicButton(),
  };

  constructor() {
    super(...arguments);
    this.discovery.topicCreator = this.#topicCreator;
  }

  willDestroy() {
    super.willDestroy(...arguments);

    // The next list may already have registered its own
    if (this.discovery.topicCreator === this.#topicCreator) {
      this.discovery.topicCreator = null;
    }
  }

  get fixedCategoryPositions() {
    return this.siteSettings.fixed_category_positions;
  }

  get showCategoriesAdminDropdown() {
    return !this.mobileTabBar.enabled && this.fixedCategoryPositions;
  }

  get createTopicLabel() {
    const defaultKey = "topic.create";
    let value = this.site.desktopView ? defaultKey : "";

    if (
      value === defaultKey &&
      this.site.shared_drafts_category_id &&
      this.args.category?.id === this.site.shared_drafts_category_id
    ) {
      value = "topic.create_shared_draft";
    }

    return applyValueTransformer("create-topic-label", value, {
      site: this.site,
      defaultKey,
      category: this.args.category,
      currentUser: this.currentUser,
    });
  }

  get createTopicIcon() {
    const defaultIcon = "far-pen-to-square";

    return applyValueTransformer("create-topic-icon", defaultIcon, {
      site: this.site,
      defaultIcon,
      category: this.args.category,
      currentUser: this.currentUser,
    });
  }

  get showBulkSelectInNavControls() {
    const enableOnDesktop = applyValueTransformer(
      "bulk-select-in-nav-controls",
      false,
      { site: this.site }
    );

    return (
      (this.site.mobileView || enableOnDesktop) &&
      this.notCategoriesRoute &&
      this.args.canBulkSelect
    );
  }

  get filterType() {
    return filterTypeForMode(this.args.filterMode);
  }

  @cached
  get categories() {
    let categories = this.site.categoriesList;

    if (!this.siteSettings.allow_uncategorized_topics) {
      categories = categories.filter(
        (category) => category.id !== this.site.uncategorized_category_id
      );
    }

    if (this.currentUser?.indirectly_muted_category_ids) {
      categories = categories.filter(
        (category) =>
          !this.currentUser.indirectly_muted_category_ids.includes(category.id)
      );
    }

    return categories;
  }

  get showCategoryNotifications() {
    return this.args.category && this.currentUser;
  }

  get categoryNotificationLevel() {
    const mutedIds =
      this.currentUser &&
      get(this.currentUser, "indirectly_muted_category_ids");
    if (mutedIds?.includes(this.args.category.id)) {
      return NotificationLevels.MUTED;
    } else {
      return get(this.args.category, "notification_level");
    }
  }

  // don't show tag notification menu on tag intersections
  get showTagNotifications() {
    return this.args.tagNotification && !this.args.additionalTags;
  }

  get categoryReadOnlyBanner() {
    if (
      this.args.category &&
      this.currentUser &&
      this.args.createTopicDisabled
    ) {
      return this.args.category.read_only_banner;
    }
  }

  get showCategoryEdit() {
    return this.args.category?.canOpenEditor;
  }

  get showTagEdit() {
    return (
      this.args.tag &&
      this.args.tag.name !== "none" &&
      !this.args.additionalTags &&
      this.currentUser?.canEditTags
    );
  }

  get showTagInfoButton() {
    return (
      this.args.toggleTagInfo &&
      this.args.tag &&
      this.args.tag.name !== "none" &&
      !this.args.additionalTags &&
      !this.args.category
    );
  }

  get canCreatePrivateSubcategory() {
    const { category } = this.args;
    return (
      category?.can_create_private_subcategory &&
      category.ancestors.length < this.siteSettings.max_category_nesting
    );
  }

  get showCombinedAdminDropdown() {
    return (
      this.showCategoryEdit &&
      (this.showTagEdit || this.canCreatePrivateSubcategory)
    );
  }

  get combinedAdminDropdownTitle() {
    return this.showTagEdit
      ? "select_kit.components.tag_category_admin_dropdown.title"
      : "select_kit.components.tag_category_admin_dropdown.category_title";
  }

  @cached
  get navItems() {
    const { category, noSubcategories, skipCategoriesNavItem, tag } = this.args;
    const { filterType } = this;
    const currentRouteQueryParams = this.router.currentRoute?.queryParams;

    // Building the list, and its extension hooks, write to items they just read,
    // which a tracked render can't allow. So only the inputs above are tracked.
    return untrack(() => {
      const items = NavItem.buildList(category, {
        filterType,
        noSubcategories,
        currentRouteQueryParams,
        tag,
        siteSettings: this.siteSettings,
        skipCategoriesNavItem,
      });

      return applyValueTransformer("navigation-items", items, {
        category,
        tag,
        filterType,
      });
    });
  }

  // With the tab bar, the list's options sit in the menu beside its views,
  // which tag intersections go without, so they keep the controls here
  get optionsInTabBar() {
    return this.mobileTabBar.enabled && !this.args.additionalTags;
  }

  get showNewDismissCombo() {
    return (
      this.args.showResetNew &&
      this.filterType === "new" &&
      this.currentUser.unified_new_enabled
    );
  }

  get notCategoriesRoute() {
    return this.filterType !== "categories";
  }

  // The tab bar's lists show the dropdowns everywhere but the category list,
  // which they'd only filter down to itself
  get showBreadCrumbs() {
    return !(
      this.mobileTabBar.enabled &&
      !this.notCategoriesRoute &&
      !this.args.category
    );
  }

  @action
  resizeFilters([entry]) {
    this.revealActiveFilter(entry.target);
  }

  @action
  revealActiveFilter(strip) {
    strip.querySelector('a[aria-current="page"]')?.scrollIntoView({
      behavior: "instant",
      block: "nearest",
      inline: "center",
    });
  }

  @action
  async changeTagNotificationLevel(notificationLevel) {
    const response = await this.args.tagNotification.update({
      notification_level: notificationLevel,
    });

    const payload = response.responseJson;

    this.args.tagNotification.set("notification_level", notificationLevel);

    this.currentUser.setProperties({
      watched_tags: payload.watched_tags,
      watching_first_post_tags: payload.watching_first_post_tags,
      tracked_tags: payload.tracked_tags,
      muted_tags: payload.muted_tags,
      regular_tags: payload.regular_tags,
    });
  }

  @action
  changeCategoryNotificationLevel(notificationLevel) {
    this.args.category.setNotification(notificationLevel);
  }

  @action
  selectCategoryAdminDropdownAction(actionId) {
    switch (actionId) {
      case "create":
        this.args.createCategory();
        break;
      case "reorder":
        this.args.reorderCategories();
        break;
    }
  }

  @action
  handleTagCategoryAdmin(actionId) {
    switch (actionId) {
      case "editCategory":
        this.args.editCategory();
        break;
      case "createPrivateSubcategory":
        this.args.createPrivateSubcategory();
        break;
      case "editTag":
        this.editTag();
        break;
    }
  }

  @action
  clickCreateTopicButton() {
    applyBehaviorTransformer(
      "create-topic-button-click",
      () => this.args.createTopic(),
      { category: this.args.category, tag: this.args.tag }
    );
  }

  @action
  editTag() {
    this.router.transitionTo(
      "tag.edit.tab",
      this.args.tag.slug,
      this.args.tag.id,
      "general"
    );
  }

  <template>
    {{#if this.showBreadCrumbs}}
      <BreadCrumbs
        @additionalTags={{@additionalTags}}
        @categories={{this.categories}}
        @category={{@category}}
        @noSubcategories={{@noSubcategories}}
        @tag={{@tag}}
      />
    {{/if}}

    <PluginOutlet
      @name="after-breadcrumbs"
      @outletArgs={{lazyHash
        categories=this.categories
        category=@category
        tag=@tag
        additionalTags=@additionalTags
      }}
    />

    {{#unless @additionalTags}}
      {{! nav bar doesn't work with tag intersections }}
      {{#if this.mobileTabBar.enabled}}
        {{! Within the thumb's reach, in the strip the tab bar keeps for a
          section's views; it's gone while the bar is hidden }}
        <MobileTabBarViews>
          <PluginOutlet
            @name="before-mobile-navigation-bar"
            @outletArgs={{lazyHash category=@category tag=@tag}}
          />
          <div class="mobile-tab-bar__view-group">
            {{! Fades the edge with views past it, as the tabs do }}
            <NavigationBar
              @category={{@category}}
              @countAsBadge={{true}}
              @filterMode={{@filterMode}}
              @navItems={{this.navItems}}
              @tag={{@tag}}
              {{dScrollEdges}}
              {{dOnResize this.resizeFilters}}
              {{didUpdate this.revealActiveFilter this.navItems}}
            />
            {{! Admins can fix category positions to reorder; others reorder
              only once they're fixed }}
            <NavigationOptionsMenu
              @bulkSelectHelper={{@bulkSelectHelper}}
              @canChangeCategorySettings={{and
                @showCategoryAdmin
                this.currentUser.admin
              }}
              @canReorderCategories={{and
                @showCategoryAdmin
                (or this.currentUser.admin this.fixedCategoryPositions)
              }}
              @dismissRead={{@dismissRead}}
              @model={{@model}}
              @reorderCategories={{@reorderCategories}}
              @resetNew={{@resetNew}}
              @showBulkSelect={{this.showBulkSelectInNavControls}}
              @showDismissRead={{@showDismissRead}}
              @showNewDismissCombo={{this.showNewDismissCombo}}
              @showResetNew={{@showResetNew}}
            />
          </div>
        </MobileTabBarViews>
      {{else}}
        <NavigationBar
          @category={{@category}}
          @filterMode={{@filterMode}}
          @navItems={{this.navItems}}
          @tag={{@tag}}
        />
      {{/if}}
    {{/unless}}

    <div class="navigation-controls">
      {{#if (and this.showBulkSelectInNavControls (not this.optionsInTabBar))}}
        <BulkSelectToggle @bulkSelectHelper={{@bulkSelectHelper}} />
      {{/if}}

      {{#unless this.optionsInTabBar}}
        <TopicDismissButtons
          @dismissRead={{@dismissRead}}
          @model={{@model}}
          @position="top"
          @resetNew={{@resetNew}}
          @selectedTopics={{@bulkSelectHelper.selected}}
          @showDismissRead={{@showDismissRead}}
          @showNewDismissCombo={{this.showNewDismissCombo}}
          @showResetNew={{@showResetNew}}
        />
      {{/unless}}

      {{#if @showCategoryAdmin}}
        <PluginOutlet
          @name="categories-navigation-create"
          @outletArgs={{lazyHash
            reorderCategories=(if
              this.showCategoriesAdminDropdown @reorderCategories
            )
          }}
        >
          {{#if this.showCategoriesAdminDropdown}}
            <CategoriesAdminDropdown
              @onChange={{this.selectCategoryAdminDropdownAction}}
              @options={{hash triggerOnChangeOnTab=false}}
            />
          {{else}}
            <DButton
              class="btn-default"
              id="create-category"
              @action={{@createCategory}}
              @icon="plus"
              @label={{if
                (and this.site.mobileView (not this.mobileTabBar.enabled))
                "categories.category"
                "category.create"
              }}
            />
          {{/if}}
        </PluginOutlet>
      {{/if}}

      {{#if this.showCombinedAdminDropdown}}
        <TagCategoryAdminDropdown
          @canCreatePrivateSubcategory={{this.canCreatePrivateSubcategory}}
          @category={{@category}}
          @onChange={{this.handleTagCategoryAdmin}}
          @options={{hash
            none=this.combinedAdminDropdownTitle
            triggerOnChangeOnTab=false
          }}
          @tag={{if this.showTagEdit @tag}}
        />
      {{else}}
        {{#if (and @category this.showCategoryEdit)}}
          <DButton
            class="btn-default edit-category"
            @action={{@editCategory}}
            @icon="wrench"
            @title="category.edit_title"
          />
        {{/if}}

        {{#if this.showTagEdit}}
          <DButton
            class="btn-default"
            id="edit-tag"
            @action={{this.editTag}}
            @ariaLabel="tagging.edit"
            @icon="wrench"
            @title="tagging.edit"
          />
        {{/if}}
      {{/if}}

      {{#if this.showTagInfoButton}}
        <TagInfoButton
          @active={{@showTagInfo}}
          @loading={{@loadingTagInfo}}
          @toggleInfo={{@toggleTagInfo}}
        />
      {{/if}}

      <PluginOutlet
        @name="before-create-topic-button"
        @outletArgs={{lazyHash
          canCreateTopic=@canCreateTopic
          createTopicDisabled=@createTopicDisabled
          createTopicLabel=this.createTopicLabel
          additionalTags=@additionalTags
          category=@category
          tag=@tag
        }}
      />

      {{! The tab bar's create button starts topics and opens drafts }}
      {{#unless this.mobileTabBar.enabled}}
        <CreateTopicButton
          @action={{this.clickCreateTopicButton}}
          @btnTypeClass={{if
            this.siteSettings.modernize_foundation_theme
            "btn-primary"
          }}
          @canCreateTopic={{@canCreateTopic}}
          @icon={{this.createTopicIcon}}
          @label={{this.createTopicLabel}}
          @showDrafts={{if (gt @draftCount 0) true false}}
        />
      {{/unless}}

      <PluginOutlet
        @name="after-create-topic-button"
        @outletArgs={{lazyHash
          canCreateTopic=@canCreateTopic
          createTopicDisabled=@createTopicDisabled
          createTopicLabel=this.createTopicLabel
          category=@category
          tag=@tag
        }}
      />

      {{#if @category}}
        {{#unless @tag}}
          {{! don't show category notification menu on tag pages }}
          {{#if this.showCategoryNotifications}}
            {{#unless @category.deleted}}
              <CategoryNotificationsTracking
                @levelId={{this.categoryNotificationLevel}}
                @onChange={{this.changeCategoryNotificationLevel}}
                @showCaret={{false}}
                @showFullTitle={{false}}
              />
            {{/unless}}
          {{/if}}
        {{/unless}}
      {{/if}}

      {{#if @tag}}
        {{#unless @category}}
          {{! don't show tag notification menu on category pages }}
          {{#if this.showTagNotifications}}
            <TagNotificationsTracking
              @levelId={{@tagNotification.notification_level}}
              @onChange={{this.changeTagNotificationLevel}}
            />
          {{/if}}
        {{/unless}}
      {{/if}}
    </div>
  </template>
}
