import EmberObject from "@ember/object";
import Pretender from "pretender";
import { TOO_MANY_REQUESTS } from "discourse/lib/ajax-error";
import getURL from "discourse/lib/get-url";
import { cloneJSON } from "discourse/lib/object";
import User from "discourse/models/user";

export function parsePostData(query) {
  if (!query) {
    return {};
  }

  if (query.startsWith("{") || query.startsWith("[")) {
    return JSON.parse(query);
  }

  const result = {};
  query.split("&").forEach(function (part) {
    const item = part.split("=");
    const firstSeg = decodeURIComponent(item[0]);
    const m = /^([^\[]+)\[(.+)\]/.exec(firstSeg);
    const val = decodeURIComponent(item[1]).replace(/\+/g, " ");
    const isArray = firstSeg.endsWith("[]");

    if (m) {
      let key = m[1];
      result[key] = result[key] || {};
      result[key][m[2].replace("][", ".")] = val;
    } else if (isArray) {
      result[firstSeg] ||= [];
      result[firstSeg].push(val);
    } else {
      result[firstSeg] = val;
    }
  });
  return result;
}

export function response(code, obj) {
  if (typeof code === "object") {
    obj = code;
    code = 200;
  }
  return [code, { "Content-Type": "application/json" }, obj];
}

export function success() {
  return response({ success: true });
}

export function OK(resp = {}, headers = {}) {
  return [200, headers, resp];
}

export { TOO_MANY_REQUESTS };

export function middlewareRateLimit(
  retryAfterSeconds = 10,
  errorCode = "user_10_secs_limit"
) {
  const headers = { "Content-Type": "text/plain" };

  if (retryAfterSeconds !== null) {
    headers["Retry-After"] = String(retryAfterSeconds);
    headers["Discourse-Rate-Limit-Error-Code"] = errorCode;
  }

  return [
    TOO_MANY_REQUESTS,
    headers,
    "Slow down, you're making too many requests.\n" +
      `Please retry again in ${retryAfterSeconds} seconds.\n` +
      `Error code: ${errorCode}.\n`,
  ];
}

export function controllerRateLimit(waitSeconds = 10) {
  const headers = {
    "Content-Type": "application/json",
    "Retry-After": String(waitSeconds),
  };

  return [
    TOO_MANY_REQUESTS,
    headers,
    {
      errors: ["You've performed this action too many times."],
      error_type: "rate_limit",
      extras: { wait_seconds: waitSeconds },
    },
  ];
}

const loggedIn = () => !!User.current();
const helpers = { response, success, parsePostData };

export const fixturesByUrl = {};
const fixturesByUrlForHandlers = {};

for (const module of Object.values(
  import.meta.glob("../fixtures/**/*", { eager: true })
)) {
  if (module.default) {
    const obj = module.default;
    Object.keys(obj).forEach((url) => {
      let fixtureUrl = url;
      if (fixtureUrl[0] !== "/") {
        fixtureUrl = "/" + fixtureUrl;
      }
      fixturesByUrl[url] = obj[url];
      fixturesByUrlForHandlers[fixtureUrl] = obj[url];
    });
  }
}

let defaultHandlers;

class DiscoursePretender extends Pretender {
  register(...args) {
    defaultHandlers = undefined;
    args[1] = getURL(args[1]);
    return super.register(...args);
  }
}

const pretender = new DiscoursePretender();

export default pretender;

export function pretenderHelpers() {
  return { parsePostData, response, success };
}

export function applyDefaultHandlers() {
  const prefix = getURL("/latest.json");
  const startedEmpty =
    pretender.handlers.length === 0 &&
    Object.keys(pretender.hosts.registries).length === 0;

  if (startedEmpty && defaultHandlers && defaultHandlers.prefix === prefix) {
    for (const handler of defaultHandlers.handlers) {
      handler.numberOfCalls = 0;
    }
    pretender.handlers = defaultHandlers.handlers;
    pretender.hosts.registries = defaultHandlers.registries;
    return;
  }

  const pretenderModules = import.meta.glob(
    "./**/*-pretender.{js,gjs,ts,gts}",
    {
      eager: true,
    }
  );

  let hasPluginPretenderModules = false;
  Object.keys(requirejs.entries).forEach((entry) => {
    if (/^discourse\/plugins\/.*helpers\/[a-z-]+\-pretender$/.test(entry)) {
      pretenderModules[entry] = requirejs(entry);
      hasPluginPretenderModules = true;
    }
  });

  for (const module of Object.values(pretenderModules)) {
    module.default.call(pretender, helpers);
  }

  for (const [url, data] of Object.entries(fixturesByUrlForHandlers)) {
    pretender.get(url, () => response(data));
  }

  pretender.get("/admin/plugins", () => response({ plugins: [] }));

  pretender.get("/admin/search/all.json", () => {
    return response(cloneJSON(fixturesByUrl["/admin/search/all.json"]));
  });

  // Every staff admin page records a visit and loads History + Favorites.
  pretender.get("/admin/features/registry.json", () =>
    response({
      adminFeatures: { redirects: [], moderatorOverviews: [] },
      adminTabSettings: {},
    })
  );
  pretender.get("/admin/features/history.json", () => response({ visits: [] }));
  pretender.post("/admin/features/history.json", () => response({}));
  pretender.get("/admin/features/favorites.json", () =>
    response({ pages: [] })
  );
  pretender.get("/admin/site_settings.json", () =>
    response({ site_settings: [] })
  );
  // Feature toggles read their settings.
  pretender.get("/admin/config/site_settings.json", () =>
    response({ site_settings: [] })
  );
  // ...and which of those that are off can't be turned on yet.
  pretender.get("/admin/features/setup.json", () =>
    response({ needs_setup: {} })
  );
  // Admin Home lists the latest updates and says whether the site is up to
  // date, as Updates does.
  pretender.get("/admin/whats-new.json", () => response({ new_features: [] }));
  pretender.get("/admin/version_check.json", () =>
    response({
      installed_version: "3.6.0",
      latest_version: "3.6.0",
      missing_versions_count: 0,
      updated_at: new Date().toISOString(),
    })
  );

  pretender.get("/composer_messages", () =>
    response({ composer_messages: [] })
  );

  pretender.get("/latest.json", () => {
    const json = cloneJSON(fixturesByUrl["/latest.json"]);

    if (loggedIn()) {
      // Stuff to let us post
      json.topic_list.can_create_topic = true;
    }

    return response(json);
  });

  pretender.get("/c/bug/1/l/latest.json", () => {
    const json = cloneJSON(fixturesByUrl["/c/bug/1/l/latest.json"]);

    if (loggedIn()) {
      // Stuff to let us post
      json.topic_list.can_create_topic = true;
    }
    return response(json);
  });

  pretender.get("/tags.json", () => {
    return response({
      tags: [
        {
          id: 123,
          name: "eviltrout",
          slug: "eviltrout",
          text: "eviltrout",
          count: 1,
        },
        {
          id: 234,
          name: "planned",
          slug: "planned",
          text: "planned",
          count: 7,
          pm_only: false,
        },
        {
          id: 345,
          name: "private",
          slug: "private",
          text: "private",
          count: 0,
          pm_only: true,
        },
      ],
      extras: {
        tag_groups: [
          {
            id: 2,
            name: "Ford Cars",
            tags: [
              {
                id: 456,
                name: "Escort",
                slug: "escort",
                text: "Escort",
                count: 1,
                pm_only: false,
              },
              {
                id: 457,
                name: "focus",
                slug: "focus",
                text: "focus",
                count: 3,
                pm_only: false,
              },
            ],
          },
          {
            id: 1,
            name: "Honda Cars",
            tags: [
              {
                id: 458,
                name: "civic",
                slug: "civic",
                text: "civic",
                count: 4,
                pm_only: false,
              },
              {
                id: 459,
                name: "accord",
                slug: "accord",
                text: "accord",
                count: 2,
                pm_only: false,
              },
            ],
          },
          {
            id: 1,
            name: "Makes",
            tags: [
              {
                id: 460,
                name: "ford",
                slug: "ford",
                text: "ford",
                count: 5,
                pm_only: false,
              },
              {
                id: 461,
                name: "honda",
                slug: "honda",
                text: "honda",
                count: 6,
                pm_only: false,
              },
            ],
          },
        ],
      },
    });
  });

  pretender.get("/tag/:tag_id/info.json", (request) => {
    return response({
      tag_info: {
        id: parseInt(request.params.tag_id, 10) || request.params.tag_id,
        name: request.params.tag_id,
        slug: request.params.tag_id,
        topic_count: 0,
        staff: false,
        synonyms: [],
        tag_group_names: [],
        category_ids: [],
      },
      categories: [],
    });
  });

  pretender.delete("/bookmarks/:id", () => response({}));

  pretender.get("/tags/filter/search", (request) => {
    const responseBody = {
      results: [
        { id: 1, name: "monkey", slug: "monkey", count: 1 },
        { id: 2, name: "gazelle", slug: "gazelle", count: 2 },
        { id: 3, name: "dog", slug: "dog", count: 3 },
        { id: 4, name: "cat", slug: "cat", count: 4 },
      ],
    };

    if (
      request.queryParams.categoryId === "1" &&
      request.queryParams.q === "" &&
      !request.queryParams.selected_tag_ids?.includes("1")
    ) {
      responseBody["required_tag_group"] = {
        name: "monkey group",
        min_count: 1,
        remaining_count: 1,
      };
    }

    return response(responseBody);
  });

  pretender.get(`/u/:username/emails.json`, (request) => {
    if (request.params.username === "regular2") {
      return response({
        email: "regular2@example.com",
        secondary_emails: [
          "regular2alt1@example.com",
          "regular2alt2@example.com",
        ],
      });
    }
    return response({ email: "eviltrout@example.com" });
  });

  pretender.get("/composer/mentions", () =>
    response({
      users: [],
      user_reasons: {},
      groups: {},
      group_reasons: {},
      max_users_notified_per_group_mention: 100,
    })
  );

  pretender.get("/u/eviltrout.json", () => {
    const json = cloneJSON(fixturesByUrl["/u/eviltrout.json"]);
    json.user.can_edit = loggedIn();
    return response(json);
  });

  pretender.get("/u/eviltrout/summary.json", () => {
    return response({
      user_summary: {
        topic_ids: [1234],
        replies: [{ topic_id: 1234 }],
        links: [{ topic_id: 1234, url: "https://eviltrout.com" }],
        most_replied_to_users: [{ id: 333 }],
        most_liked_by_users: [{ id: 333 }],
        most_liked_users: [{ id: 333 }],
        badges: [{ badge_id: 444 }],
        top_categories: [
          {
            id: 1,
            name: "bug",
            color: "e9dd00",
            text_color: "000000",
            style_type: "square",
            slug: "bug",
            read_restricted: false,
            parent_category_id: null,
            topic_count: 1,
            post_count: 1,
          },
        ],
      },
      badges: [{ id: 444, count: 1 }],
      topics: [{ id: 1234, title: "cool title", slug: "cool-title" }],
    });
  });

  pretender.get("/u/eviltrout/invited.json", () => {
    return response({
      invites: [
        {
          id: 8,
          invite_key: "hMFT8G1oKP",
          link: "http://localhost:3000/invites/hMFT8G1oKP",
          email: "steak@cat.com",
          domain: null,
          emailed: false,
          can_delete_invite: true,
          custom_message: null,
          created_at: "2023-06-01T04:47:13.195Z",
          updated_at: "2023-06-01T04:47:13.195Z",
          expires_at: "2023-08-30T04:47:00.000Z",
          expired: false,
          max_redemptions_allowed: 10,
          topics: [],
          groups: [],
        },
        {
          id: 9,
          invite_key: "hMFT8G1WHA",
          link: "http://localhost:3000/invites/hMFT8G1WHA",
          email: "tomtom@cat.com",
          domain: null,
          emailed: false,
          can_delete_invite: false,
          custom_message: null,
          created_at: "2023-06-01T04:47:13.195Z",
          updated_at: "2023-06-01T04:47:13.195Z",
          expires_at: "2023-08-30T04:47:00.000Z",
          expired: false,
          topics: [],
          groups: [],
        },
        {
          id: 10,
          invite_key: "hMFT8G1oKP",
          link: "http://localhost:3000/invites/hMFT8G1oKP",
          email: null,
          domain: "cat.com",
          redemption_count: 0,
          emailed: false,
          can_delete_invite: true,
          custom_message: null,
          created_at: "2023-06-01T04:47:13.195Z",
          updated_at: "2023-06-01T04:47:13.195Z",
          expires_at: "2023-08-30T04:47:00.000Z",
          expired: false,
          max_redemptions_allowed: 10,
          topics: [
            {
              id: 5,
              title: "Welcome to Discourse! :wave:",
              fancy_title: "Welcome to Discourse! :wave:",
              slug: "welcome-to-discourse",
              posts_count: 1,
            },
          ],
          groups: [
            {
              id: 41,
              automatic: false,
              name: "discourse",
              user_count: 0,
              alias_level: 0,
              visible: true,
              automatic_membership_email_domains: "",
              primary_group: false,
              title: null,
              grant_trust_level: null,
              has_messages: false,
              flair_url: null,
              flair_bg_color: null,
              flair_color: null,
              bio_raw: "",
              bio_cooked: null,
              public_admission: true,
              allow_membership_requests: false,
              full_name: "Awesome Team",
            },
          ],
        },
      ],
      can_see_invite_details: true,
      counts: {
        pending: 0,
        expired: 0,
        redeemed: 0,
        total: 0,
      },
    });
  });

  [
    "/topics/private-messages-all/:username.json",
    "/topics/private-messages/:username.json",
    "/topics/private-messages-warnings/eviltrout.json",
  ].forEach((url) => {
    pretender.get(url, () => {
      return response(fixturesByUrl["/topics/private-messages/eviltrout.json"]);
    });
  });

  pretender.get("/u/:username/private-message-topic-tracking-state", () => {
    return response([]);
  });

  pretender.get("/topics/feature_stats.json", () => {
    return response({
      pinned_in_category_count: 0,
      pinned_globally_count: 0,
      banner_count: 0,
    });
  });

  pretender.put("/t/34/convert-topic/public", () => {
    return response({});
  });

  pretender.put("/t/280/make-banner", () => {
    return response({});
  });

  pretender.put("/t/internationalization-localization/280/status", () => {
    return response({
      success: "OK",
      topic_status_update: null,
    });
  });

  pretender.post("/clicks/track", success);

  pretender.get("/search", (request) => {
    if (
      request.queryParams.q === "consectetur" ||
      request.queryParams.q === "consectetur order:latest" ||
      request.queryParams.q === "consectetur order:likes"
    ) {
      return response(fixturesByUrl["/search.json"]);
    } else if (request.queryParams.q === "consectetur visited") {
      const obj = JSON.parse(JSON.stringify(fixturesByUrl["/search.json"]));
      obj.topics[0].last_read_post_number = 1;
      return response(obj);
    } else if (
      request.queryParams.q === "consectetur in:personal" ||
      request.queryParams.q === "consectetur in:messages"
    ) {
      const obj = JSON.parse(JSON.stringify(fixturesByUrl["/search.json"]));
      obj.topics[0].archetype = "private_message";
      return response(obj);
    } else {
      return response({});
    }
  });

  pretender.put("/u/eviltrout.json", () => response({ user: {} }));

  pretender.get("/t/280.json", () => response(fixturesByUrl["/t/280/1.json"]));
  pretender.get("/t/34.json", () => response(fixturesByUrl["/t/34/1.json"]));
  pretender.get("/t/34/4.json", () => response(fixturesByUrl["/t/34/1.json"]));
  pretender.get("/t/280/:post_number.json", () =>
    response(fixturesByUrl["/t/280/1.json"])
  );
  pretender.get("/t/28830.json", () =>
    response(fixturesByUrl["/t/28830/1.json"])
  );
  pretender.get("/t/9.json", () => response(fixturesByUrl["/t/9/1.json"]));
  pretender.get("/t/12.json", () => response(fixturesByUrl["/t/12/1.json"]));
  pretender.put("/t/1234/re-pin", success);

  pretender.get("/t/2480.json", () =>
    response(fixturesByUrl["/t/2480/1.json"])
  );
  pretender.get("/t/2481.json", () =>
    response(fixturesByUrl["/t/2481/1.json"])
  );

  pretender.get("/t/id_for/:slug", () => {
    return response({
      topic_id: 280,
      slug: "internationalization-localization",
      url: "/t/internationalization-localization/280",
    });
  });

  pretender.delete("/t/:id", success);
  pretender.put("/t/:id/recover", success);
  pretender.put("/t/:id/publish", success);

  pretender.get("/permalink-check.json", () => response({ found: false }));

  pretender.delete("/drafts/:draft_key.json", success);
  pretender.post("/drafts.json", success);

  pretender.post("/form-templates/render.json", () =>
    response({ raw: "This is a rendered form submission." })
  );

  pretender.get("/u/:username/staff-info.json", () => response({}));

  pretender.get("/post_action_users", () => {
    return response({
      post_action_users: [
        {
          id: 1,
          username: "eviltrout",
          avatar_template: "/user_avatar/default/eviltrout/{size}/1.png",
          username_lower: "eviltrout",
        },
      ],
    });
  });

  pretender.get("/posts/:id/replies", () => {
    return response([{ id: 1234, cooked: "wat", username: "somebody" }]);
  });

  pretender.get("/posts/:id/reply-history", () => {
    return response([{ id: 1234, cooked: "wat" }]);
  });

  pretender.get("/categories.json", (request) => {
    const data = cloneJSON(fixturesByUrl["/categories.json"]);

    // replace categories list if parent_category_id filter is present
    if (request.queryParams.parent_category_id) {
      const parentCategoryId = parseInt(
        request.queryParams.parent_category_id,
        10
      );
      data.category_list.categories = fixturesByUrl[
        "site.json"
      ].site.categories.filter(
        (c) => c.parent_category_id === parentCategoryId
      );
    }

    return response(data);
  });

  pretender.get("/categories_and_latest", (request) => {
    const data = cloneJSON(fixturesByUrl["/categories_and_latest.json"]);

    // replace categories list if parent_category_id filter is present
    if (request.queryParams.parent_category_id) {
      const parentCategoryId = parseInt(
        request.queryParams.parent_category_id,
        10
      );
      data.category_list.categories = fixturesByUrl[
        "site.json"
      ].site.categories.filter(
        (c) => c.parent_category_id === parentCategoryId
      );
    }

    return response(data);
  });

  pretender.get("/c/bug/find_by_slug.json", () =>
    response(fixturesByUrl["/c/1/show.json"])
  );

  pretender.get("/c/1-category/find_by_slug.json", () =>
    response(fixturesByUrl["/c/1/show.json"])
  );

  pretender.get("/c/restricted-group/find_by_slug.json", () =>
    response(fixturesByUrl["/c/2481/show.json"])
  );

  pretender.get("/c/:category_id/show.json", (request) => {
    const fixture = fixturesByUrl[request.url];

    if (fixture) {
      return response(fixture);
    }

    const categoryId = parseInt(request.params.category_id, 10);
    const siteCategory = fixturesByUrl["site.json"].site.categories.find(
      (category) => category.id === categoryId
    );

    if (!siteCategory) {
      return response(404, { errors: ["category not found"] });
    }

    const category = cloneJSON(siteCategory);

    category.available_groups ||= ["admins", "everyone", "moderators", "staff"];
    category.group_permissions ||= [
      { permission_type: 1, group_name: "everyone", group_id: 0 },
    ];
    category.custom_fields ||= {};
    category.category_types ||= {
      discussion: {
        id: "discussion",
        name: "Discussion",
        configuration_schema: {},
      },
    };
    category.available_category_types ||= [];

    return response({ category });
  });

  pretender.put("/categories/:category_id", (request) => {
    const category = JSON.parse(request.requestBody);
    category.id = parseInt(request.params.category_id, 10);

    if (category.email_in === "duplicate@example.com") {
      return response(422, { errors: ["duplicate email"] });
    }

    if (category.parent_category_id === 1002) {
      return response(422, {
        errors: ["subcategory nested under another subcategory"],
      });
    }

    // The request sends `permissions` as an object (e.g. {everyone: 1})
    // but the real server never echoes it back. Remove it because the
    // Category model expects `permissions` to be an array (@autoTrackedArray).
    delete category.permissions;

    // The simplified flow sends `category_types` as an array of IDs but the
    // real response is a hash `{type_id: metadata}`; other flows send the
    // hash unchanged.
    if (Array.isArray(category.category_types)) {
      category.category_types = Object.fromEntries(
        category.category_types.map((id) => [
          id,
          { id, name: id, configuration_schema: {} },
        ])
      );
    }

    return response({ category });
  });

  pretender.post("/categories/evaluate_permissions.json", () =>
    response({
      success: "OK",
      current_user_will_lose_access: false,
    })
  );

  pretender.post("/categories", () =>
    response(fixturesByUrl["/c/11/show.json"])
  );

  // Creating a category lands on its (empty) topic list.
  pretender.get("/c/testing/11/l/latest.json", () =>
    response({ users: [], topic_list: { topics: [], per_page: 30 } })
  );

  pretender.get("/categories/types", () =>
    response({
      types: [
        {
          id: "discussion",
          name: "Discussion",
          title: "discussion",
          icon: "comments",
          description: "General discussion",
          configuration_schema: {},
          available: true,
        },
      ],
      counts: {
        discussion: 1,
      },
    })
  );

  pretender.get("/categories/find", () => {
    return response({
      categories: fixturesByUrl["site.json"].site.categories,
    });
  });

  pretender.post("/categories/search", (request) => {
    const data = parsePostData(request.requestBody);
    if (data.include_ancestors) {
      return response({
        categories: fixturesByUrl["site.json"].site.categories,
        ancestors: fixturesByUrl["site.json"].site.categories,
      });
    } else {
      return response({
        categories: fixturesByUrl["site.json"].site.categories,
      });
    }
  });

  pretender.get("/c/testing/find_by_slug.json", () =>
    response(fixturesByUrl["/c/11/show.json"])
  );

  pretender.get("/drafts.json", () => response(fixturesByUrl["/drafts.json"]));

  pretender.get("/drafts/:draft_key.json", (request) =>
    response(fixturesByUrl[request.url] || { draft: null, draft_sequence: 0 })
  );

  pretender.get("/drafts.json", () => response(fixturesByUrl["/drafts.json"]));

  pretender.put("/queued_posts/:queued_post_id", function (request) {
    return response({ queued_post: { id: request.params.queued_post_id } });
  });

  pretender.get("/queued_posts", function () {
    return response({
      queued_posts: [{ id: 1, raw: "queued post text", can_delete_user: true }],
    });
  });

  pretender.post("/session", function (request) {
    const data = parsePostData(request.requestBody);

    if (data.password === "correct") {
      return response({ username: "eviltrout" });
    }

    if (data.password === "not-activated") {
      return response({
        error: "not active",
        reason: "not_activated",
        sent_to_email: "<small>eviltrout@example.com</small>",
        current_email: "<small>current@example.com</small>",
      });
    }

    if (data.password === "not-activated-edit") {
      return response({
        error: "not active",
        reason: "not_activated",
        sent_to_email: "eviltrout@example.com",
        current_email: "current@example.com",
      });
    }

    if (data.password === "need-second-factor") {
      if (data.second_factor_token && data.second_factor_token === "123456") {
        return response({ username: "eviltrout" });
      }

      return response({
        failed: "FAILED",
        ok: false,
        error: "Invalid authentication code. Each code can only be used once.",
        reason: "invalid_second_factor",
        backup_enabled: true,
        security_key_enabled: false,
        totp_enabled: true,
        multiple_second_factor_methods: false,
      });
    }

    if (data.password === "need-security-key") {
      if (data.securityKeyCredential) {
        return response({ username: "eviltrout" });
      }

      return response({
        failed: "FAILED",
        ok: false,
        error:
          "The selected second factor method is not enabled for your account.",
        reason: "not_enabled_second_factor_method",
        backup_enabled: false,
        security_key_enabled: true,
        totp_enabled: false,
        multiple_second_factor_methods: false,
        allowed_credential_ids: ["allowed_credential_ids"],
        challenge: "challenge",
      });
    }

    return response(400, { error: "invalid login" });
  });

  pretender.post("/u/action/send_activation_email", success);
  pretender.put("/u/update-activation-email", success);

  pretender.post("/anonymous-action", success);

  pretender.get("/session/hp.json", function () {
    return response({
      value: "32faff1b1ef1ac3",
      challenge: "61a3de0ccf086fb9604b76e884d75801",
    });
  });

  pretender.get("/session/csrf", function () {
    return response({ csrf: "mgk906YLagHo2gOgM1ddYjAN4hQolBdJCqlY6jYzAYs=" });
  });

  pretender.get("/groups/check-name", () => {
    return response({ available: true });
  });

  pretender.get("/u/check_username", function (request) {
    if (request.queryParams.username === "taken") {
      return response({ available: false, suggestion: "nottaken" });
    }
    return response({ available: true });
  });

  pretender.get("/u/check_email", function () {
    return response({ success: "OK" });
  });

  pretender.post("/u", () => response({ success: true }));

  pretender.get("/login.html", () => [200, {}, "LOGIN PAGE"]);

  pretender.delete("/posts/:post_id", success);
  pretender.put("/posts/:post_id/recover", success);
  pretender.get("/posts/:post_id/expand-embed", success);

  pretender.put("/posts/:post_id", async (request) => {
    const data = parsePostData(request.requestBody);

    if (data.post.raw === "this will 409") {
      return response(409, { errors: ["edit conflict"] });
    }

    data.post.id = request.params.post_id;
    data.post.version = 2;
    return response(200, data.post);
  });

  pretender.get("/t/403.json", () => response(403, {}));
  pretender.get("/t/404.json", () => response(404, "not found"));
  pretender.get("/t/500.json", () => response(502, {}));

  pretender.put("/t/:slug/:id", (request) => {
    const isJSON =
      request.requestHeaders["Content-Type"].includes("application/json");

    const data = isJSON
      ? JSON.parse(request.requestBody)
      : parsePostData(request.requestBody);

    return response(200, {
      basic_topic: {
        id: request.params.id,
        title: data.title,
        fancy_title: data.title,
        slug: request.params.slug,
      },
    });
  });

  pretender.get("/groups", () => {
    return response(200, fixturesByUrl["/groups.json"]);
  });

  pretender.get("/groups.json", () => {
    return response(200, fixturesByUrl["/groups.json?username=eviltrout"]);
  });

  pretender.get("/groups/search.json", () => {
    return response(200, []);
  });

  pretender.get("/topics/groups/discourse.json", () => {
    return response(200, fixturesByUrl["/topics/groups/discourse.json"]);
  });

  pretender.get("/groups/discourse/mentions.json", () => {
    return response(200, fixturesByUrl["/groups/discourse/posts.json"]);
  });

  pretender.get("/groups/discourse/messages.json", () => {
    return response(200, fixturesByUrl["/groups/discourse/posts.json"]);
  });

  pretender.get("/groups/moderators/members.json", () => {
    return response(200, fixturesByUrl["/groups/discourse/members.json"]);
  });

  pretender.get("/t/:topic_id/posts.json", (request) => {
    const postIds = request.queryParams.post_ids;
    const postNumber = parseInt(request.queryParams.post_number, 10);
    let posts;

    if (postIds) {
      posts = postIds.map((p) => ({
        id: parseInt(p, 10),
        post_number: parseInt(p, 10),
      }));
    } else if (postNumber && request.queryParams.asc === "true") {
      posts = [...Array(5).keys()].map((p) => ({
        id: p + postNumber + 1,
        post_number: p + postNumber + 1,
      }));
    } else if (postNumber && request.queryParams.asc === "false") {
      posts = [...Array(5).keys()].map((p) => ({
        id: postNumber - p - 1,
        post_number: postNumber - p - 1,
      }));
    }

    return response(200, { post_stream: { posts } });
  });

  pretender.get("/posts/:post_id/reply-history.json", () => {
    return response(200, [{ id: 2222, post_number: 2222 }]);
  });

  pretender.get("/posts/:post_id/reply-ids.json", () => {
    return response(200, {
      direct_reply_ids: [45],
      all_reply_ids: [45, 100],
    });
  });

  pretender.post("/user_badges", () =>
    response(200, fixturesByUrl["/user_badges"])
  );
  pretender.delete("/user_badges/:badge_id", success);
  pretender.put("/user_badges/:id/toggle_favorite", () =>
    response(200, { user_badge: { is_favorite: true } })
  );

  pretender.post("/posts", function (request) {
    const data = parsePostData(request.requestBody);

    if (data.title === "this title triggers an error") {
      return response(422, { errors: ["That title has already been taken"] });
    }

    if (data.raw === "enqueue this content please") {
      return response(200, {
        success: true,
        action: "enqueued",
        pending_post: {
          id: 1234,
          raw: data.raw,
        },
      });
    }

    if (data.raw === "custom message that is a good length") {
      return response(200, {
        success: true,
        action: "custom",
        message: "This is a custom response",
        route_to: "/faq",
      });
    }

    return response(200, {
      success: true,
      action: "create_post",
      post: {
        id: 12345,
        topic_id: 280,
        topic_slug: "internationalization-localization",
      },
    });
  });

  pretender.post("/topics/timings", () => response(200, {}));

  const siteText = { id: "site.test", value: "Test McTest" };
  const overridden = {
    id: "site.overridden",
    value: "Overridden",
    overridden: true,
  };

  pretender.get("/admin/users/list/active.json", (request) => {
    let store = [
      {
        id: 1,
        username: "eviltrout",
        email: "<small>eviltrout@example.com</small>",
      },
      {
        id: 3,
        username: "discobot",
        email: "<small>discobot_email</small>",
      },
    ];

    if (request.queryParams.filter) {
      store = store.filter((user) =>
        user.username.includes(request.queryParams.filter)
      );
    }

    const showEmails = request.queryParams.show_emails;

    if (showEmails === "false") {
      store = store.map((item) => {
        delete item.email;
        return item;
      });
    }

    const asc = request.queryParams.asc;
    const order = request.queryParams.order;

    if (order) {
      store = store.sort(function (a, b) {
        return a[order] - b[order];
      });
    }

    if (asc) {
      store = store.reverse();
    }

    return response(200, store);
  });

  pretender.get("/admin/users/list/new.json", () => {
    return response(200, [
      {
        id: 2,
        username: "sam",
        email: "<small>sam@example.com</small>",
      },
    ]);
  });

  pretender.get("/admin/customize/site_texts", (request) => {
    if (request.queryParams.overridden) {
      return response(200, {
        site_texts: [overridden],
        extras: { locale: "en" },
      });
    } else {
      return response(200, {
        site_texts: [siteText, overridden],
        extras: { locale: "en" },
      });
    }
  });

  pretender.get("/admin/customize/site_texts/:key", () =>
    response(200, { site_text: siteText })
  );
  pretender.delete("/admin/customize/site_texts/:key", () =>
    response(200, { site_text: siteText })
  );

  pretender.put("/admin/customize/site_texts/:key", (request) => {
    const result = parsePostData(request.requestBody);
    result.id = request.params.key;
    result.can_revert = true;
    return response(200, { site_text: result });
  });

  pretender.get("/admin/themes", () => {
    return response(200, {
      themes: [
        {
          id: 1,
          name: "Graceful Renamed",
          remote_theme: {
            remote_url: "https://github.com/discourse/graceful.git",
          },
        },
      ],
      extras: {},
    });
  });

  pretender.get("/admin/config/customize/popular-themes.json", () => {
    return response(200, {
      popular_themes: [
        {
          id: "graceful",
          name: "Graceful",
          description: "A light and graceful theme for Discourse.",
          remote_url: "https://github.com/discourse/graceful",
          screenshot_url: "/images/graceful-light.png",
          meta_url: "https://meta.discourse.org/t/graceful-theme/93040",
          component: false,
        },
        {
          id: "mint",
          name: "Mint",
          description: "A minty colored theme.",
          remote_url: "https://github.com/discourse/discourse-mint-theme",
          screenshot_url: "/images/mint-light.png",
          meta_url: "https://meta.discourse.org/t/mint-theme/202822",
          component: false,
        },
        {
          id: "brand_header",
          name: "Brand Header",
          description: "Add an extra top header.",
          remote_url: "https://github.com/discourse/discourse-brand-header",
          component: true,
        },
      ],
    });
  });

  pretender.post("/admin/themes/generate_key_pair", () => {
    return response(200, {
      private_key: "privateKey",
      public_key: "publicKey",
    });
  });

  pretender.get("/tag_groups", () => response(200, { tag_groups: [] }));

  pretender.get("/admin/users/1.json", () => {
    return response(200, {
      id: 1,
      username: "eviltrout",
      email: "eviltrout@example.com",
      admin: true,
      post_edits_count: 6,
    });
  });

  pretender.get("/admin/users/2.json", () => {
    return response(200, {
      id: 2,
      username: "sam",
      admin: true,
    });
  });

  pretender.get("/admin/users/3.json", () => {
    return response(200, {
      id: 3,
      username: "markvanlan",
      email: "markvanlan@example.com",
      secondary_emails: ["markvanlan1@example.com", "markvanlan2@example.com"],
    });
  });

  pretender.get("/admin/users/1234.json", () => {
    return response(200, {
      id: 1234,
      username: "regular",
    });
  });

  pretender.get("/admin/users/1235.json", () => {
    return response(200, {
      id: 1235,
      username: "regular2",
    });
  });

  pretender.delete("/admin/users/:user_id.json", () =>
    response(200, { deleted: true })
  );
  pretender.post("/admin/badges", success);
  pretender.delete("/admin/badges/:id", success);

  pretender.get("/admin/logs/staff_action_logs.json", () => {
    return response(200, {
      staff_action_logs: [],
      extras: { user_history_actions: [] },
    });
  });

  pretender.post("/admin/dashboard/problems.json", () => {
    return response(200, fixturesByUrl["/admin/dashboard/problems.json"]);
  });

  pretender.get("/admin/customize/watched_words", () => {
    return response(200, fixturesByUrl["/admin/customize/watched_words.json"]);
  });
  pretender.delete("/admin/customize/watched_words/:id.json", success);

  pretender.post("/admin/customize/watched_words.json", (request) => {
    const requestData = parsePostData(request.requestBody);

    const result = cloneJSON(
      fixturesByUrl["/admin/customize/watched_words.json"]
    );
    result.words = [];

    const words = requestData.words || requestData["words[]"];
    words.forEach((word, index) => {
      result.words[index] = EmberObject.create({
        id: new Date().getTime(),
        word,
        action: requestData.action_key,
        replacement: requestData.replacement,
        case_sensitive: requestData.case_sensitive === "true",
      });
    });

    return response(200, result);
  });

  pretender.get("/admin/logs/search_logs.json", () => {
    return response(200, [
      { term: "foobar", searches: 35, click_through: 6, unique: 16 },
    ]);
  });

  pretender.get("/admin/logs/search_logs/term.json", () => {
    return response(200, {
      term: {
        type: "search_log_term",
        title: "Search Count",
        term: "ruby",
        data: [{ x: "2017-07-20", y: 2 }],
      },
    });
  });

  pretender.post("/uploads/lookup-metadata", () => {
    return response(200, {
      imageFilename: "somefile.png",
      imageFilesize: "10 KB",
      imageWidth: "1",
      imageHeight: "1",
    });
  });

  pretender.get("/color-scheme-stylesheet/2/1.json", () => {
    return response(200, {
      color_scheme_id: 2,
      new_href: "/stylesheets/color_definitions_scheme_name_2_hash.css",
    });
  });

  pretender.get("/inline-onebox", (request) => {
    if (
      request.queryParams.urls.includes("http://www.example.com/has-title.html")
    ) {
      return [
        200,
        { "Content-Type": "application/html" },
        '{"inline-oneboxes":[{"url":"http://www.example.com/has-title.html","title":"This is a great title"}]}',
      ];
    }
  });

  pretender.get("/onebox", (request) => {
    if (
      request.queryParams.url === "http://www.example.com/has-title.html" ||
      request.queryParams.url ===
        "http://www.example.com/has-title-and-a-url-that-is-more-than-80-characters-because-thats-good-for-seo-i-guess.html"
    ) {
      return [
        200,
        { "Content-Type": "application/html" },
        '<aside class="onebox"><article class="onebox-body"><h3><a href="http://www.example.com/article.html">An interesting article</a></h3></article></aside>',
      ];
    }

    if (request.queryParams.url === "http://www.example.com/no-title.html") {
      return [
        200,
        { "Content-Type": "application/html" },
        '<aside class="onebox"><article class="onebox-body"><p>No title</p></article></aside>',
      ];
    }

    if (
      request.queryParams.url === "https://www.youtube.com/watch?v=dQw4w9WgXcQ"
    ) {
      return [
        200,
        { "Content-Type": "application/html" },
        '<img src="https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg" width="480" height="360" title="Rick Astley - Never Gonna Give You Up (Video)">',
      ];
    }

    if (request.queryParams.url.includes("/internal-page.html")) {
      return [
        200,
        { "Content-Type": "application/html" },
        '<aside class="onebox"><article class="onebox-body"><h3><a href="/internal-page.html">Internal Page 4 U</a></h3></article></aside>',
      ];
    }
    if (request.queryParams.url === "http://somegoodurl.com/") {
      return [
        200,
        { "Content-Type": "application/html" },
        `
    <aside class="onebox allowlistedgeneric">
      <header class="source">
          <a href="http://test.com/somepage" target="_blank">test.com</a>
      </header>
      <article class="onebox-body">
      <div class="aspect-image" style="--aspect-ratio:690/362;"><img src="" class="thumbnail"></div>
      <h3><a href="http://test.com/somepage" target="_blank">Test Page</a></h3>
      <p>Yet another collaboration tool</p>
      </article>
      <div class="onebox-metadata"></div>
      <div style="clear: both"></div>
    </aside>
  `,
      ];
    }

    if (
      request.queryParams.url ===
      "https://twitter.com/discourse/status/1357664660724482048"
    ) {
      return [
        200,
        { "Content-Type": "application/html" },
        `
        <aside class="onebox twitterstatus">
          <header class="source">
              <a href="https://twitter.com/discourse/status/1357664660724482048" target="_blank" rel="nofollow ugc noopener">twitter.com</a>
          </header>
          <article class="onebox-body">
            <img src="https://pbs.twimg.com/media/EtdhY-ZXYAAKyvo.jpg:large" class="thumbnail onebox-avatar">
        <h4><a href="https://twitter.com/discourse/status/1357664660724482048" target="_blank" rel="nofollow ugc noopener">Discourse (discourse)</a></h4>
        <div class="tweet"> Too busy to keep up with release notes? https://t.co/FQtGI5VrMl</div>
        <div class="date">
          <a href="https://twitter.com/discourse/status/1357664660724482048" target="_blank" rel="nofollow ugc noopener">4:17 AM - 5 Feb 2021</a>
            <span class="like">8</span>
            <span class="retweet">1</span>
        </div>
          </article>
          <div class="onebox-metadata"></div>
          <div style="clear: both"></div>
        </aside>
        `,
      ];
    }

    return [404, { "Content-Type": "application/html" }, ""];
  });

  pretender.get("edit-directory-columns.json", () => {
    return response(200, {
      directory_columns: [
        {
          id: 1,
          name: "likes_received",
          type: "automatic",
          enabled: true,
          automatic_position: 1,
          position: 1,
          icon: "heart",
          user_field: null,
        },
        {
          id: 2,
          name: "likes_given",
          type: "automatic",
          enabled: true,
          automatic_position: 2,
          position: 2,
          icon: "heart",
          user_field: null,
        },
        {
          id: 3,
          name: "topic_count",
          type: "automatic",
          enabled: true,
          automatic_position: 3,
          position: 3,
          icon: null,
          user_field: null,
        },
        {
          id: 4,
          name: "post_count",
          type: "automatic",
          enabled: true,
          automatic_position: 4,
          position: 4,
          icon: null,
          user_field: null,
        },
        {
          id: 5,
          name: "topics_entered",
          type: "automatic",
          enabled: true,
          automatic_position: 5,
          position: 5,
          icon: null,
          user_field: null,
        },
        {
          id: 6,
          name: "posts_read",
          type: "automatic",
          enabled: true,
          automatic_position: 6,
          position: 6,
          icon: null,
          user_field: null,
        },
        {
          id: 7,
          name: "days_visited",
          type: "automatic",
          enabled: true,
          automatic_position: 7,
          position: 7,
          icon: null,
          user_field: null,
        },
        {
          id: 9,
          name: "an_extra_field",
          type: "plugin",
          enabled: false,
          automatic_position: null,
          position: 8,
          icon: null,
          user_field: null,
        },
        {
          id: 10,
          name: null,
          type: "user_field",
          enabled: false,
          automatic_position: null,
          position: 9,
          icon: null,
          user_field: {
            id: 3,
            name: "Favorite Color",
            description: "User's favorite color",
            field_type: "text",
            editable: false,
            required: false,
            show_on_profile: false,
            show_on_user_card: true,
            searchable: true,
            position: 2,
          },
        },
      ],
    });
  });

  pretender.get("/directory-columns.json", () => {
    return response(200, {
      directory_columns: [
        {
          id: 1,
          name: "likes_received",
          type: "automatic",
          position: 1,
          icon: "heart",
          user_field: null,
        },
        {
          id: 2,
          name: "likes_given",
          type: "automatic",
          position: 2,
          icon: "heart",
          user_field: null,
        },
        {
          id: 3,
          name: "topic_count",
          type: "automatic",
          position: 3,
          icon: null,
          user_field: null,
        },
        {
          id: 4,
          name: "post_count",
          type: "automatic",
          position: 4,
          icon: null,
          user_field: null,
        },
        {
          id: 5,
          name: "topics_entered",
          type: "automatic",
          position: 5,
          icon: null,
          user_field: null,
        },
        {
          id: 6,
          name: "posts_read",
          type: "automatic",
          position: 6,
          icon: null,
          user_field: null,
        },
        {
          id: 7,
          name: "days_visited",
          type: "automatic",
          position: 7,
          icon: null,
          user_field: null,
        },
        {
          id: 9,
          name: "Favorite Color",
          type: "user_field",
          position: 8,
          icon: null,
          user_field_id: 3,
        },
      ],
    });
  });

  pretender.get("/tag_groups/filter/search", () =>
    response(fixturesByUrl["/tag_groups/filter/search"])
  );

  pretender.get("/c/:id/visible_groups.json", () => response({ groups: [] }));

  pretender.get("/session/passkey/challenge.json", () =>
    response({ challenge: "123" })
  );

  pretender.get("/export_csv/latest_user_archive/:id.json", () =>
    response(null)
  );

  if (startedEmpty && !hasPluginPretenderModules) {
    defaultHandlers = {
      prefix,
      handlers: pretender.handlers,
      registries: pretender.hosts.registries,
    };
  }
}

export function resetPretender() {
  // A response still pending here, e.g. to a request sent while the app was torn down,
  // would land in the next test, possibly before its app has booted
  for (const { request } of pretender.requestReferences) {
    // Stops pretender's progress polling without dispatching events
    request.aborted = true;
  }
  pretender.requestReferences = [];
  pretender.handlers = [];
  pretender.handledRequests = [];
  pretender.unhandledRequests = [];
  pretender.passthroughRequests = [];
  pretender.hosts.registries = {};
}
