import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import { Input } from "@ember/component";
import { action, set } from "@ember/object";
import { trackedObject } from "@ember/reactive/collections";
import { service } from "@ember/service";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import withEventValue from "discourse/helpers/with-event-value";
import { isInvalidRange } from "discourse/lib/search";
import { resettableTracked } from "discourse/lib/tracked-tools";
import { escapeExpression } from "discourse/lib/utilities";
import Category from "discourse/models/category";
import ComboBox from "discourse/select-kit/components/combo-box";
import MultiSelect from "discourse/select-kit/components/multi-select";
import SearchAdvancedCategoryChooser from "discourse/select-kit/components/search-advanced-category-chooser";
import TagChooser from "discourse/select-kit/components/tag-chooser";
import UserChooser from "discourse/select-kit/components/user-chooser";
import DButton from "discourse/ui-kit/d-button";
import DDateInput from "discourse/ui-kit/d-date-input";
import DInputTip from "discourse/ui-kit/d-input-tip";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

const REGEXP_BLOCKS = /(([^" \t\n\x0B\f\r]+)?(("[^"]+")?))/g;

const REGEXP_USERNAME_PREFIX = /^(user:|@)/gi;
const REGEXP_CATEGORY_PREFIX = /^(category:|#)/gi;
const REGEXP_TAGS_PREFIX = /^(tags?:|#(?=[a-z0-9\-]+::tag))/gi;
const REGEXP_IN_PREFIX = /^(in|with):/gi;
const REGEXP_STATUS_PREFIX = /^status:/gi;
const REGEXP_MIN_POSTS_PREFIX = /^min_posts:/gi;
const REGEXP_MAX_POSTS_PREFIX = /^max_posts:/gi;
const REGEXP_MIN_VIEWS_PREFIX = /^min_views:/gi;
const REGEXP_MAX_VIEWS_PREFIX = /^max_views:/gi;
const REGEXP_POST_TIME_PREFIX = /^(before|after):/gi;
const REGEXP_TAGS_REPLACE = /(^(tags?:|#(?=[a-z0-9\-]+::tag))|::tag\s?$)/gi;

const REGEXP_CATEGORY_SLUG = /^(\#[a-zA-Z0-9\-:]+)/gi;
const REGEXP_CATEGORY_ID = /^(category:[0-9]+)/gi;
const REGEXP_POST_TIME_WHEN = /^(before|after)/gi;

const IN_OPTIONS_MAPPING = { images: "with" };

let _extraOptions = [];

function buildFilterOptions(keys, extraOptionsKey) {
  return keys
    .map((key) => ({
      name: i18n(`search.advanced.filters.${key}`),
      value: key === "private" ? "messages" : key,
    }))
    .concat(..._extraOptions.map((eo) => eo[extraOptionsKey]).filter(Boolean));
}

function inOptionsForUsers() {
  return buildFilterOptions(
    [
      // User actions
      "created",
      "posted",
      "likes",
      "bookmarks",
      // Read state
      "seen",
      "unseen",
      // Subscriptions
      "watching",
      "tracking",
      // Messages
      "all",
      "private",
    ],
    "inOptionsForUsers"
  );
}

function inOptionsForAll() {
  return buildFilterOptions(
    [
      // Post properties
      "first",
      "pinned",
      "wiki",
      "images",
      // Search scope
      "title",
    ],
    "inOptionsForAll"
  );
}

function statusOptions() {
  return [
    { name: i18n("search.advanced.statuses.open"), value: "open" },
    { name: i18n("search.advanced.statuses.closed"), value: "closed" },
    { name: i18n("search.advanced.statuses.public"), value: "public" },
    { name: i18n("search.advanced.statuses.archived"), value: "archived" },
    {
      name: i18n("search.advanced.statuses.noreplies"),
      value: "noreplies",
    },
    {
      name: i18n("search.advanced.statuses.single_user"),
      value: "single_user",
    },
  ].concat(..._extraOptions.map((eo) => eo.statusOptions).filter(Boolean));
}

function postTimeOptions() {
  return [
    { name: i18n("search.advanced.post.time.before"), value: "before" },
    { name: i18n("search.advanced.post.time.after"), value: "after" },
  ].concat(..._extraOptions.map((eo) => eo.postTimeOptions).filter(Boolean));
}

export function addAdvancedSearchOptions(options) {
  _extraOptions.push(options);
}

function termBlocks(term, regexPrefix) {
  const blocks = escapeExpression(term).match(REGEXP_BLOCKS) ?? [];
  return blocks.filter(
    (block) => block.length !== 0 && block.search(regexPrefix) !== -1
  );
}

export default class SearchAdvancedOptions extends Component {
  @service appEvents;
  @service currentUser;
  @service site;
  @service siteSettings;

  @resettableTracked isExpanded = this.args.expandFilters || false;

  inOptions = this.currentUser
    ? inOptionsForUsers().concat(inOptionsForAll())
    : inOptionsForAll();
  statusOptions = statusOptions();
  postTimeOptions = postTimeOptions();

  #statusMatch = new RegExp(
    `status:(${this.statusOptions.map((status) => status.value).join("|")})`,
    "i"
  );

  #collapseFilters = () => {
    this.isExpanded = false;
    this.args.onToggleFilters?.(false);
  };

  constructor() {
    super(...arguments);
    this.appEvents.on(
      "full-page-search:collapse-filters",
      this.#collapseFilters
    );
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.appEvents.off(
      "full-page-search:collapse-filters",
      this.#collapseFilters
    );
  }

  get searchTerm() {
    return this.args.searchTerm;
  }

  // Rebuilt from the search term, so editing the term resets the fields
  @cached
  get searchedTerms() {
    const terms = this.#parseTerm(this.searchTerm);
    return trackedObject({
      ...terms,
      special: trackedObject(terms.special),
      time: trackedObject(terms.time),
    });
  }

  // Filters of the shown results that are still set
  @cached
  get submittedFilterCount() {
    const active = this.#filters(this.searchedTerms);
    const submitted = this.#parseTerm(
      this.args.model?.grouped_search_result?.term
    );
    return this.#filters(submitted).filter((f) => active.includes(f)).length;
  }

  get showAllTagsCheckbox() {
    return this.searchedTerms.tags?.length > 1;
  }

  get invalidPostsRange() {
    return isInvalidRange(
      this.searchedTerms.min_posts,
      this.searchedTerms.max_posts
    );
  }

  get invalidViewsRange() {
    return isInvalidRange(
      this.searchedTerms.min_views,
      this.searchedTerms.max_views
    );
  }

  filterBlocks(regexPrefix) {
    return termBlocks(this.searchTerm, regexPrefix);
  }

  @action
  onChangeSearchTermMinPostCount(value) {
    this.searchedTerms.min_posts = value.length ? value : null;
    this._updateSearchTermForMinPostCount();
  }

  @action
  onChangeSearchTermMaxPostCount(value) {
    this.searchedTerms.max_posts = value.length ? value : null;
    this._updateSearchTermForMaxPostCount();
  }

  @action
  onChangeSearchTermMinViews(value) {
    this.searchedTerms.min_views = value.length ? value : null;
    this._updateSearchTermForMinViews();
  }

  @action
  onChangeSearchTermMaxViews(value) {
    this.searchedTerms.max_views = value.length ? value : null;
    this._updateSearchTermForMaxViews();
  }

  @action
  onChangeSearchTermForIn(selectedValues) {
    this.searchedTerms.in = selectedValues || [];
    this._updateSearchTermForIn();
  }

  @action
  onChangeSearchTermForStatus(value) {
    this.searchedTerms.status = value;
    this._updateSearchTermForStatus();
  }

  @action
  onChangeWhenTime(time) {
    if (time) {
      this.searchedTerms.time.when = time;
      this._updateSearchTermForPostTime();
    }
  }

  @action
  onChangeWhenDate(date) {
    this.searchedTerms.time.days = date ? date.format("YYYY-MM-DD") : null;
    this._updateSearchTermForPostTime();
  }

  @action
  onChangeSearchTermForCategory(categoryId) {
    this.searchedTerms.category = categoryId
      ? Category.findById(categoryId)
      : null;
    this._updateSearchTermForCategory();
  }

  @action
  onChangeSearchTermForUsername(username) {
    this.searchedTerms.username = username.length ? username : null;
    this._updateSearchTermForUsername();
  }

  @action
  onChangeSearchTermForTags(tags) {
    const tagNames = tags.map((t) => (typeof t === "object" ? t.name : t));
    this.searchedTerms.tags = tagNames.length ? tagNames : null;
    this._updateSearchTermForTags();
  }

  @action
  onChangeSearchTermForAllTags(event) {
    this.searchedTerms.special.all_tags = event.target.checked;
    this._updateSearchTermForTags();
  }

  // Plugins and themes pass `_updateSearchTermFor*` names here, so keep them stable
  @action
  onChangeSearchedTermField(path, updateFnName, value) {
    set(this.searchedTerms, path, value);
    this[updateFnName]();
  }

  @action
  toggleFilters() {
    this.isExpanded = !this.isExpanded;
    this.args.onToggleFilters?.(this.isExpanded);
  }

  #parseTerm(term) {
    const [tagsBlock] = this.siteSettings.tagging_enabled
      ? termBlocks(term, REGEXP_TAGS_PREFIX)
      : [];
    const allTags = !!tagsBlock?.includes("+");
    const [timeBlock] = termBlocks(term, REGEXP_POST_TIME_PREFIX);
    const value = (replaceRegEx, matchRegEx = replaceRegEx) => {
      const [block] = termBlocks(term, matchRegEx);
      return block?.replace(replaceRegEx, "").toLowerCase() || null;
    };

    return {
      username: value(REGEXP_USERNAME_PREFIX),
      category: this.#categoryFromTerm(term),
      tags:
        tagsBlock
          ?.replace(REGEXP_TAGS_REPLACE, "")
          .split(allTags ? "+" : ",") ?? null,
      in: this.#inFiltersFromTerm(term),
      special: { all_tags: allTags },
      status: value(REGEXP_STATUS_PREFIX, this.#statusMatch),
      min_posts: value(REGEXP_MIN_POSTS_PREFIX),
      max_posts: value(REGEXP_MAX_POSTS_PREFIX),
      min_views: value(REGEXP_MIN_VIEWS_PREFIX),
      max_views: value(REGEXP_MAX_VIEWS_PREFIX),
      time: {
        when:
          timeBlock?.match(REGEXP_POST_TIME_WHEN)[0].toLowerCase() ?? "before",
        days: timeBlock?.replace(REGEXP_POST_TIME_PREFIX, "") ?? null,
      },
    };
  }

  #filters(t) {
    return [
      t.username && `username:${t.username}`,
      t.category && `category:${t.category.id}`,
      t.tags?.length && `tags:${t.tags.join(t.special.all_tags ? "+" : ",")}`,
      t.in?.length && `in:${t.in}`,
      t.special.all_tags && "all_tags",
      t.status && `status:${t.status}`,
      t.min_posts && `min_posts:${t.min_posts}`,
      t.max_posts && `max_posts:${t.max_posts}`,
      t.min_views && `min_views:${t.min_views}`,
      t.max_views && `max_views:${t.max_views}`,
      t.time.days && `time:${t.time.when}:${t.time.days}`,
    ].filter(Boolean);
  }

  #categoryFromTerm(term) {
    const [block] = termBlocks(term, REGEXP_CATEGORY_PREFIX);
    if (!block) {
      return null;
    }

    const slugs = block.replace(REGEXP_CATEGORY_PREFIX, "").split(":");
    const categories = Category.list();
    if (slugs.length > 1) {
      return (
        categories.find(
          (category) =>
            category.parentCategory?.slug === slugs[0] &&
            category.slug === slugs[1]
        ) ?? null
      );
    }

    return (
      categories.find(
        (category) => !category.parentCategory && category.slug === slugs[0]
      ) ??
      categories.find((category) => category.slug === slugs[0]) ??
      (block.match(REGEXP_CATEGORY_ID) && Category.findById(slugs[0])) ??
      null
    );
  }

  #inFiltersFromTerm(term) {
    const validValues = this.inOptions.map((option) => option.value);
    const selectedFilters = [];

    for (const block of termBlocks(term, REGEXP_IN_PREFIX)) {
      let value = block.replace(REGEXP_IN_PREFIX, "").toLowerCase();
      // "in:personal" is an alias for "messages"
      if (value === "personal") {
        value = "messages";
      }
      if (validValues.includes(value) && !selectedFilters.includes(value)) {
        selectedFilters.push(value);
      }
    }

    return selectedFilters;
  }

  _updateSearchTermForTags() {
    const match = this.filterBlocks(REGEXP_TAGS_PREFIX);
    const tagFilter = this.searchedTerms.tags;
    let searchTerm = this.searchTerm || "";
    const containAllTags = this.searchedTerms.special.all_tags;

    if (tagFilter && tagFilter.length !== 0) {
      const joinChar = containAllTags ? "+" : ",";
      const tags = tagFilter.join(joinChar);

      if (match.length !== 0) {
        searchTerm = searchTerm.replace(match[0], `tags:${tags}`);
      } else {
        searchTerm += ` tags:${tags}`;
      }

      this._updateSearchTerm(searchTerm);
    } else if (match.length !== 0) {
      searchTerm = searchTerm.replace(match[0], "");
      this._updateSearchTerm(searchTerm);
    }
  }

  _updateSearchTermForCategory() {
    const match = this.filterBlocks(REGEXP_CATEGORY_PREFIX);
    const categoryFilter = this.searchedTerms.category;
    let searchTerm = this.searchTerm || "";

    const slugCategoryMatches =
      match.length !== 0 ? match[0].match(REGEXP_CATEGORY_SLUG) : null;
    const idCategoryMatches =
      match.length !== 0 ? match[0].match(REGEXP_CATEGORY_ID) : null;
    if (categoryFilter) {
      const id = categoryFilter.id;
      const slug = categoryFilter.slug;
      if (categoryFilter.parentCategory) {
        const parentSlug = categoryFilter.parentCategory.slug;
        if (slugCategoryMatches) {
          searchTerm = searchTerm.replace(
            slugCategoryMatches[0],
            `#${parentSlug}:${slug}`
          );
        } else if (idCategoryMatches) {
          searchTerm = searchTerm.replace(
            idCategoryMatches[0],
            `category:${id}`
          );
        } else if (slug) {
          searchTerm += ` #${parentSlug}:${slug}`;
        } else {
          searchTerm += ` category:${id}`;
        }

        this._updateSearchTerm(searchTerm);
      } else {
        if (slugCategoryMatches) {
          searchTerm = searchTerm.replace(slugCategoryMatches[0], `#${slug}`);
        } else if (idCategoryMatches) {
          searchTerm = searchTerm.replace(
            idCategoryMatches[0],
            `category:${id}`
          );
        } else if (slug) {
          searchTerm += ` #${slug}`;
        } else {
          searchTerm += ` category:${id}`;
        }

        this._updateSearchTerm(searchTerm);
      }
    } else {
      if (slugCategoryMatches) {
        searchTerm = searchTerm.replace(slugCategoryMatches[0], "");
      }
      if (idCategoryMatches) {
        searchTerm = searchTerm.replace(idCategoryMatches[0], "");
      }

      this._updateSearchTerm(searchTerm);
    }
  }

  _updateSearchTermForUsername() {
    const match = this.filterBlocks(REGEXP_USERNAME_PREFIX);
    const userFilter = this.searchedTerms.username;
    let searchTerm = this.searchTerm || "";

    if (userFilter && userFilter.length !== 0) {
      if (match.length !== 0) {
        searchTerm = searchTerm.replace(match[0], `@${userFilter}`);
      } else {
        searchTerm += ` @${userFilter}`;
      }

      this._updateSearchTerm(searchTerm);
    } else if (match.length !== 0) {
      searchTerm = searchTerm.replace(match[0], "");
      this._updateSearchTerm(searchTerm);
    }
  }

  _updateSearchTermForPostTime() {
    const match = this.filterBlocks(REGEXP_POST_TIME_PREFIX);
    const timeDaysFilter = this.searchedTerms.time.days;
    let searchTerm = this.searchTerm || "";

    if (timeDaysFilter) {
      const when = this.searchedTerms.time.when;
      if (match.length !== 0) {
        searchTerm = searchTerm.replace(match[0], `${when}:${timeDaysFilter}`);
      } else {
        searchTerm += ` ${when}:${timeDaysFilter}`;
      }

      this._updateSearchTerm(searchTerm);
    } else if (match.length !== 0) {
      searchTerm = searchTerm.replace(match[0], "");
      this._updateSearchTerm(searchTerm);
    }
  }

  _updateSearchTermForIn() {
    let searchTerm = this.searchTerm || "";
    const selectedFilters = this.searchedTerms.in || [];

    // Remove all existing in:/with: filters that match our options
    const allFilterValues = this.inOptions.map((option) => option.value);
    // Also include "personal" as an alias for "messages"
    allFilterValues.push("personal");

    const regExpAllIn = new RegExp(
      `\\s*(in|with):(${allFilterValues.join("|")})`,
      "gi"
    );
    searchTerm = searchTerm.replace(regExpAllIn, "");

    // Add the selected filters
    selectedFilters.forEach((filter) => {
      let keyword = "in";
      if (filter in IN_OPTIONS_MAPPING) {
        keyword = IN_OPTIONS_MAPPING[filter];
      }
      searchTerm += ` ${keyword}:${filter}`;
    });

    this._updateSearchTerm(searchTerm);
  }

  _updateSearchTermForStatus() {
    const match = this.filterBlocks(this.#statusMatch);
    const statusFilter = this.searchedTerms.status;
    let searchTerm = this.searchTerm || "";

    if (statusFilter) {
      if (match.length !== 0) {
        searchTerm = searchTerm.replace(match[0], `status:${statusFilter}`);
      } else {
        searchTerm += ` status:${statusFilter}`;
      }

      this._updateSearchTerm(searchTerm);
    } else if (match.length !== 0) {
      searchTerm = searchTerm.replace(match[0], "");
      this._updateSearchTerm(searchTerm);
    }
  }

  _updateSearchTermForMinPostCount() {
    const match = this.filterBlocks(REGEXP_MIN_POSTS_PREFIX);
    const postsCountFilter = this.searchedTerms.min_posts;
    let searchTerm = this.searchTerm || "";

    if (postsCountFilter) {
      if (match.length !== 0) {
        searchTerm = searchTerm.replace(
          match[0],
          `min_posts:${postsCountFilter}`
        );
      } else {
        searchTerm += ` min_posts:${postsCountFilter}`;
      }

      this._updateSearchTerm(searchTerm);
    } else if (match.length !== 0) {
      searchTerm = searchTerm.replace(match[0], "");
      this._updateSearchTerm(searchTerm);
    }
  }

  _updateSearchTermForMaxPostCount() {
    const match = this.filterBlocks(REGEXP_MAX_POSTS_PREFIX);
    const postsCountFilter = this.searchedTerms.max_posts;
    let searchTerm = this.searchTerm || "";

    if (postsCountFilter) {
      if (match.length !== 0) {
        searchTerm = searchTerm.replace(
          match[0],
          `max_posts:${postsCountFilter}`
        );
      } else {
        searchTerm += ` max_posts:${postsCountFilter}`;
      }

      this._updateSearchTerm(searchTerm);
    } else if (match.length !== 0) {
      searchTerm = searchTerm.replace(match[0], "");
      this._updateSearchTerm(searchTerm);
    }
  }

  _updateSearchTermForMinViews() {
    const match = this.filterBlocks(REGEXP_MIN_VIEWS_PREFIX);
    const viewsCountFilter = this.searchedTerms.min_views;
    let searchTerm = this.searchTerm || "";

    if (viewsCountFilter) {
      if (match.length !== 0) {
        searchTerm = searchTerm.replace(
          match[0],
          `min_views:${viewsCountFilter}`
        );
      } else {
        searchTerm += ` min_views:${viewsCountFilter}`;
      }

      this._updateSearchTerm(searchTerm);
    } else if (match.length !== 0) {
      searchTerm = searchTerm.replace(match[0], "");
      this._updateSearchTerm(searchTerm);
    }
  }

  _updateSearchTermForMaxViews() {
    const match = this.filterBlocks(REGEXP_MAX_VIEWS_PREFIX);
    const viewsCountFilter = this.searchedTerms.max_views;
    let searchTerm = this.searchTerm || "";

    if (viewsCountFilter) {
      if (match.length !== 0) {
        searchTerm = searchTerm.replace(
          match[0],
          `max_views:${viewsCountFilter}`
        );
      } else {
        searchTerm += ` max_views:${viewsCountFilter}`;
      }

      this._updateSearchTerm(searchTerm);
    } else if (match.length !== 0) {
      searchTerm = searchTerm.replace(match[0], "");
      this._updateSearchTerm(searchTerm);
    }
  }

  _updateSearchTerm(searchTerm) {
    this.args.onChangeSearchTerm(searchTerm.trim());
  }

  <template>
    <div
      class={{dConcatClass
        "advanced-filters"
        (if this.isExpanded "--is-expanded")
      }}
      ...attributes
    >
      <DButton
        class="advanced-filters__toggle btn-default"
        @action={{this.toggleFilters}}
        @ariaExpanded={{this.isExpanded}}
        @ariaLabel={{i18n "search.advanced.title"}}
      >
        {{#if this.submittedFilterCount}}
          <span class="badge-notification">{{this.submittedFilterCount}}</span>
        {{/if}}
        {{i18n "search.advanced.title"}}
        {{dIcon (if this.isExpanded "chevron-up" "chevron-down")}}
      </DButton>
      <PluginOutlet
        @name="full-page-search-advanced-header"
        @outletArgs={{lazyHash
          sortOrder=@sortOrder
          type=@searchType
          addSearchResults=@addSearchResults
          model=@model
          searchTerm=@searchTerm
        }}
      />
      {{#if this.isExpanded}}
        <div class="search-advanced-filters">
          <div class="search-advanced-options">
            <PluginOutlet
              @name="advanced-search-options-above"
              @outletArgs={{lazyHash
                searchTerm=@searchTerm
                searchedTerms=this.searchedTerms
                onChangeSearchedTermField=this.onChangeSearchedTermField
              }}
            />

            <div class="control-group advanced-search-category">
              <label class="control-label">
                {{i18n "search.advanced.in_category.label"}}
              </label>
              <div class="controls">
                <SearchAdvancedCategoryChooser
                  @id="search-in-category"
                  @onChange={{this.onChangeSearchTermForCategory}}
                  @value={{this.searchedTerms.category.id}}
                />
              </div>
            </div>

            {{#if this.siteSettings.tagging_enabled}}
              <div class="control-group advanced-search-tags">
                <label class="control-label">
                  {{i18n "search.advanced.with_tags.label"}}
                </label>
                <div class="controls">
                  <TagChooser
                    @everyTag={{true}}
                    @id="search-with-tags"
                    @onChange={{this.onChangeSearchTermForTags}}
                    @options={{hash
                      allowAny=false
                      headerAriaLabel=(i18n
                        "search.advanced.with_tags.aria_label"
                      )
                    }}
                    @tags={{this.searchedTerms.tags}}
                    @unlimitedTagCount={{true}}
                  />
                  {{#if this.showAllTagsCheckbox}}
                    <section class="field">
                      <label>
                        <Input
                          class="all-tags"
                          @checked={{this.searchedTerms.special.all_tags}}
                          @type="checkbox"
                          {{on "click" this.onChangeSearchTermForAllTags}}
                        />
                        {{i18n "search.advanced.filters.all_tags"}}
                      </label>
                    </section>
                  {{/if}}
                </div>
              </div>
            {{/if}}

            <div class="control-group advanced-search-topics-posts">
              <label class="control-label">
                {{i18n "search.advanced.filters.label"}}
              </label>
              <div class="controls">
                <MultiSelect
                  @content={{this.inOptions}}
                  @id="search-in-options"
                  @onChange={{this.onChangeSearchTermForIn}}
                  @options={{hash
                    headerAriaLabel=(i18n "search.advanced.filters.label")
                  }}
                  @value={{this.searchedTerms.in}}
                  @valueProperty="value"
                />
              </div>
            </div>

            <div class="control-group advanced-search-topic-status">
              <label class="control-label">
                {{i18n "search.advanced.statuses.label"}}
              </label>
              <div class="controls">
                <ComboBox
                  @content={{this.statusOptions}}
                  @id="search-status-options"
                  @onChange={{this.onChangeSearchTermForStatus}}
                  @options={{hash
                    none="user.locale.any"
                    headerAriaLabel=(i18n "search.advanced.statuses.label")
                    clearable=true
                  }}
                  @value={{this.searchedTerms.status}}
                  @valueProperty="value"
                />
              </div>
            </div>

            <div class="control-group advanced-search-posted-by">
              <label class="control-label">
                {{i18n "search.advanced.posted_by.label"}}
              </label>
              <div class="controls">
                <UserChooser
                  @id="search-posted-by"
                  @onChange={{this.onChangeSearchTermForUsername}}
                  @options={{hash
                    headerAriaLabel=(i18n
                      "search.advanced.posted_by.aria_label"
                    )
                    maximum=1
                    excludeCurrentUser=false
                  }}
                  @value={{this.searchedTerms.username}}
                />
              </div>
            </div>

            <div class="control-group advanced-search-posted-date">
              <label class="control-label">{{i18n
                  "search.advanced.post.time.label"
                }}</label>
              <div class="controls inline-form">
                <ComboBox
                  @content={{this.postTimeOptions}}
                  @id="postTime"
                  @onChange={{this.onChangeWhenTime}}
                  @value={{this.searchedTerms.time.when}}
                  @valueProperty="value"
                />
                <DDateInput
                  @ariaLabel={{i18n "search.advanced.post.time.aria_label"}}
                  @date={{this.searchedTerms.time.days}}
                  @inputId="search-post-date"
                  @onChange={{this.onChangeWhenDate}}
                />
              </div>
            </div>

            <div
              class={{dConcatClass
                "count-group control-group"
                (if this.invalidPostsRange "--invalid")
              }}
            >
              <label class="control-label">
                {{i18n "search.advanced.post.count.label"}}
              </label>
              <div class="controls">
                <Input
                  aria-describedby={{if
                    this.invalidPostsRange
                    "search-post-count-error"
                  }}
                  aria-invalid={{if this.invalidPostsRange "true"}}
                  aria-label={{i18n "search.advanced.post.min.aria_label"}}
                  class="input-small"
                  id="search-min-post-count"
                  min="0"
                  placeholder={{i18n "search.advanced.post.min.placeholder"}}
                  @type="number"
                  @value={{readonly this.searchedTerms.min_posts}}
                  {{on
                    "input"
                    (withEventValue this.onChangeSearchTermMinPostCount)
                  }}
                />
                {{dIcon "left-right"}}
                <Input
                  aria-describedby={{if
                    this.invalidPostsRange
                    "search-post-count-error"
                  }}
                  aria-invalid={{if this.invalidPostsRange "true"}}
                  aria-label={{i18n "search.advanced.post.max.aria_label"}}
                  class="input-small"
                  id="search-max-post-count"
                  min="0"
                  placeholder={{i18n "search.advanced.post.max.placeholder"}}
                  @type="number"
                  @value={{readonly this.searchedTerms.max_posts}}
                  {{on
                    "input"
                    (withEventValue this.onChangeSearchTermMaxPostCount)
                  }}
                />
              </div>
              {{#if this.invalidPostsRange}}
                <DInputTip
                  class="count-group__error"
                  @id="search-post-count-error"
                  @validation={{hash
                    failed=true
                    reason=(i18n "search.advanced.post.count.invalid_range")
                  }}
                />
              {{/if}}
            </div>

            <div
              class={{dConcatClass
                "count-group control-group"
                (if this.invalidViewsRange "--invalid")
              }}
            >
              <label class="control-label">
                {{i18n "search.advanced.views.label"}}
              </label>
              <div class="controls">
                <Input
                  aria-describedby={{if
                    this.invalidViewsRange
                    "search-views-error"
                  }}
                  aria-invalid={{if this.invalidViewsRange "true"}}
                  aria-label={{i18n "search.advanced.min_views.aria_label"}}
                  class="input-small"
                  id="search-min-views"
                  min="0"
                  placeholder={{i18n "search.advanced.min_views.placeholder"}}
                  @type="number"
                  @value={{readonly this.searchedTerms.min_views}}
                  {{on
                    "input"
                    (withEventValue this.onChangeSearchTermMinViews)
                  }}
                />
                {{dIcon "left-right"}}
                <Input
                  aria-describedby={{if
                    this.invalidViewsRange
                    "search-views-error"
                  }}
                  aria-invalid={{if this.invalidViewsRange "true"}}
                  aria-label={{i18n "search.advanced.max_views.aria_label"}}
                  class="input-small"
                  id="search-max-views"
                  min="0"
                  placeholder={{i18n "search.advanced.max_views.placeholder"}}
                  @type="number"
                  @value={{readonly this.searchedTerms.max_views}}
                  {{on
                    "input"
                    (withEventValue this.onChangeSearchTermMaxViews)
                  }}
                />
              </div>
              {{#if this.invalidViewsRange}}
                <DInputTip
                  class="count-group__error"
                  @id="search-views-error"
                  @validation={{hash
                    failed=true
                    reason=(i18n "search.advanced.views.invalid_range")
                  }}
                />
              {{/if}}
            </div>

            <PluginOutlet
              @name="advanced-search-options-below"
              @outletArgs={{lazyHash
                searchTerm=@searchTerm
                searchedTerms=this.searchedTerms
                onChangeSearchedTermField=this.onChangeSearchedTermField
              }}
            />
          </div>

          {{#if this.site.mobileView}}
            <div class="second-search-button">
              <DButton
                class="btn-primary search-cta"
                @action={{@search}}
                @ariaLabel="search.search_button"
                @disabled={{@searchButtonDisabled}}
                @icon="magnifying-glass"
                @label="search.search_button"
              />
            </div>
          {{/if}}
        </div>
      {{/if}}
    </div>
  </template>
}
