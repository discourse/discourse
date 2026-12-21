import {
  click,
  currentURL,
  fillIn,
  triggerEvent,
  visit,
  waitUntil,
} from "@ember/test-helpers";
import { test } from "qunit";
import {
  SEARCH_TYPE_CATS_TAGS,
  SEARCH_TYPE_DEFAULT,
  SEARCH_TYPE_USERS,
} from "discourse/controllers/full-page-search";
import { cloneJSON } from "discourse/lib/object";
import { resetUserSearchCache } from "discourse/lib/user-search";
import Site from "discourse/models/site";
import searchFixtures from "discourse/tests/fixtures/search-fixtures";
import pretender, {
  fixturesByUrl,
  response,
} from "discourse/tests/helpers/create-pretender";
import { acceptance, selectDate } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

const IN_OPTIONS_SELECTOR =
  ".search-advanced-options .select-kit#search-in-options";

let searchResultClickTracked = false;

acceptance("Search - Full Page", function (needs) {
  needs.user();
  needs.settings({ tagging_enabled: true });
  needs.pretender((server, helper) => {
    server.get("/u/search/users", () => {
      return helper.response({
        users: [
          {
            username: "admin",
            name: "admin",
            avatar_template: "/images/avatar.png",
          },
        ],
      });
    });

    server.get("/admin/groups.json", () => {
      return helper.response({
        id: 2,
        automatic: true,
        name: "moderators",
        user_count: 4,
        alias_level: 0,
        visible: true,
        automatic_membership_email_domains: null,
        primary_group: false,
        title: null,
        grant_trust_level: null,
        incoming_email: null,
        notification_level: null,
        has_messages: true,
        is_member: true,
        mentionable: false,
        flair_url: null,
        flair_bg_color: null,
        flair_color: null,
      });
    });

    server.get("/badges.json", () => {
      return helper.response({
        badge_types: [{ id: 3, name: "Bronze", sort_order: 7 }],
        badge_groupings: [
          {
            id: 1,
            name: "Getting Started",
            description: null,
            position: 10,
            system: true,
          },
        ],
        badges: [
          {
            id: 17,
            name: "Reader",
            description:
              "Read every reply in a topic with more than 100 replies",
            grant_count: 0,
            allow_title: false,
            multiple_grant: false,
            icon: "certificate",
            image: null,
            listable: true,
            enabled: true,
            badge_grouping_id: 1,
            system: true,
            long_description:
              "This badge is granted the first time you read a long topic with more than 100 replies. Reading a conversation closely helps you follow the discussion, understand different viewpoints, and leads to more interesting conversations. The more you read, the better the conversation gets. As we like to say, Reading is Fundamental! :slight_smile:\n",
            slug: "reader",
            has_badge: false,
            badge_type_id: 3,
          },
        ],
      });
    });

    server.post("/search/click", () => {
      searchResultClickTracked = true;
      return helper.response({ success: "OK" });
    });
  });

  needs.hooks.afterEach(() => {
    searchResultClickTracked = false;
  });

  test("perform various searches", async function (assert) {
    await visit("/search");

    assert.dom(document.body).hasClass("search-page", "has body class");
    assert.dom(".search-container").exists("has container class");
    assert.dom(".search-query").exists();
    assert.dom(".fps-topic").doesNotExist();

    await fillIn(".search-query", "none");
    await click(".search-cta");

    assert.dom(".fps-topic").doesNotExist("has no results");
    assert.dom(".no-results-suggestion").exists();
    assert.dom(".google-search-form").exists();

    await fillIn(".search-query", "consectetur");
    await click(".search-cta");

    assert.dom(".fps-topic").exists({ count: 1 }, "has one post");
  });

  test("starting a new topic from no results opens a fresh draft", async function (assert) {
    pretender.get("/search", () =>
      response({
        grouped_search_result: { term: "none", can_create_topic: true },
      })
    );

    await visit("/search?q=none");
    await click(".no-results-suggestion a");

    assert
      .dom(".composer-action-create-topic")
      .exists("opens the composer in new topic mode");
    const composerModel = this.owner.lookup("service:composer").model;
    assert.true(
      /^new_topic_\d+$/.test(composerModel.draftKey),
      "uses a unique draft key"
    );
    assert.strictEqual(
      composerModel.draftSequence,
      0,
      "starts a fresh draft sequence"
    );
  });

  test("unknown search types fall back to post results", async function (assert) {
    await visit("/search?q=consectetur&search_type=unavailable_type");

    assert
      .dom(".fps-topic")
      .exists({ count: 1 }, "shows indexed results for a stale search URL");
    assert
      .dom('.search-types__type[data-search-type="topics_posts"]')
      .hasClass("active", "shows that the post search type is in effect");
  });

  test("a URL change to both the term and the type searches the new term", async function (assert) {
    await visit(`/search?q=dev&search_type=${SEARCH_TYPE_USERS}`);
    await visit("/search?q=consectetur");

    assert.dom(".search-query").hasValue("consectetur", "shows the new term");
    assert
      .dom(".fps-topic")
      .exists({ count: 1 }, "shows results for the new term");
  });

  test("picking a type after the URL drops the term keeps what was typed", async function (assert) {
    await visit("/search?q=dev");
    await visit("/search");
    await fillIn(".search-query", "consectetur");
    await click(`.search-types__type[data-search-type="${SEARCH_TYPE_USERS}"]`);

    assert.dom(".search-query").hasValue("consectetur");
  });

  test("search for personal messages", async function (assert) {
    await visit("/search");

    await fillIn(".search-query", "consectetur in:messages");
    await click(".search-cta");

    assert.dom(".fps-topic").exists({ count: 1 }, "has one post");

    assert
      .dom(".topic-status .d-icon-envelope")
      .exists({ count: 1 }, "shows the right icon");

    assert
      .dom(".search-highlight")
      .exists({ count: 1 }, "search highlights work");
  });

  test("escape search term", async function (assert) {
    await visit("/search");
    await fillIn(".search-query", "@<script>prompt(1337)</script>gmail.com");

    await click(".advanced-filters__toggle");

    assert.strictEqual(
      selectKit("#search-posted-by").header().label(),
      "&lt;script&gt;prompt(1337)&lt;/script&gt;gmail.com"
    );
  });

  test("update category through advanced search UI", async function (assert) {
    const categoryChooser = selectKit(
      ".search-advanced-options .category-chooser"
    );

    await visit("/search");
    await click(".advanced-filters__toggle");

    await fillIn(".search-query", "none");

    await categoryChooser.expand();
    await categoryChooser.fillInFilter("faq");
    await categoryChooser.selectRowByValue(4);

    assert.strictEqual(
      selectKit("#search-in-category").header().label(),
      "faq"
    );

    assert
      .dom(".search-query")
      .hasValue("none #faq", 'has updated search term to "none #faq"');
  });

  test("update category without slug through advanced search UI", async function (assert) {
    const categoryChooser = selectKit(
      ".search-advanced-options .category-chooser"
    );

    await visit("/search");
    await click(".advanced-filters__toggle");

    await fillIn(".search-query", "none");

    await categoryChooser.expand();
    await categoryChooser.fillInFilter("快乐的");
    await categoryChooser.selectRowByValue(240);

    assert.strictEqual(
      selectKit("#search-in-category").header().label(),
      "快乐的"
    );

    assert
      .dom(".search-query")
      .hasValue(
        "none category:240",
        'has updated search term to "none category:240"'
      );
  });

  test("update in:title filter through advanced search UI", async function (assert) {
    const inSelector = selectKit(IN_OPTIONS_SELECTOR);

    await visit("/search");
    await click(".advanced-filters__toggle");
    await fillIn(".search-query", "none");
    await inSelector.expand();
    await inSelector.selectRowByValue("title");

    assert.strictEqual(
      inSelector.header().value(),
      "title",
      'has "in title" selected'
    );
    assert
      .dom(".search-query")
      .hasValue("none in:title", 'has updated search term to "none in:title"');

    await fillIn(".search-query", "none in:titleasd");

    assert.strictEqual(
      inSelector.header().value(),
      null,
      "does not have title selected for invalid filter"
    );
  });

  test("update in:likes filter through advanced search UI", async function (assert) {
    const inSelector = selectKit(IN_OPTIONS_SELECTOR);

    await visit("/search");
    await click(".advanced-filters__toggle");
    await fillIn(".search-query", "none");
    await inSelector.expand();
    await inSelector.selectRowByValue("likes");

    assert.strictEqual(
      inSelector.header().value(),
      "likes",
      'has "I liked" selected'
    );
    assert
      .dom(".search-query")
      .hasValue("none in:likes", 'has updated search term to "none in:likes"');
  });

  test("update in:messages filter through advanced search UI", async function (assert) {
    const inSelector = selectKit(IN_OPTIONS_SELECTOR);

    await visit("/search");
    await click(".advanced-filters__toggle");
    await fillIn(".search-query", "none");
    await inSelector.expand();
    await inSelector.selectRowByValue("messages");

    assert.strictEqual(
      inSelector.header().value(),
      "messages",
      'has "In my messages" selected'
    );

    assert
      .dom(".search-query")
      .hasValue(
        "none in:messages",
        'has updated search term to "none in:messages"'
      );

    await fillIn(".search-query", "none in:personal-direct");

    assert.strictEqual(
      inSelector.header().value(),
      null,
      "does not have messages selected for personal-direct filter"
    );
  });

  test("update in:seen filter through advanced search UI", async function (assert) {
    const inSelector = selectKit(IN_OPTIONS_SELECTOR);

    await visit("/search");
    await click(".advanced-filters__toggle");
    await fillIn(".search-query", "none");
    await inSelector.expand();
    await inSelector.selectRowByValue("seen");

    assert.strictEqual(
      inSelector.header().value(),
      "seen",
      "has seen selected"
    );

    assert
      .dom(".search-query")
      .hasValue("none in:seen", "it should update the search term");

    await fillIn(".search-query", "none in:seenasdan");

    assert.strictEqual(
      inSelector.header().value(),
      null,
      "does not have seen selected for invalid filter"
    );
  });

  test("update in filter through advanced search UI", async function (assert) {
    const inSelector = selectKit(IN_OPTIONS_SELECTOR);

    await visit("/search");

    await click(".advanced-filters__toggle");
    await fillIn(".search-query", "none");
    await inSelector.expand();
    await inSelector.selectRowByValue("bookmarks");

    assert.strictEqual(
      inSelector.header().value(),
      "bookmarks",
      'has "I bookmarked" selected'
    );
    assert
      .dom(".search-query")
      .hasValue(
        "none in:bookmarks",
        'has updated search term to "none in:bookmarks"'
      );
  });

  test("selecting multiple in: filters through advanced search UI", async function (assert) {
    const inSelector = selectKit(IN_OPTIONS_SELECTOR);

    await visit("/search?expanded=true");
    await fillIn(".search-query", "none");
    await inSelector.expand();
    await inSelector.selectRowByValue("title");
    await inSelector.selectRowByValue("likes");

    assert.true(
      inSelector.header().value().includes("title"),
      "has title selected"
    );
    assert.true(
      inSelector.header().value().includes("likes"),
      "has likes selected"
    );
    assert
      .dom(".search-query")
      .hasValue("none in:title in:likes", "has both filters in search term");

    await inSelector.deselectItemByValue("title");

    assert
      .dom(".search-query")
      .hasValue("none in:likes", "removes deselected filter from search term");
  });

  test("duplicate in: filters in search term are deduplicated", async function (assert) {
    const inSelector = selectKit(IN_OPTIONS_SELECTOR);

    await visit("/search?expanded=true");
    await fillIn(".search-query", "test in:likes in:likes in:title in:title");

    assert.strictEqual(
      inSelector.header().value(),
      "likes,title",
      "deduplicates filters in the multi-select"
    );

    await inSelector.expand();
    await inSelector.selectRowByValue("seen");

    assert
      .dom(".search-query")
      .hasValue(
        "test in:likes in:title in:seen",
        "deduplicates filters in the search term when user interacts with the filter"
      );
  });

  test("update status through advanced search UI", async function (assert) {
    const statusSelector = selectKit(
      ".search-advanced-options .select-kit#search-status-options"
    );

    await visit("/search");

    await click(".advanced-filters__toggle");
    await fillIn(".search-query", "none");
    await statusSelector.expand();
    await statusSelector.selectRowByValue("closed");

    assert.strictEqual(
      statusSelector.header().label(),
      "are closed",
      'has "are closed" populated'
    );
    assert
      .dom(".search-query")
      .hasValue(
        "none status:closed",
        'has updated search term to "none status:closed"'
      );
  });

  test("doesn't update status filter header if wrong value entered through searchbox", async function (assert) {
    const statusSelector = selectKit(
      ".search-advanced-options .select-kit#search-status-options"
    );

    await visit("/search");

    await click(".advanced-filters__toggle");
    await fillIn(".search-query", "status:none");

    assert.strictEqual(
      statusSelector.header().label(),
      "any",
      'has "any" populated'
    );
  });

  test("doesn't update in filter header if wrong value entered through searchbox", async function (assert) {
    const inSelector = selectKit(IN_OPTIONS_SELECTOR);

    await visit("/search");

    await click(".advanced-filters__toggle");
    await fillIn(".search-query", "in:none");

    assert.strictEqual(
      inSelector.header().value(),
      null,
      "has no filters selected"
    );
  });

  test("update post time through advanced search UI", async function (assert) {
    await visit("/search?expanded=true&q=after:2018-08-22");

    assert
      .dom(".search-query")
      .hasValue(
        "after:2018-08-22",
        "it should update the search term correctly"
      );

    await visit("/search");
    await click(".advanced-filters__toggle");

    await fillIn(".search-query", "none");

    const postTimeSelector = selectKit(
      ".search-advanced-options .select-kit#postTime"
    );
    await postTimeSelector.expand();
    await postTimeSelector.selectRowByValue("after");
    await selectDate(".date-picker#search-post-date", "2016-10-05");

    assert.strictEqual(
      postTimeSelector.header().label(),
      "after",
      'has "after" populated'
    );

    assert
      .dom(".search-query")
      .hasValue(
        "none after:2016-10-05",
        'has updated search term to "none after:2016-10-05"'
      );

    await postTimeSelector.expand();
    await postTimeSelector.selectRowByValue("before");

    assert
      .dom(".search-query")
      .hasValue("none before:2016-10-05", "switches the date to before");
  });

  test("clearing the post date through advanced search UI removes it from the search term", async function (assert) {
    await visit("/search?expanded=true&q=none");

    await selectDate(".date-picker#search-post-date", "2016-10-05");

    assert
      .dom(".search-query")
      .hasValue("none before:2016-10-05", "the date is applied");

    await fillIn(".date-picker#search-post-date", "");
    await triggerEvent(".date-picker#search-post-date", "change");

    assert
      .dom(".search-query")
      .hasValue("none", "the date is removed from the search term");
    assert
      .dom(".date-picker#search-post-date")
      .hasValue("", "the date input is cleared");
  });

  test("update min post count through advanced search UI", async function (assert) {
    await visit("/search");
    await click(".advanced-filters__toggle");
    await fillIn(".search-query", "none");
    await fillIn("#search-min-post-count", "5");

    assert.dom("#search-min-post-count").hasValue("5", 'has "5" populated');
    assert
      .dom(".search-query")
      .hasValue(
        "none min_posts:5",
        'has updated search term to "none min_posts:5"'
      );
  });

  test("update max post count through advanced search UI", async function (assert) {
    await visit("/search");
    await click(".advanced-filters__toggle");
    await fillIn(".search-query", "none");
    await fillIn("#search-max-post-count", "5");

    assert.dom("#search-max-post-count").hasValue("5", 'has "5" populated');
    assert
      .dom(".search-query")
      .hasValue(
        "none max_posts:5",
        'has updated search term to "none max_posts:5"'
      );
  });

  test("validates min/max post count range and prevents search when invalid", async function (assert) {
    let searchRequests = 0;
    pretender.get("/search", () => {
      searchRequests++;
      return response({
        grouped_search_result: { term: "consectetur" },
        posts: [],
        topics: [],
      });
    });

    await visit("/search");
    await click(".advanced-filters__toggle");
    await fillIn(".search-query", "consectetur");
    await fillIn("#search-max-post-count", "100");
    await fillIn("#search-min-post-count", "500");

    assert
      .dom("#search-min-post-count")
      .hasAttribute("min", "0", "enforces non-negative min attribute")
      .hasAttribute("aria-invalid", "true", "marks min input invalid")
      .hasAttribute(
        "aria-describedby",
        "search-post-count-error",
        "links min input to error tip"
      );
    assert
      .dom("#search-max-post-count")
      .hasAttribute("min", "0", "enforces non-negative min attribute")
      .hasAttribute("aria-invalid", "true", "marks max input invalid");
    assert
      .dom("#search-post-count-error")
      .hasText(
        i18n("search.advanced.post.count.invalid_range"),
        "shows inline validation error for inverted post count range"
      );

    await click(".search-cta");

    assert.strictEqual(
      searchRequests,
      0,
      "does not execute search when post count range is invalid"
    );
    assert
      .dom(".advanced-filters.--is-expanded")
      .exists("keeps advanced filters open when validation fails");
    assert
      .dom(".search-notice .fps-invalid")
      .doesNotExist("does not duplicate error notice while filters are open");

    await fillIn("#search-min-post-count", "50");

    assert
      .dom("#search-post-count-error")
      .doesNotExist("clears error once range is valid");

    await click(".search-cta");

    assert.strictEqual(
      searchRequests,
      1,
      "executes search once range is corrected"
    );
    assert
      .dom(".advanced-filters.--is-expanded")
      .doesNotExist("collapses filters on valid search");
  });

  test("validates min/max views range and allows equal bounds", async function (assert) {
    let searchRequests = 0;
    pretender.get("/search", () => {
      searchRequests++;
      return response({
        grouped_search_result: { term: "consectetur" },
        posts: [],
        topics: [],
      });
    });

    await visit("/search");
    await click(".advanced-filters__toggle");
    await fillIn(".search-query", "consectetur");
    await fillIn("#search-max-views", "100");
    await fillIn("#search-min-views", "500");

    assert
      .dom("#search-views-error")
      .hasText(
        i18n("search.advanced.views.invalid_range"),
        "shows inline validation error for inverted views range"
      );

    await click(".search-cta");

    assert.strictEqual(
      searchRequests,
      0,
      "does not execute search when views range is invalid"
    );

    await fillIn("#search-min-views", "100");

    assert
      .dom("#search-views-error")
      .doesNotExist("allows equal min and max views");

    await click(".search-cta");

    assert.strictEqual(searchRequests, 1, "executes search with equal bounds");
  });

  test("shows range error notice when filters are collapsed", async function (assert) {
    let searchRequests = 0;
    pretender.get("/search", () => {
      searchRequests++;
      return response({
        grouped_search_result: { term: "consectetur" },
        posts: [],
        topics: [],
      });
    });

    await visit("/search");
    await fillIn(".search-query", "consectetur min_posts:500 max_posts:100");
    await click(".search-cta");

    assert.strictEqual(
      searchRequests,
      0,
      "does not execute search when typed range is invalid"
    );
    assert
      .dom(".search-notice .fps-invalid")
      .hasText(
        i18n("search.advanced.post.count.invalid_range"),
        "displays range error notice while filters are collapsed"
      );

    await click(".advanced-filters__toggle");

    assert
      .dom(".search-notice .fps-invalid")
      .doesNotExist("hides top-level notice once inline error is visible");
    assert
      .dom("#search-post-count-error")
      .exists("shows inline error inside expanded filters");

    await fillIn("#search-max-post-count", "600");

    assert
      .dom("#search-post-count-error")
      .doesNotExist("clears inline error after fixing max");

    await click(".search-cta");

    assert.strictEqual(searchRequests, 1, "executes search after fixing range");
  });

  test("range validation is scoped to the default search type", async function (assert) {
    await visit("/search");
    await fillIn(".search-query", "admin min_posts:500 max_posts:100");
    await click(`.search-types__type[data-search-type="${SEARCH_TYPE_USERS}"]`);
    await click(".search-cta");

    assert
      .dom(".search-notice .fps-invalid")
      .doesNotExist("a Users search is not blocked by the range filter");

    await click(
      `.search-types__type[data-search-type="${SEARCH_TYPE_DEFAULT}"]`
    );
    await click(".search-cta");

    assert
      .dom(".search-notice .fps-invalid")
      .hasText(
        i18n("search.advanced.post.count.invalid_range"),
        "returning to Posts reports the invalid range"
      );
  });

  test("reports an invalid range when the filters panel is recreated collapsed", async function (assert) {
    await visit("/search");
    await click(".advanced-filters__toggle");

    await click(`.search-types__type[data-search-type="${SEARCH_TYPE_USERS}"]`);
    await click(
      `.search-types__type[data-search-type="${SEARCH_TYPE_DEFAULT}"]`
    );

    assert
      .dom(".advanced-filters.--is-expanded")
      .doesNotExist("the recreated filters start collapsed");

    await fillIn(".search-query", "consectetur min_posts:500 max_posts:100");
    await click(".search-cta");

    assert
      .dom(".search-notice .fps-invalid")
      .hasText(
        i18n("search.advanced.post.count.invalid_range"),
        "the notice explains the blocked search"
      );
  });

  test("does not duplicate the range notice when the recreated filters are expanded", async function (assert) {
    await visit("/search?expanded=true");
    await click(".advanced-filters__toggle");

    await click(`.search-types__type[data-search-type="${SEARCH_TYPE_USERS}"]`);
    await click(
      `.search-types__type[data-search-type="${SEARCH_TYPE_DEFAULT}"]`
    );

    assert
      .dom(".advanced-filters.--is-expanded")
      .exists("the recreated filters follow the expanded param");

    await fillIn(".search-query", "consectetur min_posts:500 max_posts:100");
    await click(".search-cta");

    assert
      .dom(".search-notice .fps-invalid")
      .doesNotExist("the inline tip alone reports the error");
    assert
      .dom("#search-post-count-error")
      .exists("the inline tip is visible inside the open panel");
  });

  test("validate advanced search when initially empty", async function (assert) {
    const inSelector = selectKit(IN_OPTIONS_SELECTOR);

    await visit("/search?expanded=true");
    await inSelector.expand();
    await inSelector.selectRowByValue("likes");

    assert.strictEqual(
      inSelector.header().value(),
      "likes",
      'has "I liked" selected'
    );

    assert
      .dom(".search-query")
      .hasValue("in:likes", 'has updated search term to "in:likes"');

    await fillIn(".search-query", "in:likesasdas");

    assert.strictEqual(
      inSelector.header().value(),
      null,
      "does not have likes selected for invalid filter"
    );
  });

  test("advanced search keeps tag names in the search term", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    await visit("/search?expanded=true&q=tags:dog");

    assert.dom(".advanced-search-tags .d-select").exists("renders DSelect");
    assert
      .dom(".advanced-search-tags .select-kit")
      .doesNotExist("replaces the legacy tag chooser");
    await dSelect(".advanced-search-tags .d-select").selectByName("monkey");

    assert
      .dom(".search-query")
      .hasValue(
        "tags:dog,monkey",
        "preserves held names and appends the chosen tag name"
      );
  });

  test("all tags checkbox only visible for two or more tags", async function (assert) {
    await visit("/search?expanded=true");

    const tagSelector = selectKit("#search-with-tags");

    await tagSelector.expand();
    await tagSelector.selectRowByName("monkey");

    assert.dom("input.all-tags").isNotVisible("all tags checkbox not visible");

    await tagSelector.selectRowByName("gazelle");
    assert.dom("input.all-tags").isVisible("all tags checkbox is visible");

    await tagSelector.deselectItemByName("gazelle");
    assert
      .dom("input.all-tags")
      .isNotVisible("all tags checkbox is hidden again");
  });

  test("removing tags from the search term clears the tags filter", async function (assert) {
    await visit("/search?expanded=true");

    const tagSelector = selectKit("#search-with-tags");
    await tagSelector.expand();
    await tagSelector.selectRowByName("monkey");
    assert.dom(".search-query").hasValue("tags:monkey");

    await fillIn(".search-query", "");
    assert.strictEqual(tagSelector.header().value(), null);
  });

  test("removing several tags also resets the all tags option", async function (assert) {
    pretender.get("/search", (request) =>
      response({ grouped_search_result: { term: request.queryParams.q } })
    );
    await visit("/search?q=none%20tags%3Amonkey%2Bgazelle&expanded=true");

    const tagSelector = selectKit("#search-with-tags");
    assert.dom("input.all-tags").isVisible("all tags checkbox is visible");
    assert.dom("input.all-tags").isChecked("all tags checkbox is checked");
    assert
      .dom(".advanced-filters__toggle .badge-notification")
      .hasText("2", "counts the tags filter and all tags option");

    await fillIn(".search-query", "none");

    assert.strictEqual(
      tagSelector.header().value(),
      null,
      "has no tags selected"
    );
    assert.dom("input.all-tags").isNotVisible("all tags checkbox is hidden");
    assert
      .dom(".advanced-filters__toggle .badge-notification")
      .doesNotExist("has no active filters");

    await tagSelector.expand();
    await tagSelector.selectRowByName("monkey");

    assert
      .dom(".search-query")
      .hasValue("none tags:monkey", "has the new tag filter");
    assert.strictEqual(
      tagSelector.header().value(),
      "monkey",
      "has the new tag selected"
    );

    await tagSelector.selectRowByName("gazelle");

    assert
      .dom(".search-query")
      .hasValue("none tags:monkey,gazelle", "matches any of the selected tags");
    assert
      .dom("input.all-tags")
      .isVisible("all tags checkbox is visible again");
    assert.dom("input.all-tags").isNotChecked("all tags checkbox is unchecked");
    assert.strictEqual(
      tagSelector.header().value(),
      "monkey,gazelle",
      "has both tags selected"
    );
  });

  test("deselecting all tags through the picker preserves other filters and resets the all tags option", async function (assert) {
    pretender.get("/search", (request) =>
      response({ grouped_search_result: { term: request.queryParams.q } })
    );
    await visit(
      "/search?q=none%20status%3Aopen%20tags%3Amonkey%2Bgazelle&expanded=true"
    );

    const tagSelector = selectKit("#search-with-tags");
    await tagSelector.expand();
    await tagSelector.deselectItemByName("monkey");
    await tagSelector.deselectItemByName("gazelle");

    assert
      .dom(".search-query")
      .hasValue("none status:open", "preserves the status filter");
    assert.strictEqual(
      tagSelector.header().value(),
      null,
      "has no tags selected"
    );
    assert.dom("input.all-tags").isNotVisible("all tags checkbox is hidden");
    assert
      .dom(".advanced-filters__toggle .badge-notification")
      .hasText("1", "counts only the status filter");

    await tagSelector.selectRowByName("monkey");
    await tagSelector.selectRowByName("gazelle");

    assert
      .dom(".search-query")
      .hasValue(
        "none status:open tags:monkey,gazelle",
        "preserves the status filter and matches any selected tag"
      );
    assert
      .dom(".advanced-filters__toggle .badge-notification")
      .hasText("1", "waits for a search to count the new tags");

    await click(".search-cta");

    assert
      .dom(".advanced-filters__toggle .badge-notification")
      .hasText("2", "counts the searched filters");
  });

  test("search for users", async function (assert) {
    await visit("/search");

    await fillIn(".search-query", "admin");
    assert.dom(".fps-user-item").doesNotExist("has no user results");

    await click(".advanced-filters__toggle");
    await click(`.search-types__type[data-search-type="${SEARCH_TYPE_USERS}"]`);

    assert.dom(".search-filters").doesNotExist("has no filters");

    await click(".search-cta");

    assert.dom(".fps-user-item").exists({ count: 1 }, "has one user result");

    await click(
      `.search-types__type[data-search-type="${SEARCH_TYPE_DEFAULT}"]`
    );

    assert
      .dom(".search-filters")
      .exists("returning to topic/posts shows filters");
    assert.dom(".fps-user-item").doesNotExist("has no user results");
  });

  test("search for users with a category filter", async function (assert) {
    let lookupTerm;
    pretender.get("/u/search/users", (request) => {
      lookupTerm = request.queryParams.term;
      return response({
        users: [{ username: "admin", avatar_template: "/images/avatar.png" }],
      });
    });

    await visit("/search?q=%23bug%20admin&search_type=users");

    assert.strictEqual(lookupTerm, "admin", "looks up only the name");
    assert.dom(".fps-user-item").exists({ count: 1 }, "shows the user");
    assert.dom(".search-container").doesNotIncludeText("No results found");
  });

  test("search for users with a category filter and @name", async function (assert) {
    let lookupTerm;
    pretender.get("/u/search/users", (request) => {
      lookupTerm = request.queryParams.term;
      return response({
        users: [{ username: "admin", avatar_template: "/images/avatar.png" }],
      });
    });

    await visit("/search?q=%23bug%20%40admin&search_type=users");

    assert.strictEqual(lookupTerm, "admin", "looks up the named user");
    assert.dom(".fps-user-item").exists({ count: 1 }, "shows the user");
  });

  test("search for users with only a filter", async function (assert) {
    let requests = 0;
    pretender.get("/u/search/users", () => {
      requests++;
      return response({ users: [] });
    });

    await visit("/search?q=l%20r%20t&search_type=users");

    assert.strictEqual(requests, 0, "does not request users without a name");
    assert.dom(".fps-user-item").doesNotExist("shows no users");
    assert.dom(".search-container").includesText("No results found");
  });

  test("hides the previous result count while switching search types", async function (assert) {
    let userRequest;
    pretender.get(
      "/u/search/users",
      (request) => {
        userRequest = request;
        return response({
          users: [{ username: "admin", avatar_template: "/images/avatar.png" }],
        });
      },
      true
    );

    await visit("/search");
    await fillIn(".search-query", "none");
    await click(
      `.search-types__type[data-search-type="${SEARCH_TYPE_CATS_TAGS}"]`
    );
    await click(".search-cta");
    assert
      .dom("#search-result-count")
      .exists("the tag result count is visible");

    const switching = click(
      `.search-types__type[data-search-type="${SEARCH_TYPE_USERS}"]`
    );
    await waitUntil(() => userRequest);
    assert
      .dom("#search-result-count")
      .doesNotExist("the old count is hidden while Users loads");
    pretender.resolve(userRequest);
    await switching;

    assert
      .dom("#search-result-count")
      .includesText("1 result for", "the user result count is visible");
  });

  test("search for categories/tags", async function (assert) {
    await visit("/search");

    await fillIn(".search-query", "none");
    assert.dom(".fps-tag-item").doesNotExist("has no category/tag results");

    await click(".advanced-filters__toggle");
    await click(
      `.search-types__type[data-search-type="${SEARCH_TYPE_CATS_TAGS}"]`
    );
    await click(".search-cta");

    assert.dom(".search-filters").doesNotExist("has no filters");
    assert.dom(".fps-tag-item").exists({ count: 4 }, "has four tag results");

    await click(
      `.search-types__type[data-search-type="${SEARCH_TYPE_DEFAULT}"]`
    );

    assert
      .dom(".search-filters")
      .exists("returning to topic/posts shows filters");
    assert.dom(".fps-tag-item").doesNotExist("has no tag results");
  });

  test("search for categories/tags with a filter", async function (assert) {
    let lookupTerm;
    pretender.get("/tags/filter/search", (request) => {
      lookupTerm = request.queryParams.q;
      return response({
        results: [{ id: 1, name: "monkey", slug: "monkey", count: 1 }],
      });
    });

    await visit("/search?q=%23bug%20monkey&search_type=categories_tags");

    assert.strictEqual(lookupTerm, "monkey", "looks up only the name");
    assert.dom(".fps-tag-item").hasText("monkey", "shows the matching tag");
    assert.dom(".search-container").doesNotIncludeText("No results found");
  });

  test("search for a category with a colon in its name", async function (assert) {
    Site.current().updateCategory({
      id: 107,
      name: "re:invent",
      slug: "reinvent",
    });
    pretender.get("/tags/filter/search", () => response({ results: [] }));

    await visit("/search?q=re%3Ainvent&search_type=categories_tags");

    assert
      .dom(".fps-category-item")
      .includesText("re:invent", "shows the matching category");
    assert
      .dom(".search-container")
      .doesNotIncludeText("No results found", "does not show the empty state");
  });

  test("search for categories/tags with only a filter", async function (assert) {
    let requests = 0;
    pretender.get("/tags/filter/search", () => {
      requests++;
      return response({ results: [] });
    });

    await visit("/search?q=%23bug&search_type=categories_tags");

    assert.strictEqual(requests, 0, "does not request tags without a name");
    assert.dom(".fps-tag-item").doesNotExist("shows no tags");
    assert.dom(".search-container").includesText("No results found");
  });

  for (const [query, expectedId, expectedTerm] of [
    ["#franchise Franchise Board", 103, "Franchise Board"],
    ["#other Franchise Board", 105, "Franchise Board"],
    ["categories:101 Franchise Board", 103, "Franchise Board"],
    ["#franchise-hub:board Franchise", 103, "Franchise"],
    ["#nope Franchise Board", null, "Franchise Board"],
    ["#=franchise Franchise Board", null, "Franchise Board"],
  ]) {
    test(`categories/tags category scope: ${query}`, async function (assert) {
      for (const category of [
        { id: 101, slug: "franchise", name: "Franchise" },
        {
          id: 102,
          slug: "franchise-hub",
          name: "Franchise Hub",
          parent_category_id: 101,
        },
        {
          id: 103,
          slug: "board",
          name: "Franchise Board Discussion",
          parent_category_id: 102,
        },
        { id: 104, slug: "other", name: "Other" },
        {
          id: 105,
          slug: "board",
          name: "Franchise Board Discussion",
          parent_category_id: 104,
        },
        { id: 106, slug: "elite", name: "Elite" },
      ]) {
        Site.current().updateCategory(category);
      }
      let lookupTerm;
      pretender.get("/tags/filter/search", (request) => {
        lookupTerm = request.queryParams.q;
        return response({ results: [] });
      });

      await visit(
        `/search?q=${encodeURIComponent(query)}&search_type=categories_tags`
      );

      assert.strictEqual(
        lookupTerm,
        expectedTerm,
        "tag lookup uses the stripped name"
      );
      if (expectedId) {
        assert
          .dom(".fps-category-item")
          .exists({ count: 1 }, "only one category matches");
        assert
          .dom(`.fps-category-item[href$="/${expectedId}"]`)
          .exists("the matching category belongs to the selected subtree");
      } else {
        assert
          .dom(".fps-category-item")
          .doesNotExist("no category matches the scope");
      }
    });
  }

  test("the field can be cleared without leaving the page", async function (assert) {
    await visit("/search?q=dev");

    assert
      .dom(".search-bar .clear-search")
      .exists("the field offers a way out");

    await click(".search-bar .clear-search");

    assert.dom("input.search-query").hasValue("", "the term is cleared");
    assert.dom("input.search-query").isFocused("with the caret back in it");
    assert
      .dom(".search-bar .clear-search")
      .doesNotExist("and nothing left to clear");
  });

  test("picking a type with an empty field puts the caret in it", async function (assert) {
    await visit("/search");

    await click(`.search-types__type[data-search-type="${SEARCH_TYPE_USERS}"]`);

    assert
      .dom("input.search-query")
      .isFocused("with nothing typed, the type is the start of a search");

    await fillIn(".search-query", "admin");
    await click(
      `.search-types__type[data-search-type="${SEARCH_TYPE_DEFAULT}"]`
    );

    assert
      .dom("input.search-query")
      .isNotFocused(
        "but a term already typed is not interrupted by the choice"
      );
  });

  test("filters expand/collapse as expected", async function (assert) {
    await visit("/search?expanded=true");

    assert
      .dom(".search-advanced-options")
      .isVisible(
        "advanced filters are expanded when url query param is included"
      );

    await fillIn(".search-query", "none");
    await click(".search-cta");

    assert
      .dom(".advanced-filters.--is-expanded")
      .doesNotExist("launching a search collapses advanced filters");

    await visit("/search");

    assert
      .dom(".advanced-filters.--is-expanded")
      .doesNotExist("filters are collapsed when query param is not present");

    await click(".advanced-filters__toggle");
    assert
      .dom(".search-advanced-options")
      .isVisible("clicking on element expands filters");
  });

  test("adds visited class to visited topics", async function (assert) {
    await visit("/search");

    await fillIn(".search-query", "consectetur");
    await click(".search-cta");
    assert.dom(".visited").doesNotExist();

    await fillIn(".search-query", "consectetur visited");
    await click(".search-cta");
    assert.dom(".visited").exists({ count: 1 });
  });

  test("result link click tracking is invoked", async function (assert) {
    await visit("/search");

    await fillIn(".search-query", "consectetur");
    await click(".search-cta");

    await click("a.search-link:first-child");

    assert.strictEqual(currentURL(), "/t/lorem-ipsum-dolor-sit-amet/130");
    assert.true(searchResultClickTracked);
  });

  test("a failed search clears stale results and reports the error", async function (assert) {
    await visit("/search");
    await fillIn(".search-query", "consectetur");
    await click(".search-cta");

    assert.dom(".fps-topic").exists("results are on screen before the failure");

    pretender.get("/search", () =>
      response(500, { errors: ["Search is temporarily unavailable"] })
    );
    await fillIn(".search-query", "consectetur before:2025-01-15");
    await click(".search-cta");

    assert
      .dom(".search-container .warning")
      .hasText(
        "Search is temporarily unavailable",
        "the request error is shown"
      );
    assert
      .dom(".fps-topic")
      .doesNotExist("results from the earlier query are cleared");
    assert
      .dom("#search-result-count")
      .doesNotExist("the heading from the earlier query is cleared");
    assert
      .dom(".no-results-container")
      .doesNotExist("a failed request is not reported as no results");

    pretender.get("/search", () => response(504, "Gateway Timeout"));
    await click(".search-cta");

    assert
      .dom(".search-container .warning")
      .hasText(
        i18n("search.request_failed"),
        "a response without a message gets the generic one"
      );

    await visit("/search");

    assert
      .dom(".search-container .warning")
      .doesNotExist("leaving the failed search clears its error");
  });

  test("the term echoed back by the server does not re-trigger a search", async function (assert) {
    let searches = 0;
    pretender.get("/search", () => {
      searches++;
      const body = cloneJSON(fixturesByUrl["/search.json"]);
      body.grouped_search_result.term = "consectetur @eviltrout";
      return response(body);
    });

    await visit("/search");
    await fillIn(".search-query", "consectetur");
    await click(".search-cta");

    assert.strictEqual(
      searches,
      1,
      "the normalized term is not searched again"
    );
    assert.dom(".fps-topic").exists("results are shown");
  });
});

acceptance("Search - Full Page | concurrent requests", function (needs) {
  needs.user();

  let searches;
  let userSearches;

  needs.hooks.beforeEach(() => {
    searches = [];
    userSearches = [];
    // the user-search cache lives at module scope and outlives the app reset
    resetUserSearchCache();
  });

  // Every response is held until the test releases it with
  // `pretender.resolve`, mimicking a slow connection.
  needs.pretender((server, helper) => {
    server.get(
      "/search",
      (request) => {
        searches.push(request);
        const body = cloneJSON(fixturesByUrl["/search.json"]);
        body.grouped_search_result.term = request.queryParams.q;
        body.grouped_search_result.more_full_page_results = true;
        return helper.response(body);
      },
      true
    );

    server.get(
      "/u/search/users",
      (request) => {
        userSearches.push(request);
        return helper.response({
          users: [
            {
              id: 1,
              username: "battery_hen",
              name: "Battery Hen",
              avatar_template: "/images/avatar.png",
            },
          ],
        });
      },
      true
    );
  });

  // Submits a search through the field while a request is in flight. The
  // settled-dependent helpers (`fillIn`, `triggerKeyEvent`) would deadlock
  // against the held response, so the events are dispatched directly, with
  // the value binding given a chance to reach the controller in between.
  async function submitSearchWhileInFlight(owner, term) {
    const controller = owner.lookup("controller:full-page-search");
    const input = document.querySelector(".search-query");
    input.value = term;
    input.dispatchEvent(new Event("input", { bubbles: true }));
    await waitUntil(() => controller.searchTerm === term, {
      timeout: 2000,
    });
    input.dispatchEvent(
      new KeyboardEvent("keyup", { key: "Enter", keyCode: 13, bubbles: true })
    );
  }

  // Likewise for switching search tabs while a request is in flight.
  async function selectSearchTypeWhileInFlight(owner, searchType) {
    const controller = owner.lookup("controller:full-page-search");
    document
      .querySelector(`.search-types__type[data-search-type="${searchType}"]`)
      .click();
    await waitUntil(() => controller.search_type === searchType, {
      timeout: 2000,
    });
  }

  test("replaces an in-flight search with the one submitted last", async function (assert) {
    await visit("/search");

    await fillIn(".search-query", "consectetur before:2024-06-01");

    // not awaited yet: the held response keeps the app unsettled
    const firstSearch = click(".search-cta");
    await waitUntil(() => searches.length === 1);

    await submitSearchWhileInFlight(
      this.owner,
      "consectetur before:2025-01-15"
    );
    await waitUntil(() => searches.length === 2);

    assert.strictEqual(
      searches[1].queryParams.q,
      "consectetur before:2025-01-15",
      "the newest submission runs without waiting for the one it replaces"
    );
    assert.true(searches[0].aborted, "the replaced request is cancelled");

    pretender.resolve(searches[1]);
    await firstSearch;

    assert.dom(".fps-topic").exists("the newest search paints its results");
    assert
      .dom(".search-query")
      .hasValue(
        "consectetur before:2025-01-15",
        "the search box shows the submitted term"
      );
    assert
      .dom("#search-result-count")
      .includesText(
        "before:2025-01-15",
        "the results heading names the latest filter"
      );
  });

  test("a term change in the URL replaces a page load in flight", async function (assert) {
    await visit("/search");
    await fillIn(".search-query", "consectetur");
    const firstPage = click(".search-cta");
    await waitUntil(() => searches.length === 1);
    pretender.resolve(searches[0]);
    await firstPage;

    this.owner.lookup("controller:full-page-search").loadMore();
    await waitUntil(() => searches.length === 2);

    // what Back does when the previous history entry holds another term
    const navigation = visit("/search?q=lorem");
    await waitUntil(() => searches.length === 3);

    assert.true(searches[1].aborted, "the page load is cancelled");

    pretender.resolve(searches[2]);
    await navigation;

    assert
      .dom(".search-query")
      .hasValue("lorem", "the search box shows the term from the URL");
    assert
      .dom("#search-result-count")
      .includesText("lorem", "the results are for the term from the URL");
  });

  test("a replaced users lookup cannot clear the spinner", async function (assert) {
    await visit("/search");
    await fillIn(".search-query", "consectetur");
    const postsSearch = click(".search-cta");
    await waitUntil(() => searches.length === 1);

    await selectSearchTypeWhileInFlight(this.owner, SEARCH_TYPE_USERS);
    await waitUntil(() => userSearches.length === 1);

    await selectSearchTypeWhileInFlight(this.owner, SEARCH_TYPE_DEFAULT);
    await waitUntil(() => searches.length === 2);

    // the controller cannot abort the Users lookup, so its response arrives
    pretender.resolve(userSearches[0]);
    // a macrotask, not `settled()`: the posts request is still in flight
    await new Promise((resolve) => setTimeout(resolve));

    assert
      .dom(".search-results")
      .doesNotExist("the spinner survives the replaced response");

    pretender.resolve(searches[1]);
    await postsSearch;

    assert
      .dom(".fps-topic")
      .exists("the posts search that replaced it completes normally");
  });

  test("a term restored by Back replaces the in-flight search", async function (assert) {
    await visit("/search");
    await fillIn(".search-query", "consectetur");
    const firstSearch = click(".search-cta");
    await waitUntil(() => searches.length === 1);
    pretender.resolve(searches[0]);
    await firstSearch;

    // the second query answers with a failure, held until released
    pretender.get(
      "/search",
      (request) => {
        searches.push(request);
        if (request.queryParams.q === "lorem ipsum") {
          return [504, { "Content-Type": "text/plain" }, "Gateway Timeout"];
        }
        const body = cloneJSON(fixturesByUrl["/search.json"]);
        body.grouped_search_result.term = request.queryParams.q;
        return [200, { "Content-Type": "application/json" }, body];
      },
      true
    );

    await fillIn(".search-query", "lorem ipsum");
    const secondSearch = click(".search-cta");
    await waitUntil(() => searches.length === 2);

    // Back to the first term while its replacement is still in flight
    const backNavigation = visit("/search?q=consectetur");
    await waitUntil(() => searches.length === 3, { timeout: 2000 });

    assert.true(
      searches[1].aborted,
      "the restored term supersedes the in-flight search"
    );

    pretender.resolve(searches[2]);
    await secondSearch;
    await backNavigation;

    assert
      .dom(".search-query")
      .hasValue("consectetur", "the field shows the restored term");
    assert
      .dom(".fps-topic")
      .exists(
        "the restored term's results are shown, not erased by the failure"
      );
    assert
      .dom(".search-container .warning")
      .doesNotExist("the superseded search's failure is not reported");
  });
});

acceptance("Search - Full Page | new select controls", function (needs) {
  const FILTERS = ".advanced-search-topics-posts .d-select";
  const STATUS = ".advanced-search-topic-status .d-select";
  const POST_TIME = ".advanced-search-posted-date .d-select";
  const SORT = ".sort-by .d-select";
  let searches;

  needs.user();
  needs.settings({ enable_new_select_controls: true });
  needs.hooks.beforeEach(() => (searches = []));
  needs.pretender((server, helper) => {
    server.get("/search", (request) => {
      searches.push(request.queryParams.q);
      return helper.response(cloneJSON(searchFixtures["/search.json"]));
    });
  });

  test("the filters add to and leave the search term", async function (assert) {
    await visit("/search?expanded=true");
    await fillIn(".search-query", "none in:likes");

    assert.dSelect(FILTERS).hasValue(["likes"], "reads the typed filter");
    assert
      .dom(dSelect(FILTERS).combobox())
      .hasAria("labelledby", "search-in-options-label");

    await dSelect(FILTERS).select("title");
    await dSelect(FILTERS).select("images");
    assert.dom(".search-query").hasValue("none in:likes in:title with:images");

    await dSelect(FILTERS).remove("likes");
    assert.dom(".search-query").hasValue("none in:title with:images");
  });

  test("the topic status sets the search term, and any removes it", async function (assert) {
    await visit("/search?expanded=true");
    await fillIn(".search-query", "none status:nonsense");

    assert.dSelect(STATUS).hasLabel(i18n("user.locale.any"));
    assert
      .dom(dSelect(STATUS).combobox())
      .hasAria("labelledby", /\bsearch-status-options-label\b/);

    await fillIn(".search-query", "none");
    await dSelect(STATUS).select("closed");
    assert.dom(".search-query").hasValue("none status:closed");

    await dSelect(STATUS).selectNone();
    assert.dom(".search-query").hasValue("none");
  });

  test("the posted date is before or after the day picked", async function (assert) {
    await visit("/search?expanded=true");
    await fillIn(".search-query", "none");
    await selectDate(".date-picker#search-post-date", "2016-10-05");

    assert.dom(".search-query").hasValue("none before:2016-10-05");
    assert
      .dom(dSelect(POST_TIME).combobox())
      .hasAria("labelledby", /\bsearch-post-time-label\b/);

    await dSelect(POST_TIME).select("after");
    assert.dom(".search-query").hasValue("none after:2016-10-05");
  });

  test("the sort order searches again, and the URL's order is selected", async function (assert) {
    await visit("/search?q=consectetur%20order:likes");

    assert.dSelect(SORT).hasLabel(i18n("search.most_liked"));
    assert
      .dom(dSelect(SORT).combobox())
      .hasAria("labelledby", /\bsearch-sort-by-label\b/);

    await dSelect(SORT).select(1);
    assert.strictEqual(searches.at(-1), "consectetur order:latest");

    await dSelect(SORT).press("Backspace");
    assert
      .dSelect(SORT)
      .hasLabel(i18n("search.latest_post"), "the keyboard can't empty it");
  });
});
