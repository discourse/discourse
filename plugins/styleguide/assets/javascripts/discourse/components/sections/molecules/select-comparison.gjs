import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { i18n } from "discourse-i18n";
import CategoryChooserPair from "../../examples/molecules/select/migrating/category-chooser.gjs";
import categoryChooserSource from "../../examples/molecules/select/migrating/category-chooser?source=file";
import CategoryDropPair from "../../examples/molecules/select/migrating/category-drop.gjs";
import categoryDropSource from "../../examples/molecules/select/migrating/category-drop?source=file";
import CategorySelectorPair from "../../examples/molecules/select/migrating/category-selector.gjs";
import categorySelectorSource from "../../examples/molecules/select/migrating/category-selector?source=file";
import ColorPalettePickerPair from "../../examples/molecules/select/migrating/color-palette-picker.gjs";
import colorPalettePickerSource from "../../examples/molecules/select/migrating/color-palette-picker?source=file";
import ColorPalettesPair from "../../examples/molecules/select/migrating/color-palettes.gjs";
import colorPalettesSource from "../../examples/molecules/select/migrating/color-palettes?source=file";
import ComboBoxPair from "../../examples/molecules/select/migrating/combo-box.gjs";
import comboBoxSource from "../../examples/molecules/select/migrating/combo-box?source=file";
import DropdownSelectBoxPair from "../../examples/molecules/select/migrating/dropdown-select-box.gjs";
import dropdownSelectBoxSource from "../../examples/molecules/select/migrating/dropdown-select-box?source=file";
import EmailGroupUserChooserPair from "../../examples/molecules/select/migrating/email-group-user-chooser.gjs";
import emailGroupUserChooserSource from "../../examples/molecules/select/migrating/email-group-user-chooser?source=file";
import FlairChooserPair from "../../examples/molecules/select/migrating/flair-chooser.gjs";
import flairChooserSource from "../../examples/molecules/select/migrating/flair-chooser?source=file";
import FontSelectorPair from "../../examples/molecules/select/migrating/font-selector.gjs";
import fontSelectorSource from "../../examples/molecules/select/migrating/font-selector?source=file";
import FormTemplateChooserPair from "../../examples/molecules/select/migrating/form-template-chooser.gjs";
import formTemplateChooserSource from "../../examples/molecules/select/migrating/form-template-chooser?source=file";
import FutureDateInputSelectorPair from "../../examples/molecules/select/migrating/future-date-input-selector.gjs";
import futureDateInputSelectorSource from "../../examples/molecules/select/migrating/future-date-input-selector?source=file";
import GroupChooserPair from "../../examples/molecules/select/migrating/group-chooser.gjs";
import groupChooserSource from "../../examples/molecules/select/migrating/group-chooser?source=file";
import GroupDropdownPair from "../../examples/molecules/select/migrating/group-dropdown.gjs";
import groupDropdownSource from "../../examples/molecules/select/migrating/group-dropdown?source=file";
import HomepageStyleSelectorPair from "../../examples/molecules/select/migrating/homepage-style-selector.gjs";
import homepageStyleSelectorSource from "../../examples/molecules/select/migrating/homepage-style-selector?source=file";
import ListSettingPair from "../../examples/molecules/select/migrating/list-setting.gjs";
import listSettingSource from "../../examples/molecules/select/migrating/list-setting?source=file";
import MiniTagChooserPair from "../../examples/molecules/select/migrating/mini-tag-chooser.gjs";
import miniTagChooserSource from "../../examples/molecules/select/migrating/mini-tag-chooser?source=file";
import MultiSelectPair from "../../examples/molecules/select/migrating/multi-select.gjs";
import multiSelectSource from "../../examples/molecules/select/migrating/multi-select?source=file";
import MultipleCategoriesSelectorPair from "../../examples/molecules/select/migrating/multiple-categories-selector.gjs";
import multipleCategoriesSelectorSource from "../../examples/molecules/select/migrating/multiple-categories-selector?source=file";
import NotificationsFilterPair from "../../examples/molecules/select/migrating/notifications-filter.gjs";
import notificationsFilterSource from "../../examples/molecules/select/migrating/notifications-filter?source=file";
import PeriodChooserPair from "../../examples/molecules/select/migrating/period-chooser.gjs";
import periodChooserSource from "../../examples/molecules/select/migrating/period-chooser?source=file";
import SearchAdvancedCategoryChooserPair from "../../examples/molecules/select/migrating/search-advanced-category-chooser.gjs";
import searchAdvancedCategoryChooserSource from "../../examples/molecules/select/migrating/search-advanced-category-chooser?source=file";
import TagChooserPair from "../../examples/molecules/select/migrating/tag-chooser.gjs";
import tagChooserSource from "../../examples/molecules/select/migrating/tag-chooser?source=file";
import TagDropPair from "../../examples/molecules/select/migrating/tag-drop.gjs";
import tagDropSource from "../../examples/molecules/select/migrating/tag-drop?source=file";
import TagDropdownPair from "../../examples/molecules/select/migrating/tag-dropdown.gjs";
import tagDropdownSource from "../../examples/molecules/select/migrating/tag-dropdown?source=file";
import TagGroupChooserPair from "../../examples/molecules/select/migrating/tag-group-chooser.gjs";
import tagGroupChooserSource from "../../examples/molecules/select/migrating/tag-group-chooser?source=file";
import TagsIntersectionChooserPair from "../../examples/molecules/select/migrating/tags-intersection-chooser.gjs";
import tagsIntersectionChooserSource from "../../examples/molecules/select/migrating/tags-intersection-chooser?source=file";
import TimezoneInputPair from "../../examples/molecules/select/migrating/timezone-input.gjs";
import timezoneInputSource from "../../examples/molecules/select/migrating/timezone-input?source=file";
import TopicChooserPair from "../../examples/molecules/select/migrating/topic-chooser.gjs";
import topicChooserSource from "../../examples/molecules/select/migrating/topic-chooser?source=file";
import UserChooserPair from "../../examples/molecules/select/migrating/user-chooser.gjs";
import userChooserSource from "../../examples/molecules/select/migrating/user-chooser?source=file";
import UserNotificationsDropdownPair from "../../examples/molecules/select/migrating/user-notifications-dropdown.gjs";
import userNotificationsDropdownSource from "../../examples/molecules/select/migrating/user-notifications-dropdown?source=file";
import WatchedWordsPair from "../../examples/molecules/select/migrating/watched-words.gjs";
import watchedWordsSource from "../../examples/molecules/select/migrating/watched-words?source=file";
import StyleguideExample from "../../styleguide-example.gjs";
import StyleguideFilterChips from "../../styleguide-filter-chips.gjs";

/**
 * Every select-kit component next to what replaces it. `key` names the pair's description
 * under `styleguide.sections.select_comparison`.
 */
const PAIRS = [
  [
    "tags",
    "tag_chooser",
    "TagChooser",
    "DSelectTag",
    TagChooserPair,
    tagChooserSource,
  ],
  [
    "tags",
    "mini_tag_chooser",
    "MiniTagChooser",
    "DSelectTag",
    MiniTagChooserPair,
    miniTagChooserSource,
  ],
  [
    "tags",
    "tag_drop",
    "TagDrop",
    "DSelectTagFilter",
    TagDropPair,
    tagDropSource,
  ],
  [
    "tags",
    "tags_intersection_chooser",
    "TagsIntersectionChooser",
    "DSelectTagFilter",
    TagsIntersectionChooserPair,
    tagsIntersectionChooserSource,
  ],
  [
    "tags",
    "tag_dropdown",
    "TagDropdown",
    "DSelectTag",
    TagDropdownPair,
    tagDropdownSource,
  ],
  [
    "tags",
    "tag_group_chooser",
    "TagGroupChooser",
    "DSelectTagGroup",
    TagGroupChooserPair,
    tagGroupChooserSource,
  ],
  [
    "tags",
    "watched_words",
    "WatchedWords",
    "DSelectTag",
    WatchedWordsPair,
    watchedWordsSource,
  ],
  [
    "categories",
    "category_chooser",
    "CategoryChooser",
    "DSelectCategory",
    CategoryChooserPair,
    categoryChooserSource,
  ],
  [
    "categories",
    "category_selector",
    "CategorySelector",
    "DSelectCategory",
    CategorySelectorPair,
    categorySelectorSource,
  ],
  [
    "categories",
    "multiple_categories_selector",
    "MultipleCategoriesSelector",
    "DSelectCategory",
    MultipleCategoriesSelectorPair,
    multipleCategoriesSelectorSource,
  ],
  [
    "categories",
    "search_advanced_category_chooser",
    "SearchAdvancedCategoryChooser",
    "DSelectCategory",
    SearchAdvancedCategoryChooserPair,
    searchAdvancedCategoryChooserSource,
  ],
  [
    "categories",
    "category_drop",
    "CategoryDrop",
    "DSelectCategoryFilter",
    CategoryDropPair,
    categoryDropSource,
  ],
  [
    "people",
    "user_chooser",
    "UserChooser",
    "DSelectUser",
    UserChooserPair,
    userChooserSource,
  ],
  [
    "people",
    "email_group_user_chooser",
    "EmailGroupUserChooser",
    "DSelectUser",
    EmailGroupUserChooserPair,
    emailGroupUserChooserSource,
  ],
  [
    "people",
    "group_chooser",
    "GroupChooser",
    "DSelectGroup",
    GroupChooserPair,
    groupChooserSource,
  ],
  [
    "people",
    "group_dropdown",
    "GroupDropdown",
    "DSelectGroup",
    GroupDropdownPair,
    groupDropdownSource,
  ],
  [
    "people",
    "flair_chooser",
    "FlairChooser",
    "DSelect",
    FlairChooserPair,
    flairChooserSource,
  ],
  [
    "content",
    "topic_chooser",
    "TopicChooser",
    "DSelectTopic",
    TopicChooserPair,
    topicChooserSource,
  ],
  [
    "content",
    "form_template_chooser",
    "FormTemplateChooser",
    "DSelectFormTemplate",
    FormTemplateChooserPair,
    formTemplateChooserSource,
  ],
  [
    "notifications",
    "user_notifications_dropdown",
    "UserNotificationsDropdown",
    "UserNotificationLevel",
    UserNotificationsDropdownPair,
    userNotificationsDropdownSource,
  ],
  [
    "notifications",
    "notifications_filter",
    "NotificationsFilter",
    "DSelect",
    NotificationsFilterPair,
    notificationsFilterSource,
  ],
  [
    "time",
    "period_chooser",
    "PeriodChooser",
    "DSelectPeriod",
    PeriodChooserPair,
    periodChooserSource,
  ],
  [
    "time",
    "timezone_input",
    "TimezoneInput",
    "DSelectTimezone",
    TimezoneInputPair,
    timezoneInputSource,
  ],
  [
    "time",
    "future_date_input_selector",
    "FutureDateInputSelector",
    "DFutureDateInput",
    FutureDateInputSelectorPair,
    futureDateInputSelectorSource,
  ],
  [
    "appearance",
    "font_selector",
    "FontSelector",
    "DSelectFont",
    FontSelectorPair,
    fontSelectorSource,
  ],
  [
    "appearance",
    "color_palette_picker",
    "ColorPalettePicker",
    "DSelectColorPaletteList",
    ColorPalettePickerPair,
    colorPalettePickerSource,
  ],
  [
    "appearance",
    "color_palettes",
    "ColorPalettes",
    "DSelectColorPalette",
    ColorPalettesPair,
    colorPalettesSource,
  ],
  [
    "appearance",
    "homepage_style_selector",
    "HomepageStyleSelector",
    "DSelect",
    HomepageStyleSelectorPair,
    homepageStyleSelectorSource,
  ],
  ["generic", "combo_box", "ComboBox", "DSelect", ComboBoxPair, comboBoxSource],
  [
    "generic",
    "multi_select",
    "MultiSelect",
    "DSelect",
    MultiSelectPair,
    multiSelectSource,
  ],
  [
    "generic",
    "dropdown_select_box",
    "DropdownSelectBox",
    "DSelect",
    DropdownSelectBoxPair,
    dropdownSelectBoxSource,
  ],
  [
    "generic",
    "list_setting",
    "ListSetting",
    "SelectStringList",
    ListSettingPair,
    listSettingSource,
  ],
].map(([family, key, legacyName, name, component, code]) => ({
  family,
  key,
  legacyName,
  name,
  component,
  code,
}));

const FAMILIES = [...new Set(PAIRS.map((pair) => pair.family))];

/** The Migrating tab: each select-kit component beside its replacement, narrowed by family. */
export default class SelectComparison extends Component {
  @tracked family = "all";

  get families() {
    return ["all", ...FAMILIES].map((id) => ({
      id,
      label: i18n(`styleguide.sections.select_comparison.families.${id}`),
      count:
        id === "all"
          ? PAIRS.length
          : PAIRS.filter((pair) => pair.family === id).length,
    }));
  }

  get pairs() {
    return PAIRS.filter(
      (pair) => this.family === "all" || pair.family === this.family
    ).map((pair) => ({
      ...pair,
      title: `${pair.legacyName} → ${pair.name}`,
      description: i18n(
        `styleguide.sections.select_comparison.${pair.key}_description`
      ),
    }));
  }

  @action
  filter(family) {
    this.family = family;
  }

  <template>
    <div class="styleguide-select-comparison">
      <p class="styleguide-select-comparison__intro">
        {{i18n "styleguide.sections.select_comparison.intro"}}
      </p>

      <StyleguideFilterChips
        @active={{this.family}}
        @ariaLabel={{i18n "styleguide.sections.select_comparison.filter_label"}}
        @onChange={{this.filter}}
        @options={{this.families}}
      />

      <div class="styleguide-select-comparison__pairs">
        {{#each this.pairs key="key" as |pair|}}
          <StyleguideExample
            data-pair={{pair.key}}
            @code={{pair.code}}
            @description={{pair.description}}
            @title={{pair.title}}
          >
            <pair.component />
          </StyleguideExample>
        {{/each}}
      </div>
    </div>
  </template>
}
