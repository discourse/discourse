import { concat } from "@ember/helper";
import { action, computed } from "@ember/object";
import { cancel } from "@ember/runloop";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import { isEmpty } from "@ember/utils";
import { classNameBindings, classNames } from "@ember-decorators/component";
import CardContentsBase from "discourse/components/card-contents-base";
import CategoryLogo from "discourse/components/category-logo";
import FeaturedTopic from "discourse/components/topic-list/featured-topic";
import categoryVariables from "discourse/helpers/category-variables";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import categoryStyleType from "discourse/lib/category-style-type";
import { bind } from "discourse/lib/decorators";
import { number } from "discourse/lib/formatter";
import { wantsNewWindow } from "discourse/lib/intercept-click";
import discourseLater from "discourse/lib/later";
import { applyValueTransformer } from "discourse/lib/transformer";
import Category from "discourse/models/category";
import Composer from "discourse/models/composer";
import Topic from "discourse/models/topic";
import DButton from "discourse/ui-kit/d-button";
import DSkeleton from "discourse/ui-kit/d-skeleton";
import dEmoji from "discourse/ui-kit/helpers/d-emoji";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

const CATEGORY_HASHTAG_SELECTOR =
  'a.hashtag-cooked[data-type="category"][data-id]';
const LATEST_TOPICS_COUNT = 3;
const LATEST_TOPICS_CACHE_MS = 5 * 60 * 1000; // 5 minutes

const CategoryNameLink = <template>
  <a class="category-card__link" href={{@category.url}} ...attributes>
    {{#let
      (or (categoryStyleType @category.style_type) "square")
      as |styleType|
    }}
      <span
        class="category-card__style {{concat '--style-' styleType}}"
        style={{categoryVariables @category}}
      >
        {{#if (and (eq styleType "icon") @category.icon)}}
          {{dIcon @category.icon}}
        {{else if (and (eq styleType "emoji") @category.emoji)}}
          {{dEmoji @category.emoji}}
        {{/if}}
      </span>
    {{/let}}
    <span class="category-card__name">{{@category.name}}</span>
    {{yield}}
  </a>
</template>;

@classNames("category-card")
@classNameBindings("visible:show")
export default class CategoryCardContents extends CardContentsBase {
  @service composer;
  @service store;

  ancestorCategories = [];
  avatarDataAttrKey = "id";
  avatarSelector = CATEGORY_HASHTAG_SELECTOR;
  canShowWhenUserProfilesHidden = true;

  /** @type {import("discourse/models/category").default | null} */
  category = null;

  /** @type {string | number | null} */
  categoryId = null;
  elementId = "category-card";
  eventPrefix = null;
  focusOnShow = false;

  /** @type {import("discourse/models/topic").default[] | null} */
  latestTopics = null;
  menuIdentifier = "category-card";
  mentionSelector = CATEGORY_HASHTAG_SELECTOR;
  showCardBeforeLoad = false;
  triggerEvent = "pointerover";
  triggeringLinkSelector = CATEGORY_HASHTAG_SELECTOR;

  #hoverTimer;
  #latestTopicsCache = new Map();

  @computed("category.permission")
  get canCreateTopic() {
    if (!this.currentUser || !this.category) {
      return false;
    }

    const canCreateTopic =
      this.currentUser.can_create_topic && this.category.canCreateTopic;

    return applyValueTransformer("can-create-topic-button", canCreateTopic, {
      category: this.category,
      tag: null,
      createTopicDisabled: !canCreateTopic,
    });
  }

  @computed(
    "category.description_mode",
    "category.topic_url",
    "currentUser.admin"
  )
  get canEditDescription() {
    if (!this.currentUser || !this.category) {
      return false;
    }

    return (
      this.currentUser.admin &&
      this.category.description_mode !== "simple" &&
      !isEmpty(this.category.topic_url)
    );
  }

  @computed("category")
  get createTopicIcon() {
    const defaultIcon = "far-pen-to-square";

    return applyValueTransformer("create-topic-icon", defaultIcon, {
      site: this.site,
      defaultIcon,
      category: this.category,
      currentUser: this.currentUser,
    });
  }

  @computed("category")
  get createTopicLabel() {
    const defaultKey = "topic.create";
    const isSharedDraftsCategory =
      !isEmpty(this.site.shared_drafts_category_id) &&
      this.category?.id === this.site.shared_drafts_category_id;

    return applyValueTransformer(
      "create-topic-label",
      isSharedDraftsCategory ? "topic.create_shared_draft" : defaultKey,
      {
        site: this.site,
        defaultKey,
        category: this.category,
        currentUser: this.currentUser,
      }
    );
  }

  @computed("category.totalTopicCount")
  get topicCount() {
    return this.category?.totalTopicCount ?? 0;
  }

  @computed("topicCount")
  get showViewAll() {
    return this.topicCount > LATEST_TOPICS_COUNT;
  }

  didInsertElement() {
    super.didInsertElement(...arguments);
    this.appEvents.on("dom:clean", this, this._close);
    document.addEventListener("pointerout", this._pointerOut);
    this.element.addEventListener("pointerover", this._cardClickHandler);
  }

  willDestroyElement() {
    this.appEvents.off("dom:clean", this, this._close);
    document.removeEventListener("pointerout", this._pointerOut);
    this.element.removeEventListener("pointerover", this._cardClickHandler);
    super.willDestroyElement(...arguments);
  }

  @action
  createTopic() {
    this.composer.openNewTopic({ category: this.category });
    this._close();
  }

  @action
  async editDescription(event) {
    if (wantsNewWindow(event)) {
      return;
    }

    event.preventDefault();
    const topicUrl = this.category.topic_url;
    this._close();

    try {
      const topicJson = await ajax(`${topicUrl}.json`);
      const topic = Topic.create(topicJson);
      const post = this.store.createRecord("post", {
        ...topicJson.post_stream.posts[0],
        topic,
      });

      this.composer.open({
        action: Composer.EDIT,
        post,
        draftKey: topic.draft_key,
        draftSequence: topic.draft_sequence,
      });
    } catch (error) {
      popupAjaxError(error);
    }
  }

  async #loadAncestorCategories(category) {
    let result = this.#resolveAncestorCategories(category);

    if (!result.complete) {
      await Category.asyncFindBySlugPathWithID(category.id.toString());
      result = this.#resolveAncestorCategories(category);
    }

    return result.categories;
  }

  async #loadLatestTopics(category) {
    const cached = this.#latestTopicsCache.get(category.id);
    let topics = cached?.topics;

    if (!cached || Date.now() - cached.fetchedAt > LATEST_TOPICS_CACHE_MS) {
      try {
        const aboutTopicId = Number(category.topic_url?.split("/").pop());
        const list = await this.store.findFiltered("topicList", {
          filter: `${category.path.slice(1)}/l/latest`,
          params: { per_page: LATEST_TOPICS_COUNT + 1 },
        });

        topics = list.topics
          .filter((topic) => topic.id !== aboutTopicId)
          .slice(0, LATEST_TOPICS_COUNT);

        this.#latestTopicsCache.set(category.id, {
          topics,
          fetchedAt: Date.now(),
        });
      } catch {
        topics = [];
      }
    }

    if (!this.isDestroyed && this.category === category) {
      this.set("latestTopics", topics);
    }
  }

  #resolveAncestorCategories(category) {
    const categories = [];
    let parentCategoryId = category.parent_category_id;

    while (parentCategoryId) {
      const parent = Category.findById(parentCategoryId);

      if (!parent) {
        return { categories, complete: false };
      }

      categories.unshift(parent);
      parentCategoryId = parent.parent_category_id;
    }

    return { categories, complete: true };
  }

  @bind
  _cardClickHandler(event) {
    if (event.pointerType === "touch") {
      return;
    }

    if (this.element.contains(event.target)) {
      cancel(this.#hoverTimer);
      return;
    }

    const target = event.target.closest(CATEGORY_HASHTAG_SELECTOR);
    if (
      !target ||
      target.closest(".card-content") ||
      target.contains(event.relatedTarget)
    ) {
      return;
    }

    cancel(this.#hoverTimer);
    if (this.cardTarget !== target) {
      this.#hoverTimer = discourseLater(
        () => this._show(target.dataset.id, target),
        300
      );
    }
  }

  @bind
  _pointerOut(event) {
    if (
      !this.element.contains(event.target) &&
      !event.target.closest(CATEGORY_HASHTAG_SELECTOR)
    ) {
      return;
    }

    const nextTarget = event.relatedTarget;
    const hashtag = event.target.closest(CATEGORY_HASHTAG_SELECTOR);
    if (
      nextTarget &&
      (this.element.contains(nextTarget) || hashtag?.contains(nextTarget))
    ) {
      return;
    }

    cancel(this.#hoverTimer);
    this.#hoverTimer = discourseLater(() => this._close(), 300);
  }

  _close() {
    cancel(this.#hoverTimer);
    this.setProperties({
      ancestorCategories: [],
      category: null,
      categoryId: null,
      latestTopics: null,
    });
    super._close(...arguments);
  }

  async _showCallback(categoryId) {
    const target = this.cardTarget;
    this.setProperties({ categoryId, loading: true });

    try {
      const category = await Category.asyncFindById(categoryId);
      const ancestorCategories = category
        ? await this.#loadAncestorCategories(category)
        : [];

      if (
        this.isDestroyed ||
        this.categoryId !== categoryId ||
        this.cardTarget !== target
      ) {
        return;
      }

      if (!category) {
        this._close();
        return;
      }

      this.setProperties({
        ancestorCategories,
        category,
        loading: null,
        visible: true,
      });
      this.#loadLatestTopics(category);
      return category;
    } catch {
      if (
        !this.isDestroyed &&
        this.categoryId === categoryId &&
        this.cardTarget === target
      ) {
        this._close();
      }
    }
  }

  <template>
    {{#if this.visible}}
      <div class="card-content">
        <div class="card-row first-row">
          {{#if this.category.uploaded_logo.url}}
            <a
              aria-hidden="true"
              class="category-card__avatar"
              href={{this.category.url}}
              tabindex="-1"
            >
              <CategoryLogo @category={{this.category}} />
            </a>
          {{/if}}
          <div class="names">
            {{#if this.ancestorCategories.length}}
              <div class="category-card__ancestors">
                {{#each this.ancestorCategories as |ancestor|}}
                  <CategoryNameLink @category={{ancestor}} />
                {{/each}}
              </div>
            {{/if}}
            <div class="names__primary">
              <CategoryNameLink @category={{this.category}}>
                {{#if this.category.read_restricted}}
                  {{dIcon "lock"}}
                {{/if}}
              </CategoryNameLink>
            </div>
          </div>
          {{#if this.canCreateTopic}}
            <ul class="usercard-controls">
              <li>
                <DButton
                  class="btn-primary category-card__new-topic"
                  @action={{this.createTopic}}
                  @icon={{this.createTopicIcon}}
                  @label={{this.createTopicLabel}}
                />
              </li>
            </ul>
          {{/if}}
        </div>

        {{#if (or this.category.description this.canEditDescription)}}
          <div class="card-row second-row">
            {{#if this.category.description}}
              <div class="bio">
                {{trustHTML this.category.description}}
              </div>
            {{/if}}
            {{#if this.canEditDescription}}
              <a
                class="category-card__edit-description"
                href={{this.category.topic_url}}
                {{on "click" this.editDescription}}
              >
                {{dIcon "pencil"}}
                {{i18n "category.change_in_category_topic"}}
              </a>
            {{/if}}
          </div>
        {{/if}}

        {{#if this.latestTopics}}
          <div class="card-row category-card__latest">
            <div class="category-card__latest-title">
              {{i18n "category.latest_topics"}}
            </div>
            <ul class="category-card__topics">
              {{#each this.latestTopics as |topic|}}
                <li><FeaturedTopic @topic={{topic}} /></li>
              {{/each}}
            </ul>
            {{#if this.showViewAll}}
              <a class="category-card__view-all" href={{this.category.url}}>
                {{i18n
                  "category.view_all_topics"
                  number=(number this.topicCount)
                }}
              </a>
            {{/if}}
          </div>
        {{else if (eq this.latestTopics null)}}
          <DSkeleton class="card-row category-card__latest" @count={{3}} />
        {{/if}}
      </div>
    {{/if}}
  </template>
}
