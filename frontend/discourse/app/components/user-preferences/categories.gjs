import { get } from "@ember/object";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import { trackingCategoryFields } from "discourse/models/user";
import CategorySelector from "discourse/select-kit/components/category-selector";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelectCategory from "discourse/ui-kit/select/recipes/categories/d-select-category";
import { i18n } from "discourse-i18n";

/**
 * Ids of the categories held by the page's other lists, which a list must not offer.
 *
 * @param {object} model - The user, holding each list's ids.
 * @param {string} own - The list's own ids property, such as `muted_category_ids`.
 * @param {boolean} muteAll - Whether the page shows the regular list instead of the muted one.
 * @returns {number[]}
 */
function otherCategoryIds(model, own, muteAll) {
  return trackingCategoryFields(muteAll)
    .filter((key) => key !== own)
    .flatMap((key) => get(model, key) ?? []);
}

const Categories = <template>
  <div class="control-group category-notifications">
    <label class="control-label">{{i18n "user.categories_settings"}}</label>

    <div
      class="controls tracking-controls tracking-controls__watched-categories"
    >
      <label id="user-watched-categories-label">
        {{~dIcon "d-watching"}}
        {{i18n "user.watched_categories"~}}
      </label>
      {{#if @canSee}}
        <a class="show-tracking" href={{@model.watchingTopicsPath}}>{{i18n
            "user.tracked_topics_link"
          }}</a>
      {{/if}}
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if @siteSettings.enable_new_select_controls}}
        <DSelectCategory
          @ariaLabelledBy="user-watched-categories-label"
          @exclude={{otherCategoryIds
            @model
            "watched_category_ids"
            @siteSettings.mute_all_categories_by_default
          }}
          @multiple={{true}}
          @onChange={{fn (mut @model.watched_category_ids)}}
          @value={{@model.watched_category_ids}}
        />
      {{else}}
        <CategorySelector
          @blockedCategories={{@selectedCategories}}
          @categories={{@model.watchedCategories}}
          @onChange={{fn (mut @model.watchedCategories)}}
        />
      {{/if}}
    </div>
    <div class="instructions">{{i18n
        "user.watched_categories_instructions"
      }}</div>

    <div
      class="controls tracking-controls tracking-controls__tracked-categories"
    >
      <label id="user-tracked-categories-label">
        {{~dIcon "d-tracking"}}
        {{i18n "user.tracked_categories"~}}
      </label>
      {{#if @canSee}}
        <a class="show-tracking" href={{@model.trackingTopicsPath}}>{{i18n
            "user.tracked_topics_link"
          }}</a>
      {{/if}}
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if @siteSettings.enable_new_select_controls}}
        <DSelectCategory
          @ariaLabelledBy="user-tracked-categories-label"
          @exclude={{otherCategoryIds
            @model
            "tracked_category_ids"
            @siteSettings.mute_all_categories_by_default
          }}
          @multiple={{true}}
          @onChange={{fn (mut @model.tracked_category_ids)}}
          @value={{@model.tracked_category_ids}}
        />
      {{else}}
        <CategorySelector
          @blockedCategories={{@selectedCategories}}
          @categories={{@model.trackedCategories}}
          @onChange={{fn (mut @model.trackedCategories)}}
        />
      {{/if}}
    </div>
    <div class="instructions">{{i18n
        "user.tracked_categories_instructions"
      }}</div>

    <div
      class="controls tracking-controls tracking-controls__watched-first-categories"
    >
      <label id="user-watched-first-post-categories-label">
        {{~dIcon "d-watching-first"}}
        {{i18n "user.watched_first_post_categories"~}}
      </label>
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if @siteSettings.enable_new_select_controls}}
        <DSelectCategory
          @ariaLabelledBy="user-watched-first-post-categories-label"
          @exclude={{otherCategoryIds
            @model
            "watched_first_post_category_ids"
            @siteSettings.mute_all_categories_by_default
          }}
          @multiple={{true}}
          @onChange={{fn (mut @model.watched_first_post_category_ids)}}
          @value={{@model.watched_first_post_category_ids}}
        />
      {{else}}
        <CategorySelector
          @blockedCategories={{@selectedCategories}}
          @categories={{@model.watchedFirstPostCategories}}
          @onChange={{fn (mut @model.watchedFirstPostCategories)}}
        />
      {{/if}}
    </div>
    <div class="instructions">{{i18n
        "user.watched_first_post_categories_instructions"
      }}</div>

    {{#if @siteSettings.mute_all_categories_by_default}}
      <div
        class="controls tracking-controls tracking-controls__regular-categories"
      >
        <label id="user-regular-categories-label">
          {{~dIcon "d-regular"}}
          {{i18n "user.regular_categories"~}}
        </label>
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if @siteSettings.enable_new_select_controls}}
          <DSelectCategory
            @ariaLabelledBy="user-regular-categories-label"
            @exclude={{otherCategoryIds
              @model
              "regular_category_ids"
              @siteSettings.mute_all_categories_by_default
            }}
            @multiple={{true}}
            @onChange={{fn (mut @model.regular_category_ids)}}
            @value={{@model.regular_category_ids}}
          />
        {{else}}
          <CategorySelector
            @blockedCategories={{@selectedCategories}}
            @categories={{@model.regularCategories}}
            @onChange={{fn (mut @model.regularCategories)}}
          />
        {{/if}}
      </div>
      <div class="instructions">{{i18n
          "user.regular_categories_instructions"
        }}</div>
    {{else}}
      <div
        class="controls tracking-controls tracking-controls__muted-categories"
      >
        <label id="user-muted-categories-label">
          {{~dIcon "d-muted"}}
          {{i18n "user.muted_categories"~}}
        </label>

        {{#if @canSee}}
          <a class="show-tracking" href={{@model.mutedTopicsPath}}>{{i18n
              "user.tracked_topics_link"
            }}</a>
        {{/if}}

        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if @siteSettings.enable_new_select_controls}}
          <DSelectCategory
            @ariaLabelledBy="user-muted-categories-label"
            @exclude={{otherCategoryIds
              @model
              "muted_category_ids"
              @siteSettings.mute_all_categories_by_default
            }}
            @multiple={{true}}
            @onChange={{fn (mut @model.muted_category_ids)}}
            @value={{@model.muted_category_ids}}
          />
        {{else}}
          <CategorySelector
            @blockedCategories={{@selectedCategories}}
            @categories={{@model.mutedCategories}}
            @onChange={{fn (mut @model.mutedCategories)}}
          />
        {{/if}}
      </div>

      <div class="instructions">{{i18n
          (if
            @hideMutedTags
            "user.muted_categories_instructions"
            "user.muted_categories_instructions_dont_hide"
          )
        }}</div>
    {{/if}}
  </div>

  <span>
    <PluginOutlet
      @name="user-preferences-categories"
      @outletArgs={{lazyHash model=@model save=@save}}
    />
  </span>

  <br />

  <span>
    <PluginOutlet
      @name="user-custom-controls"
      @outletArgs={{lazyHash model=@model}}
    />
  </span>
</template>;

export default Categories;
