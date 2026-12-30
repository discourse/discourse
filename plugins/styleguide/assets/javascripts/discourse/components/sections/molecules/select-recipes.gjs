import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { i18n } from "discourse-i18n";
import BadgeExample from "../../examples/molecules/select/recipes/badge.gjs";
import badgeSource from "../../examples/molecules/select/recipes/badge?source=file";
import CategoryExample from "../../examples/molecules/select/recipes/category.gjs";
import categorySource from "../../examples/molecules/select/recipes/category?source=file";
import CategoryFilterExample from "../../examples/molecules/select/recipes/category-filter.gjs";
import categoryFilterSource from "../../examples/molecules/select/recipes/category-filter?source=file";
import ColorPaletteExample from "../../examples/molecules/select/recipes/color-palette.gjs";
import colorPaletteSource from "../../examples/molecules/select/recipes/color-palette?source=file";
import ColorPaletteListExample from "../../examples/molecules/select/recipes/color-palette-list.gjs";
import colorPaletteListSource from "../../examples/molecules/select/recipes/color-palette-list?source=file";
import FontExample from "../../examples/molecules/select/recipes/font.gjs";
import fontSource from "../../examples/molecules/select/recipes/font?source=file";
import FormTemplateExample from "../../examples/molecules/select/recipes/form-template.gjs";
import formTemplateSource from "../../examples/molecules/select/recipes/form-template?source=file";
import GroupExample from "../../examples/molecules/select/recipes/group.gjs";
import groupSource from "../../examples/molecules/select/recipes/group?source=file";
import LocaleExample from "../../examples/molecules/select/recipes/locale.gjs";
import localeSource from "../../examples/molecules/select/recipes/locale?source=file";
import NotificationLevelExample from "../../examples/molecules/select/recipes/notification-level.gjs";
import notificationLevelSource from "../../examples/molecules/select/recipes/notification-level?source=file";
import PeriodExample from "../../examples/molecules/select/recipes/period.gjs";
import periodSource from "../../examples/molecules/select/recipes/period?source=file";
import PermissionExample from "../../examples/molecules/select/recipes/permission.gjs";
import permissionSource from "../../examples/molecules/select/recipes/permission?source=file";
import TagExample from "../../examples/molecules/select/recipes/tag.gjs";
import tagSource from "../../examples/molecules/select/recipes/tag?source=file";
import TagFilterExample from "../../examples/molecules/select/recipes/tag-filter.gjs";
import tagFilterSource from "../../examples/molecules/select/recipes/tag-filter?source=file";
import TagGroupExample from "../../examples/molecules/select/recipes/tag-group.gjs";
import tagGroupSource from "../../examples/molecules/select/recipes/tag-group?source=file";
import TimezoneExample from "../../examples/molecules/select/recipes/timezone.gjs";
import timezoneSource from "../../examples/molecules/select/recipes/timezone?source=file";
import TopicExample from "../../examples/molecules/select/recipes/topic.gjs";
import topicSource from "../../examples/molecules/select/recipes/topic?source=file";
import TopicListExample from "../../examples/molecules/select/recipes/topic-list.gjs";
import topicListSource from "../../examples/molecules/select/recipes/topic-list?source=file";
import UserExample from "../../examples/molecules/select/recipes/user.gjs";
import userSource from "../../examples/molecules/select/recipes/user?source=file";
import StyleguideExample from "../../styleguide-example.gjs";
import StyleguideFilterChips from "../../styleguide-filter-chips.gjs";

/**
 * Every recipe, in the order the Recipes tab lists them. `key` names the recipe's strings
 * under `styleguide.sections.select.recipes`.
 */
const RECIPES = [
  [
    "categories",
    "category",
    "DSelectCategory",
    CategoryExample,
    categorySource,
  ],
  [
    "categories",
    "category_filter",
    "DSelectCategoryFilter",
    CategoryFilterExample,
    categoryFilterSource,
  ],
  ["tags", "tag", "DSelectTag", TagExample, tagSource],
  ["tags", "tag_filter", "DSelectTagFilter", TagFilterExample, tagFilterSource],
  ["tags", "tag_group", "DSelectTagGroup", TagGroupExample, tagGroupSource],
  ["people", "user", "DSelectUser", UserExample, userSource],
  ["people", "group", "DSelectGroup", GroupExample, groupSource],
  ["content", "topic", "DSelectTopic", TopicExample, topicSource],
  [
    "content",
    "topic_list",
    "DSelectTopicList",
    TopicListExample,
    topicListSource,
  ],
  ["content", "badge", "DSelectBadge", BadgeExample, badgeSource],
  [
    "content",
    "form_template",
    "DSelectFormTemplate",
    FormTemplateExample,
    formTemplateSource,
  ],
  [
    "notifications",
    "notification_level",
    "DSelectNotificationLevel",
    NotificationLevelExample,
    notificationLevelSource,
  ],
  ["time", "period", "DSelectPeriod", PeriodExample, periodSource],
  ["time", "timezone", "DSelectTimezone", TimezoneExample, timezoneSource],
  ["appearance", "font", "DSelectFont", FontExample, fontSource],
  [
    "appearance",
    "color_palette",
    "DSelectColorPalette",
    ColorPaletteExample,
    colorPaletteSource,
  ],
  [
    "appearance",
    "color_palette_list",
    "DSelectColorPaletteList",
    ColorPaletteListExample,
    colorPaletteListSource,
  ],
  ["appearance", "locale", "DSelectLocale", LocaleExample, localeSource],
  [
    "access",
    "permission",
    "DSelectPermission",
    PermissionExample,
    permissionSource,
  ],
].map(([domain, key, name, component, code]) => ({
  domain,
  key,
  name,
  component,
  code,
}));

const DOMAINS = [...new Set(RECIPES.map((recipe) => recipe.domain))];

/** The Recipes tab: a live card for every recipe, narrowed by domain. */
export default class SelectRecipes extends Component {
  @tracked domain = "all";

  get domains() {
    return ["all", ...DOMAINS].map((id) => ({
      id,
      label: i18n(`styleguide.sections.select.recipes.domains.${id}`),
      count:
        id === "all"
          ? RECIPES.length
          : RECIPES.filter((recipe) => recipe.domain === id).length,
    }));
  }

  get recipes() {
    return RECIPES.filter(
      (recipe) => this.domain === "all" || recipe.domain === this.domain
    ).map((recipe) => ({
      ...recipe,
      description: i18n(
        `styleguide.sections.select.recipes.${recipe.key}.description`
      ),
      usedIn: i18n(`styleguide.sections.select.recipes.${recipe.key}.used_in`),
    }));
  }

  @action
  filter(domain) {
    this.domain = domain;
  }

  <template>
    <div class="select-recipes">
      <p class="select-recipes__intro">
        {{i18n "styleguide.sections.select.recipes.intro"}}
      </p>

      <StyleguideFilterChips
        @active={{this.domain}}
        @ariaLabel={{i18n "styleguide.sections.select.recipes.filter_label"}}
        @onChange={{this.filter}}
        @options={{this.domains}}
      />

      <div class="styleguide-group__examples select-recipes__grid">
        {{#each this.recipes key="key" as |recipe|}}
          <StyleguideExample
            data-recipe={{recipe.key}}
            @code={{recipe.code}}
            @description={{recipe.description}}
            @note={{recipe.usedIn}}
            @title={{recipe.name}}
          >
            <div class="select-examples__control">
              <recipe.component />
            </div>
          </StyleguideExample>
        {{/each}}
      </div>
    </div>
  </template>
}
