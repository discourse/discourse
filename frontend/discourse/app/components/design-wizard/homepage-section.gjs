import { array, fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { HORIZON_THEME_ID } from "discourse/lib/theme-selector";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

function isHorizon(themeId) {
  return themeId === HORIZON_THEME_ID;
}

// a picked layout replaces the homepage, so no homepage card reads as chosen
function isSelected(homepage, layout, id) {
  return !layout && homepage === id;
}

const TopicsMock = <template>
  {{#if (isHorizon @themeId)}}
    {{#each (array 1 2)}}
      <span class="design-wizard__mock-card">
        <span class="design-wizard__mock-avatar"></span>
        <span class="design-wizard__mock-line --title"></span>
        <span class="design-wizard__mock-line --text"></span>
        <span class="design-wizard__mock-badge"></span>
      </span>
    {{/each}}
  {{else}}
    {{#each (array 1 2 3 4)}}
      <span class="design-wizard__mock-row">
        <span class="design-wizard__mock-line --title"></span>
        <span class="design-wizard__mock-avatar"></span>
        <span class="design-wizard__mock-line --count"></span>
      </span>
    {{/each}}
  {{/if}}
</template>;

const CATEGORY_STYLE_OPTIONS = [
  { value: "categories_boxes", kind: "boxes" },
  { value: "categories_and_latest_topics", kind: "with-topics" },
  { value: "categories_only", kind: "only" },
];

function categoryStyleLabel(kind) {
  return i18n(`design_wizard.homepage.styles.${kind.replaceAll("-", "_")}`);
}

function categoryStyleKind(style) {
  if (style === "categories_only") {
    return "only";
  }

  if (style?.startsWith("categories_boxes")) {
    return "boxes";
  }

  return "with-topics";
}

const CategoriesMock = <template>
  {{#each (array "c1" "c2" "c3" "c4") as |box|}}
    <span class="design-wizard__mock-box --{{box}}">
      <span class="design-wizard__mock-line --title"></span>
      <span class="design-wizard__mock-line --text"></span>
      <span class="design-wizard__mock-line --text"></span>
    </span>
  {{/each}}
</template>;

const CategoryStyleMock = <template>
  {{#if (eq @kind "boxes")}}
    <CategoriesMock />
  {{else if (eq @kind "only")}}
    {{#each (array "c1" "c2" "c3" "c4") as |row|}}
      <span class="design-wizard__mock-row">
        <span class="design-wizard__mock-cat-badge --{{row}}"></span>
        <span class="design-wizard__mock-line --title"></span>
        <span class="design-wizard__mock-line --count"></span>
      </span>
    {{/each}}
  {{else}}
    <span class="design-wizard__mock-columns">
      <span class="design-wizard__mock-column">
        {{#each (array "c1" "c2" "c3") as |row|}}
          <span class="design-wizard__mock-row">
            <span class="design-wizard__mock-cat-badge --{{row}}"></span>
            <span class="design-wizard__mock-line --title"></span>
          </span>
        {{/each}}
      </span>
      <span class="design-wizard__mock-column">
        {{#each (array 1 2 3)}}
          <span class="design-wizard__mock-row">
            <span class="design-wizard__mock-avatar"></span>
            <span class="design-wizard__mock-line --title"></span>
          </span>
        {{/each}}
      </span>
    </span>
  {{/if}}
</template>;

const ConversationMock = <template>
  {{#each (array 1 2 3)}}
    <span class="design-wizard__mock-message">
      <span class="design-wizard__mock-avatar"></span>
      <span class="design-wizard__mock-message-body">
        <span class="design-wizard__mock-line --title"></span>
        <span class="design-wizard__mock-line --text"></span>
      </span>
    </span>
  {{/each}}
  <span class="design-wizard__mock-composer">
    <span class="design-wizard__mock-line --text"></span>
    <span class="design-wizard__mock-avatar"></span>
  </span>
</template>;

const DesignWizardHomepageSection = <template>
  <div class="design-wizard__homepage-cards">
    <button
      aria-pressed={{if (isSelected @homepage @layout "latest") "true" "false"}}
      class="design-wizard__homepage-card
        {{if (isSelected @homepage @layout 'latest') '--selected'}}"
      data-homepage="topics"
      type="button"
      {{on "click" (fn @onSelectHomepage "latest")}}
    >
      <span
        class="design-wizard__homepage-thumbnail --topics
          {{if (isHorizon @themeId) '--horizon'}}"
      >
        <TopicsMock @themeId={{@themeId}} />
      </span>
      {{i18n "design_wizard.homepage.topics"}}
    </button>
    <button
      aria-pressed={{if
        (isSelected @homepage @layout "categories")
        "true"
        "false"
      }}
      class="design-wizard__homepage-card
        {{if (isSelected @homepage @layout 'categories') '--selected'}}"
      data-homepage="categories"
      type="button"
      {{on "click" (fn @onSelectHomepage "categories")}}
    >
      <span class="design-wizard__homepage-thumbnail --categories">
        <CategoriesMock />
      </span>
      {{i18n "design_wizard.homepage.categories"}}
    </button>
    {{#each @additionalHomepages as |option|}}
      <button
        aria-pressed={{if
          (isSelected @homepage @layout option.id)
          "true"
          "false"
        }}
        class="design-wizard__homepage-card
          {{if (isSelected @homepage @layout option.id) '--selected'}}"
        data-homepage={{option.id}}
        type="button"
        {{on "click" (fn @onSelectHomepage option.id)}}
      >
        {{#if (eq option.illustration "conversation")}}
          <span
            aria-hidden="true"
            class="design-wizard__homepage-thumbnail --conversation"
          >
            <ConversationMock />
          </span>
        {{else}}
          <span class="design-wizard__homepage-thumbnail --icon">
            {{dIcon option.icon}}
          </span>
        {{/if}}
        {{option.name}}
      </button>
    {{/each}}
  </div>

  {{#if (isSelected @homepage @layout "categories")}}
    <div class="design-wizard__detail-group">
      <span class="design-wizard__label">
        {{i18n "design_wizard.homepage.category_page_style"}}
      </span>
      <div class="design-wizard__style-blocks">
        {{#let (categoryStyleKind @categoryPageStyle) as |selectedKind|}}
          {{#each CATEGORY_STYLE_OPTIONS as |option|}}
            <button
              aria-pressed={{if (eq selectedKind option.kind) "true" "false"}}
              class="design-wizard__style-block
                {{if (eq selectedKind option.kind) '--selected'}}"
              data-style={{option.value}}
              type="button"
              {{on "click" (fn @onSelectCategoryPageStyle option.value)}}
            >
              <span
                class="design-wizard__homepage-style-preview
                  {{if (eq option.kind 'boxes') '--boxes'}}"
              >
                <CategoryStyleMock @kind={{option.kind}} />
              </span>
              {{categoryStyleLabel option.kind}}
            </button>
          {{/each}}
        {{/let}}
      </div>
    </div>
  {{else}}
    {{#each @additionalHomepages as |option|}}
      {{#if (isSelected @homepage @layout option.id)}}
        <p class="design-wizard__detail-group">{{option.description}}</p>
      {{/if}}
    {{/each}}
  {{/if}}
</template>;

export default DesignWizardHomepageSection;
