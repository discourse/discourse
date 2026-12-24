import Service from "@ember/service";
import {
  clearRender,
  click,
  findAll,
  render,
  settled,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DiscourseURL from "discourse/lib/url";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import stubIntersectionObserver from "discourse/tests/helpers/stub-intersection-observer";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import {
  disableLoadMoreObserver,
  enableLoadMoreObserver,
} from "discourse/ui-kit/d-load-more";
import { i18n } from "discourse-i18n";
import AiLogs from "discourse/plugins/discourse-ai/discourse/components/ai-logs";
import {
  NEW_LOGS_POLL_BACKOFF_STEP_MS,
  NEW_LOGS_POLL_INTERVAL_MS,
} from "discourse/plugins/discourse-ai/discourse/lib/ai-logs-poll-interval";

const LOG = {
  id: 1,
  created_at: "2026-01-05T10:00:00Z",
  response_status: 200,
  duration_msecs: 1_400,
  feature_name: "summarize",
  model_name: "Test model",
  username: "user1",
  avatar_template: "/letter_avatar_proxy/v4/letter/u/13edae/{size}.png",
  request_tokens: 120,
  response_tokens: 30,
  has_retries: false,
};

class RouterStub extends Service {
  currentRouteName = "adminPlugins.show.discourseAiLogs";
  transitions = [];

  async transitionTo(_name, { queryParams } = {}) {
    this.transitions.push(queryParams);
  }

  on() {}
  off() {}
}

let pendingNewLogs;

function respondSlowly() {
  pretender.get(
    "/admin/plugins/discourse-ai/ai-logs.json",
    () =>
      new Promise((resolve) =>
        setTimeout(
          () => resolve(response({ logs: [LOG], meta: { has_more: false } })),
          50
        )
      )
  );
}
let timerDelays;
let setTimeoutStub;

module("Integration | Component | ai-logs new-log banner", function (hooks) {
  setupRenderingTest(hooks);

  hooks.afterEach(function () {
    setTimeoutStub?.restore();
    setTimeoutStub = undefined;
  });

  hooks.beforeEach(function () {
    pendingNewLogs = 0;

    this.owner.unregister("service:router");
    this.owner.register("service:router", RouterStub);
    this.owner.unregister("service:modal");
    this.owner.register(
      "service:modal",
      class extends Service {
        show() {}
        close() {}
      }
    );
    this.owner.unregister("service:toasts");
    this.owner.register(
      "service:toasts",
      class extends Service {
        success() {}
      }
    );

    pretender.get("/admin/plugins/discourse-ai/ai-logs/new.json", () =>
      response({ new_logs_count: pendingNewLogs })
    );
    pretender.get("/admin/plugins/discourse-ai/ai-logs.json", () =>
      response({ logs: [LOG], meta: { has_more: false } })
    );

    this.model = {
      logs: [LOG],
      meta: { has_more: false },
      models: [],
      features: [],
    };
    this.queryParams = {};
  });

  test("surfaces new logs in a banner and loads them on click", async function (assert) {
    Object.defineProperty(document, "visibilityState", {
      value: "visible",
      configurable: true,
    });
    await render(
      <template>
        <AiLogs @model={{this.model}} @queryParams={{this.queryParams}} />
      </template>
    );

    assert.dom(".ai-logs .show-more").doesNotExist("no banner before polling");

    pendingNewLogs = 2;
    document.dispatchEvent(new Event("visibilitychange"));
    await settled();

    assert
      .dom(".ai-logs .show-more a.alert-info.clickable")
      .hasText("See 2 new logs", "banner offers to load incoming logs");

    await click(".ai-logs .show-more a");

    assert
      .dom(".ai-logs .show-more")
      .doesNotExist("banner clears once the list reloads");
    assert
      .dom(".ai-logs__row")
      .exists({ count: 1 }, "the reloaded list is rendered");
  });

  test("singularises the count and hides when nothing new remains", async function (assert) {
    Object.defineProperty(document, "visibilityState", {
      value: "visible",
      configurable: true,
    });
    await render(
      <template>
        <AiLogs @model={{this.model}} @queryParams={{this.queryParams}} />
      </template>
    );

    pendingNewLogs = 1;
    document.dispatchEvent(new Event("visibilitychange"));
    await settled();
    assert
      .dom(".ai-logs .show-more a")
      .hasText("See 1 new log", "the count is singularised");

    pendingNewLogs = 0;
    document.dispatchEvent(new Event("visibilitychange"));
    await settled();
    assert
      .dom(".ai-logs .show-more")
      .doesNotExist("banner hides once the poll reports nothing new");
  });

  test("backs off after quiet polls and snaps back when logs arrive", async function (assert) {
    const originalSetTimeout = window.setTimeout.bind(window);
    timerDelays = [];
    setTimeoutStub = sinon.stub(window, "setTimeout").callsFake((fn, delay) => {
      timerDelays.push(delay);
      return originalSetTimeout(fn, delay);
    });

    Object.defineProperty(document, "visibilityState", {
      value: "visible",
      configurable: true,
    });
    await render(
      <template>
        <AiLogs @model={{this.model}} @queryParams={{this.queryParams}} />
      </template>
    );

    timerDelays.length = 0;

    pendingNewLogs = 0;
    document.dispatchEvent(new Event("visibilitychange"));
    await settled();
    // quiet poll backs off one step
    assert.strictEqual(
      timerDelays.at(-1),
      NEW_LOGS_POLL_INTERVAL_MS + NEW_LOGS_POLL_BACKOFF_STEP_MS,
      "first quiet poll lengthens the interval"
    );

    pendingNewLogs = 0;
    document.dispatchEvent(new Event("visibilitychange"));
    await settled();
    assert.strictEqual(
      timerDelays.at(-1),
      NEW_LOGS_POLL_INTERVAL_MS + 2 * NEW_LOGS_POLL_BACKOFF_STEP_MS,
      "a second quiet poll backs off further"
    );

    pendingNewLogs = 2;
    document.dispatchEvent(new Event("visibilitychange"));
    await settled();
    assert.strictEqual(
      timerDelays.at(-1),
      NEW_LOGS_POLL_INTERVAL_MS,
      "finding new logs snaps the interval back to the base"
    );
  });
  test("keeps the active filters on an ID-prefixed search", async function (assert) {
    Object.defineProperty(document, "visibilityState", {
      value: "visible",
      configurable: true,
    });
    let pollQuery;
    pretender.get("/admin/plugins/discourse-ai/ai-logs/new.json", (request) => {
      pollQuery = request.queryParams;
      return response({ new_logs_count: 0 });
    });
    this.queryParams = {
      period: "hour",
      outcome: "failed",
      search: "topic:424242",
    };

    await render(
      <template>
        <AiLogs @model={{this.model}} @queryParams={{this.queryParams}} />
      </template>
    );

    document.dispatchEvent(new Event("visibilitychange"));
    await settled();

    assert.strictEqual(
      pollQuery.search,
      "topic:424242",
      "the prefix is sent as a search term, matching a reload of the same URL"
    );
    assert.strictEqual(
      pollQuery.outcome,
      "failed",
      "the outcome filter survives"
    );
    assert.true("start_date" in pollQuery, "the period filter survives");
    assert.false(
      "topic_id" in pollQuery,
      "no filter-bypassing ID param is sent"
    );
  });

  test("polls against the table high-water mark when the list is empty", async function (assert) {
    Object.defineProperty(document, "visibilityState", {
      value: "visible",
      configurable: true,
    });
    let pollQuery;
    pretender.get("/admin/plugins/discourse-ai/ai-logs/new.json", (request) => {
      pollQuery = request.queryParams;
      return response({ new_logs_count: 0 });
    });
    this.model = {
      logs: [],
      meta: { has_more: false, max_id: 987 },
      models: [],
      features: [],
    };

    await render(
      <template>
        <AiLogs @model={{this.model}} @queryParams={{this.queryParams}} />
      </template>
    );

    document.dispatchEvent(new Event("visibilitychange"));
    await settled();

    assert.strictEqual(
      pollQuery.since_id,
      "987",
      "an empty list baselines on the newest existing log, not on zero"
    );
  });

  test("a poll firing after teardown does not schedule another", async function (assert) {
    const originalSetTimeout = window.setTimeout.bind(window);
    const timers = [];
    setTimeoutStub = sinon.stub(window, "setTimeout").callsFake((fn, delay) => {
      timers.push({ fn, delay });
      return originalSetTimeout(fn, delay);
    });

    Object.defineProperty(document, "visibilityState", {
      value: "visible",
      configurable: true,
    });
    await render(
      <template>
        <AiLogs @model={{this.model}} @queryParams={{this.queryParams}} />
      </template>
    );

    const queuedPoll = timers.findLast(
      (timer) => timer.delay === NEW_LOGS_POLL_INTERVAL_MS
    );
    assert.true(Boolean(queuedPoll), "a poll is queued while the page is open");

    await clearRender();
    timers.length = 0;
    queuedPoll.fn();
    await settled();

    assert.deepEqual(
      timers,
      [],
      "the destroyed component leaves no timer behind"
    );
  });
});

module("Integration | Component | AiLogs", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.owner.unregister("service:router");
    this.owner.register("service:router", RouterStub);
  });

  test("offers incomplete outcome filters", async function (assert) {
    const model = {
      logs: [],
      meta: { has_more: false },
      models: [],
      features: [],
    };
    const queryParams = {};
    await render(
      <template>
        <AiLogs @model={{model}} @queryParams={{queryParams}} />
      </template>
    );
    assert
      .dom('.d-filter-controls__dropdown--outcome option[value="empty"]')
      .hasText("Empty response", "empty completions can be filtered");
    assert
      .dom('.d-filter-controls__dropdown--outcome option[value="truncated"]')
      .hasText("Truncated", "truncated completions can be filtered");
  });

  module("narrowing down", function (filterHooks) {
    filterHooks.afterEach(disableLoadMoreObserver);

    filterHooks.beforeEach(function () {
      enableLoadMoreObserver();
      this.requests = [];
      this.answerWith = (answer) =>
        pretender.get("/admin/plugins/discourse-ai/ai-logs.json", (request) => {
          this.requests.push(request.queryParams);
          return response(answer);
        });
      pretender.get("/admin/plugins/discourse-ai/ai-logs/new.json", () =>
        response({ new_logs_count: 0 })
      );
      this.answerWith({ logs: [], meta: { has_more: false } });
      this.observations = stubIntersectionObserver();

      const model = {
        logs: [LOG],
        meta: { has_more: true, next_cursor: "after-1" },
        models: [],
        features: [],
      };
      this.renderLogs = (queryParams) =>
        render(
          <template>
            <AiLogs @model={{model}} @queryParams={{queryParams}} />
          </template>
        );
    });

    // parity: plugin-ai.logs.load-more
    test("loads older logs below the listed ones", async function (assert) {
      await this.renderLogs({ feature: "summarize" });
      this.answerWith({
        logs: [{ ...LOG, id: 2, username: "user2" }],
        meta: { has_more: false },
      });

      await this.observations.at(-1).trigger();

      assert.deepEqual(this.requests, [
        { feature: "summarize", cursor: "after-1" },
      ]);
      assert.dom(".ai-logs__row").exists({ count: 2 });
    });

    // parity: plugin-ai.logs.filter.toggles
    test("lists only retried or unattributed requests when asked to", async function (assert) {
      await this.renderLogs({});
      const [retried, unattributed] = findAll(".ai-logs__toggles button");
      const { transitions } = this.owner.lookup("service:router");

      await click(retried);
      assert.strictEqual(this.requests[0].has_retries, "true");
      assert.strictEqual(transitions.at(-1).has_retries, "true");
      assert
        .dom(".ai-logs__empty")
        .hasText(i18n("discourse_ai.logs.no_results"));

      await click(unattributed);
      assert.strictEqual(this.requests[1].unattributed, "true");
      assert.strictEqual(transitions.at(-1).unattributed, "true");
    });

    // parity: plugin-ai.logs.filter.custom-dates
    test("lists the requests of custom dates once they're applied", async function (assert) {
      await this.renderLogs({
        period: "custom",
        start_date: "2026-01-01",
        end_date: "2026-01-31",
      });

      const day = (label) =>
        `.d-date-range-picker__day[aria-label="${label}"]:not(.--muted)`;
      await click(".db-date-range__trigger");
      await click(day("January 5, 2026"));
      await click(day("January 20, 2026"));
      this.requests.length = 0;
      await click(".d-date-range-picker__apply");

      assert.strictEqual(this.requests.length, 1);
      assert.strictEqual(this.requests[0].start_date, "2026-01-05");
      assert.strictEqual(this.requests[0].end_date, "2026-01-20");
      assert.strictEqual(this.requests[0].timezone, "Australia/Brisbane");
      assert.strictEqual(
        this.owner.lookup("service:router").transitions.at(-1).start_date,
        "2026-01-05"
      );
    });

    test("a period's own days can be picked in full", async function (assert) {
      await this.renderLogs({ period: "hour" });
      const today = moment().format("YYYY-MM-DD");
      const day = `.d-date-range-picker__day[aria-label="${moment().format("LL")}"]:not(.--muted)`;

      await click(".db-date-range__trigger");
      await click(day);
      await click(day);
      this.requests.length = 0;
      await click(".d-date-range-picker__apply");

      assert.strictEqual(this.requests.length, 1);
      assert.strictEqual(this.requests[0].start_date, today);
      assert.strictEqual(this.requests[0].end_date, today);
    });

    test("goes back to the requests of all time", async function (assert) {
      await this.renderLogs({ period: "hour" });
      assert
        .dom(".db-date-range__trigger")
        .hasText(i18n("discourse_ai.logs.periods.hour"));

      this.requests.length = 0;
      await click(".db-date-range__trigger");
      await click(".d-date-range-picker__preset");

      assert
        .dom(".db-date-range__trigger")
        .hasText(i18n("discourse_ai.logs.periods.all_time"));
      assert.strictEqual(this.requests.length, 1);
      assert.false("start_date" in this.requests[0], "no dates are sent");
      assert.strictEqual(
        this.owner.lookup("service:router").transitions.at(-1).period,
        null
      );
    });
  });

  test("filters by a listed or a typed feature with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    const asked = [];
    pretender.get("/admin/plugins/discourse-ai/ai-logs.json", (request) => {
      asked.push(request.queryParams.feature);
      return response({ logs: [LOG], meta: { has_more: false } });
    });
    const model = {
      logs: [LOG],
      meta: { has_more: false },
      models: [],
      features: ["summarize", "translate"],
    };
    const queryParams = {};
    const feature = ".ai-logs__feature-filter";

    await render(
      <template>
        <AiLogs @model={{model}} @queryParams={{queryParams}} />
      </template>
    );

    assert.dom(dSelect(feature).combobox()).hasAria("label", "Feature");
    assert.dSelect(feature).hasLabel("All features");

    await dSelect(feature).select("translate");

    assert.strictEqual(asked.at(-1), "translate");

    await dSelect(feature).search("retired_feature");

    assert.strictEqual(
      dSelect(feature)
        .options()
        .find((option) => option.kind === "create").label,
      "Filter by “retired_feature”"
    );

    await dSelect(feature).selectCreate();

    assert.strictEqual(asked.at(-1), "retired_feature");

    await dSelect(feature).selectNone();

    assert.strictEqual(asked.at(-1), undefined);
  });

  test("picks the model from a typeahead with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    const model = {
      logs: [],
      meta: { has_more: false },
      models: [
        { id: 1, name: "First model" },
        { id: 2, name: "Second model" },
      ],
      features: [],
    };
    const queryParams = {};
    await render(
      <template>
        <AiLogs @model={{model}} @queryParams={{queryParams}} />
      </template>
    );

    assert
      .dom(".d-filter-controls__dropdown--model")
      .hasClass("--typeahead", "the model list grows with the site");
    assert
      .dom(".d-filter-controls__dropdown--outcome")
      .doesNotHaveClass("--typeahead", "outcomes are a fixed list");
  });
});

module("Integration | Component | ai-logs filter URL", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.owner.unregister("service:router");
    this.owner.register("service:router", RouterStub);
    pretender.get("/admin/plugins/discourse-ai/ai-logs/new.json", () =>
      response({ new_logs_count: 0 })
    );
    // Slower than the search debounce, so a search can fire mid-request.
    respondSlowly();
    sinon.stub(DiscourseURL, "replaceState");

    this.model = {
      logs: [LOG],
      meta: { has_more: false },
      models: [],
      features: [],
    };
    this.queryParams = {};
  });

  test("clearing filters discards a pending search so the URL stays cleared", async function (assert) {
    const replaceState = DiscourseURL.replaceState;
    this.queryParams = { model: "5", period: "day" };

    await render(
      <template>
        <AiLogs @model={{this.model}} @queryParams={{this.queryParams}} />
      </template>
    );

    const input = document.querySelector(".d-filter-controls__input");
    input.value = "abc";
    input.dispatchEvent(new Event("input", { bubbles: true }));
    document.querySelector(".d-filter-controls__reset").click();
    await settled();

    const router = this.owner.lookup("service:router");
    assert.deepEqual(
      router.transitions.at(-1),
      {
        period: null,
        start_date: null,
        end_date: null,
        outcome: null,
        has_retries: null,
        model: null,
        feature: null,
        search: null,
        unattributed: null,
      },
      "the URL is rewritten without any filters"
    );
    assert.true(
      replaceState.notCalled,
      "the discarded search never rewrites the URL"
    );
  });

  test("a live search that supersedes a filter change still writes it to the URL", async function (assert) {
    await render(
      <template>
        <AiLogs @model={{this.model}} @queryParams={{this.queryParams}} />
      </template>
    );

    await click(".db-date-range__trigger");
    document.querySelectorAll(".d-date-range-picker__preset")[2].click();
    const input = document.querySelector(".d-filter-controls__input");
    input.value = "abc";
    input.dispatchEvent(new Event("input", { bubbles: true }));
    await settled();

    const queryParams = this.owner.lookup("service:router").transitions.at(-1);
    assert.strictEqual(
      queryParams?.period,
      "day",
      "the period reaches the URL"
    );
    assert.strictEqual(queryParams?.search, "abc", "with the search");
  });
});
