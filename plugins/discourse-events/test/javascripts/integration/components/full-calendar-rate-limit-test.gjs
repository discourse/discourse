import { run } from "@ember/runloop";
import { click, render, settled, waitUntil } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  middlewareRateLimit,
  response,
} from "discourse/tests/helpers/create-pretender";
import FullCalendar from "discourse/plugins/discourse-events/discourse/components/full-calendar";

module(
  "Integration | Component | FullCalendar | rate limit recovery",
  function (hooks) {
    setupRenderingTest(hooks, { stubRouter: true });

    test("clears the loading indicator after a rate-limited event request", async function (assert) {
      const loadingSlider = this.owner.lookup("service:loading-slider");
      const api = this.owner.lookup("service:discourse-post-event-api");

      let rateLimited = false;
      let completed = 0;

      pretender.get("/discourse-post-event/events", () => {
        if (rateLimited) {
          return middlewareRateLimit(1, "user_10_secs_limit");
        }

        return response({ events: [] });
      });

      const loadEvents = async (info) => {
        try {
          return await api.events({
            after: info.startStr,
            before: info.endStr,
          });
        } finally {
          completed++;
        }
      };

      try {
        await render(
          <template>
            <FullCalendar
              @initialDate="2026-12-09"
              @initialView="timeGridWeek"
              @leftHeaderToolbar="prev,next"
              @onLoadEvents={{loadEvents}}
            />
          </template>
        );

        await waitUntil(() => completed >= 1);
        await settled();

        assert.false(
          loadingSlider.loading,
          "successful event loading clears the indicator"
        );

        rateLimited = true;

        await click(".fc-prev-button");
        await waitUntil(() => completed >= 2);
        await settled();

        assert.false(
          loadingSlider.loading,
          "HTTP 429 must not leave the loading indicator active"
        );

        assert.false(
          loadingSlider.stillLoading,
          "the fallback loading spinner must also clear"
        );
      } finally {
        loadingSlider.transitionEnded();
      }
    });

    test("keeps loading while a newer event request is pending", async function (assert) {
      const loadingSlider = this.owner.lookup("service:loading-slider");

      let initialLoaded = false;
      const pending = [];

      const loadEvents = () => {
        if (!initialLoaded) {
          initialLoaded = true;
          return Promise.resolve([]);
        }

        const request = Promise.withResolvers();
        pending.push(request);
        return request.promise;
      };

      try {
        await render(
          <template>
            <FullCalendar
              @initialDate="2026-12-09"
              @initialView="timeGridWeek"
              @leftHeaderToolbar="prev,next"
              @onLoadEvents={{loadEvents}}
            />
          </template>
        );

        await waitUntil(() => initialLoaded);
        await settled();

        run(() => {
          this.element.querySelector(".fc-prev-button").click();
        });

        await waitUntil(() => pending.length === 1);

        run(() => {
          this.element.querySelector(".fc-prev-button").click();
        });

        await waitUntil(() => pending.length === 2);

        pending[0].reject(new Error("Superseded request"));
        await pending[0].promise.catch(() => null);

        assert.true(
          loadingSlider.loading,
          "an older rejected request must not clear the newer loading state"
        );

        pending[1].resolve([]);
        await settled();

        assert.false(
          loadingSlider.loading,
          "the latest completed request clears the loading state"
        );

        assert.false(loadingSlider.stillLoading, "the fallback spinner clears");
      } finally {
        pending.forEach((request) => request.resolve([]));
        await settled();
        loadingSlider.transitionEnded();
      }
    });
  }
);
