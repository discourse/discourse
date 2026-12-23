import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { registerModelTransformer } from "discourse/lib/model-transformers";
import PreloadStore from "discourse/lib/preload-store";
import TopicFromParams, {
  nestedQueryString,
} from "discourse/routes/topic/from-params";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Unit | Route | topic.from-params", function (hooks) {
  setupTest(hooks);

  test("opts out of the global route scroll manager", function (assert) {
    assert.deepEqual(TopicFromParams.prototype.buildRouteInfoMetadata(), {
      scrollOnTransition: false,
    });
  });

  test("encodes nested JSON query params", function (assert) {
    const query = nestedQueryString({
      sort: "new&track_visit=false",
      track_visit: true,
      context: "0&sort=old",
      skipped: null,
    });
    const parsed = new URLSearchParams(query);

    assert.strictEqual(parsed.get("sort"), "new&track_visit=false");
    assert.strictEqual(parsed.get("track_visit"), "true");
    assert.strictEqual(parsed.get("context"), "0&sort=old");
    assert.false(parsed.has("skipped"));
    assert.false(parsed.has("bad"), "does not allow query injection");
  });

  test("saves current nested topic before swapping topics", function (assert) {
    const route = this.owner.lookup("route:topic.from-params");
    const article = document.createElement("article");
    article.dataset.postNumber = "3";
    const wrapper = document.createElement("div");
    wrapper.className = "nested-post";
    wrapper.appendChild(article);
    document.body.appendChild(wrapper);

    let screenTrackStopped = 0;
    let screenTrackStarted = 0;

    Object.defineProperty(route, "appEvents", {
      value: { trigger() {} },
    });
    Object.defineProperty(route, "screenTrack", {
      value: {
        start() {
          screenTrackStarted += 1;
        },
        stop() {
          screenTrackStopped += 1;
        },
      },
    });

    const nestedController = {
      topic: { id: 1 },
      unsubscribeCount: 0,
      savedAnchor: null,
      saveToCache(anchor) {
        this.savedAnchor = anchor;
      },
      setProperties(properties) {
        Object.assign(this, properties);
      },
      subscribe() {},
      unsubscribe() {
        this.unsubscribeCount += 1;
      },
    };
    const topicController = {
      selectedPostIds: [1],
      set(key, value) {
        this[key] = value;
      },
      setProperties(properties) {
        Object.assign(this, properties);
      },
      subscribe() {},
    };
    const nextTopic = {
      id: 2,
      details: { set() {} },
      draft: null,
      highest_post_number: 3,
      last_read_post_number: 1,
      postStream: null,
    };

    route.controllerFor = (name) => {
      if (name === "nested") {
        return nestedController;
      }

      return topicController;
    };

    try {
      route.setupController(
        null,
        {
          _nested: {
            topic: nextTopic,
            contextMode: true,
            sort: "top",
          },
        },
        { data: {} }
      );

      assert.strictEqual(
        nestedController.savedAnchor.postNumber,
        3,
        "saves the previous nested topic cache with the current scroll anchor"
      );
      assert.strictEqual(
        nestedController.unsubscribeCount,
        1,
        "unsubscribes the previous nested topic once"
      );
      assert.strictEqual(
        screenTrackStopped,
        1,
        "stops screen tracking for the previous nested topic"
      );
      assert.strictEqual(
        nestedController.topic,
        nextTopic,
        "sets up the new nested topic"
      );
      assert.strictEqual(
        screenTrackStarted,
        1,
        "starts tracking the new topic"
      );
    } finally {
      wrapper.remove();
    }
  });

  test("hydrates nested root response directly from /t/:id.json in a single request", async function (assert) {
    const siteSettings = this.owner.lookup("service:site-settings");
    siteSettings.nested_replies_enabled = true;

    const store = this.owner.lookup("service:store");
    const route = this.owner.lookup("route:topic.from-params");
    const stubTopic = store.createRecord("topic", {
      id: "501",
      slug: "single-req-nested",
    });
    route.modelFor = () => stubTopic;

    registerModelTransformer("topic", async ([topic]) => {
      topic.fancy_title = `Transformed ${topic.title}`;
    });

    const requests = [];
    pretender.get("/t/501.json", (request) => {
      requests.push({ url: request.url, queryParams: request.queryParams });
      return response({
        topic: {
          id: 501,
          slug: "single-req-nested",
          title: "Single request nested",
          is_nested_view: true,
          details: { notification_level: 1 },
        },
        op_post: { id: 5011, post_number: 1, cooked: "<p>OP</p>" },
        roots: [
          { id: 5012, post_number: 2, cooked: "<p>Root</p>", children: [] },
        ],
        page: 0,
        has_more_roots: false,
        sort: "new",
        effective_sort: "new",
        message_bus_last_id: 1,
      });
    });

    let nestedEndpointCalled = false;
    pretender.get("/n/single-req-nested/501.json", () => {
      nestedEndpointCalled = true;
      return response({});
    });

    const result = await route.model(
      { slug: "single-req-nested" },
      { to: { queryParams: { sort: "new" } } }
    );

    assert.strictEqual(requests.length, 1, "issues only one request");
    assert.strictEqual(
      requests[0].queryParams.nested_view,
      "true",
      "opts into nested_view on /t/:id.json"
    );
    assert.strictEqual(requests[0].queryParams.sort, "new", "forwards sort");
    assert.false(nestedEndpointCalled, "does not make a second request to /n/");
    assert.strictEqual(result._nested.topic.id, 501);
    assert.strictEqual(
      result._nested.topic.fancy_title,
      "Transformed Single request nested"
    );
    assert.strictEqual(result._nested.rootNodes.length, 1);
    assert.true(result._nested.topic.details.loaded);
  });

  test("opens the roots view for /last on a known nested topic", async function (assert) {
    const route = this.owner.lookup("route:topic.from-params");
    const topic = { id: 505, slug: "known-nested", is_nested_view: true };
    route.modelFor = () => topic;

    pretender.get("/n/known-nested/505.json", () =>
      response({ topic, roots: [], sort: "top" })
    );

    const result = await route.model({ nearPost: "last" });

    assert.false(result._nested?.contextMode);
    assert.strictEqual(result._nested?.topic.id, topic.id);
  });

  test("hydrates nested context response directly from /t/:id/:nearPost.json in a single request", async function (assert) {
    const siteSettings = this.owner.lookup("service:site-settings");
    siteSettings.nested_replies_enabled = true;

    const store = this.owner.lookup("service:store");
    const route = this.owner.lookup("route:topic.from-params");
    const stubTopic = store.createRecord("topic", {
      id: "502",
      slug: "single-req-context",
    });
    route.modelFor = () => stubTopic;

    const requests = [];
    pretender.get("/t/502/15.json", (request) => {
      requests.push({ url: request.url, queryParams: request.queryParams });
      return response({
        topic: {
          id: 502,
          slug: "single-req-context",
          title: "Single request context",
          is_nested_view: true,
        },
        op_post: { id: 5021, post_number: 1, cooked: "<p>OP</p>" },
        ancestor_chain: [],
        ancestors_truncated: false,
        target_post: {
          id: 5022,
          post_number: 15,
          cooked: "<p>Target</p>",
          children: [],
        },
        effective_sort: "old",
        message_bus_last_id: 2,
      });
    });

    const result = await route.model(
      { slug: "single-req-context", nearPost: "15" },
      { to: { queryParams: { sort: "old", context: "0" } } }
    );

    assert.strictEqual(requests.length, 1);
    assert.strictEqual(requests[0].queryParams.nested_view, "true");
    assert.strictEqual(requests[0].queryParams.sort, "old");
    assert.strictEqual(requests[0].queryParams.context, "0");
    assert.true(result._nested.contextMode);
    assert.strictEqual(result._nested.targetPostNumber, 15);
  });

  test("a flat preference discards a nested preload and requests the flat stream", async function (assert) {
    this.owner.lookup("service:site-settings").nested_replies_enabled = true;
    const route = this.owner.lookup("route:topic.from-params");
    const storage = this.owner.lookup("service:key-value-store");
    const topic = this.owner.lookup("service:store").createRecord("topic", {
      id: "506",
      slug: "flat-preferred",
      is_nested_view: true,
    });
    route.modelFor = () => topic;
    storage.set({ key: "prefer_flat_replies", value: "true" });
    PreloadStore.store("nested_topic_506", { topic: { id: 506 }, roots: [] });
    pretender.get("/t/506.json", (request) => {
      assert.strictEqual(request.queryParams.nested_view, undefined);
      return response({
        id: 506,
        is_nested_view: true,
        details: {},
        post_stream: {
          posts: [{ id: 5061, post_number: 1, cooked: "<p>OP</p>" }],
          stream: [5061],
        },
        timeline_lookup: [[1, 0]],
      });
    });

    try {
      const result = await route.model({});
      assert.strictEqual(result._nested, undefined);
      assert.false(PreloadStore.has("nested_topic_506"));
      assert.strictEqual(topic.postStream.posts[0].id, 5061);
    } finally {
      storage.remove("prefer_flat_replies");
      PreloadStore.remove("nested_topic_506");
    }
  });

  test("consumes preloaded nested_topic_ without any network requests", async function (assert) {
    const siteSettings = this.owner.lookup("service:site-settings");
    siteSettings.nested_replies_enabled = true;

    const store = this.owner.lookup("service:store");
    const route = this.owner.lookup("route:topic.from-params");
    const stubTopic = store.createRecord("topic", {
      id: "503",
      slug: "preloaded-nested",
    });
    route.modelFor = () => stubTopic;

    PreloadStore.store("nested_topic_503", {
      topic: {
        id: 503,
        slug: "preloaded-nested",
        title: "Preloaded nested",
        is_nested_view: true,
      },
      op_post: { id: 5031, post_number: 1, cooked: "<p>OP</p>" },
      roots: [
        { id: 5032, post_number: 2, cooked: "<p>Root</p>", children: [] },
      ],
      page: 0,
      has_more_roots: false,
      sort: "top",
      effective_sort: "top",
      message_bus_last_id: 3,
    });

    let anyRequestMade = false;
    pretender.get("/t/503.json", () => {
      anyRequestMade = true;
      return response({});
    });
    pretender.get("/n/preloaded-nested/503.json", () => {
      anyRequestMade = true;
      return response({});
    });

    const result = await route.model(
      { slug: "preloaded-nested" },
      { to: { queryParams: {} } }
    );

    assert.false(anyRequestMade, "makes zero network requests on preload hit");
    assert.strictEqual(result._nested.topic.id, 503);
    assert.strictEqual(result._nested.rootNodes.length, 1);
  });

  test("falls back to /n/ if /t/:id.json returns a legacy flat payload with is_nested_view", async function (assert) {
    const siteSettings = this.owner.lookup("service:site-settings");
    siteSettings.nested_replies_enabled = true;

    const store = this.owner.lookup("service:store");
    const route = this.owner.lookup("route:topic.from-params");
    const stubTopic = store.createRecord("topic", {
      id: "504",
      slug: "legacy-fallback",
    });
    route.modelFor = () => stubTopic;

    pretender.get("/t/504.json", () =>
      response({
        id: 504,
        slug: "legacy-fallback",
        title: "Legacy fallback",
        is_nested_view: true,
        details: { notification_level: 1 },
        post_stream: {
          posts: [{ id: 5041, post_number: 1, cooked: "<p>OP</p>" }],
          stream: [5041],
        },
        timeline_lookup: [[1, 0]],
      })
    );

    let nestedCalls = 0;
    pretender.get("/n/legacy-fallback/504.json", () => {
      nestedCalls += 1;
      return response({
        topic: { id: 504, slug: "legacy-fallback", is_nested_view: true },
        op_post: { id: 5041, post_number: 1, cooked: "<p>OP</p>" },
        roots: [],
        page: 0,
        has_more_roots: false,
        sort: "top",
        message_bus_last_id: 4,
      });
    });

    const result = await route.model(
      { slug: "legacy-fallback" },
      { to: { queryParams: {} } }
    );

    assert.strictEqual(nestedCalls, 1, "falls back to /n/ for legacy payload");
    assert.strictEqual(result._nested.topic.id, 504);
  });
});
