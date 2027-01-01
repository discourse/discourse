import { click, fillIn, render, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import ModalContainer from "discourse/components/modal-container";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import stubIntersectionObserver from "discourse/tests/helpers/stub-intersection-observer";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";
import AskAiReports from "discourse/plugins/discourse-ai/admin/components/dashboard/ask-ai-reports";

const endpoint = "/admin/plugins/discourse-ai/ask-ai-reports";

module("Integration | Component | AskAiReports", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.observations = stubIntersectionObserver();
    pretender.get(endpoint, () =>
      response({
        reports: [],
        data_explorer_query_id: -47,
        period_query_id: -48,
        recipient_groups: ["admins", "community_team"],
      })
    );
  });

  // parity: plugin-ai.ask-ai-reports.links-separately-dashboard-period-selected
  test("links separately to the dashboard period and the selected report", async function (assert) {
    pretender.get(endpoint, () =>
      response({
        data_explorer_query_id: -47,
        period_query_id: -48,
        reports: [11, 10].map((id) => ({
          id,
          start_date: "2026-08-01",
          end_date: "2026-08-31",
          report_status: "completed",
        })),
      })
    );
    const requestedIds = [];
    pretender.get(`${endpoint}/:id`, (request) => {
      requestedIds.push(request.params.id);
      return response({
        report: {
          id: Number(request.params.id),
          report_status: "completed",
          reported_ask_count: 10,
          total_ask_count: 20,
          subjects: [
            {
              id: 1,
              name: "Email",
              description: "Email questions",
              ask_count: 10,
            },
          ],
        },
      });
    });
    await render(
      <template>
        <AskAiReports @endDate="2026-09-16" @startDate="2026-09-01" />
      </template>
    );
    const periodLink = ".ask-ai-reports .db-section__row-block-title a";
    const periodUrl =
      "/admin/plugins/discourse-data-explorer/queries/-48?params=" +
      encodeURIComponent(
        JSON.stringify({ start_date: "2026-09-01", end_date: "2026-09-16" })
      );
    assert.dom(periodLink).hasAttribute("href", periodUrl);
    const link = ".ask-ai-report-subjects__coverage-link";
    assert.deepEqual(
      requestedIds,
      [],
      "does not fetch report details on dashboard load"
    );
    assert.dom(link).doesNotExist();
    assert.dom(".ask-ai-reports__view").doesNotExist();
    await this.observations[0].trigger({ isIntersecting: false });
    assert.deepEqual(requestedIds, []);
    await this.observations[0].trigger();
    assert.deepEqual(requestedIds, ["11"]);
    await this.observations[0].trigger();
    assert.deepEqual(requestedIds, ["11"], "loads once when entering view");
    assert.dom(link).hasText(
      i18n("admin.dashboard.ask_ai.reports.coverage", {
        count: 10,
        total: 20,
      })
    );
    assert
      .dom(link)
      .hasAttribute(
        "href",
        "/admin/plugins/discourse-data-explorer/queries/-47?params=" +
          encodeURIComponent(JSON.stringify({ report_id: 11 }))
      );
    await fillIn(".ask-ai-reports__period-picker select", "10");
    assert.deepEqual(requestedIds, ["11", "10"]);
    assert.dom(periodLink).hasAttribute("href", periodUrl);
    assert
      .dom(link)
      .hasAttribute(
        "href",
        "/admin/plugins/discourse-data-explorer/queries/-47?params=" +
          encodeURIComponent(JSON.stringify({ report_id: 10 }))
      );
  });

  // parity: plugin-ai.ask-ai-reports.links-max-asks-report-generation
  test("links to max asks when report generation fails", async function (assert) {
    pretender.get(endpoint, () =>
      response({
        reports: [
          {
            id: 1,
            start_date: "2026-09-01",
            end_date: "2026-09-16",
            report_status: "failed",
            subjects: [],
          },
        ],
        recipient_groups: [],
      })
    );
    await render(
      <template>
        <AskAiReports
          @endDate="2026-09-16"
          @questions={{1}}
          @startDate="2026-09-01"
        />
      </template>
    );
    await waitFor(".ask-ai-reports__report-header");
    assert
      .dom(".ask-ai-reports__generate")
      .isNotDisabled("allows manual generation after failure or expiry");
    assert
      .dom(".ask-ai-reports__report-header")
      .includesText("If this keeps happening, consider reducing max asks.");
    assert
      .dom(".ask-ai-reports__report-header a")
      .hasText("max asks")
      .hasAttribute(
        "href",
        "/admin/site_settings/category/all_results?filter=ai_ask_ai_report_max_asks"
      )
      .hasAttribute("target", "_blank");
  });

  // parity: plugin-ai.ask-ai-reports.retries-report-detail-failure-without
  test("retries a report detail failure without reloading the history", async function (assert) {
    let historyRequests = 0;
    let detailRequests = 0;
    pretender.get(endpoint, () => {
      historyRequests++;
      return response({
        reports: [
          {
            id: 1,
            start_date: "2026-09-01",
            end_date: "2026-09-09",
            report_status: "completed",
          },
        ],
      });
    });
    pretender.get(`${endpoint}/1`, () => {
      detailRequests++;
      return detailRequests === 1
        ? [500, {}, "{}"]
        : response({
            report: {
              id: 1,
              report_status: "completed",
              summary: "Questions about 猫",
              reported_ask_count: 1,
              total_ask_count: 1,
              subjects: [
                {
                  id: 1,
                  name: "Cats",
                  description: "Cat questions",
                  ask_count: 1,
                },
              ],
            },
          });
    });
    await render(
      <template>
        <AskAiReports @endDate="2026-09-09" @startDate="2026-09-01" />
      </template>
    );
    assert.strictEqual(detailRequests, 0);
    await this.observations[0].trigger();
    assert
      .dom(".ask-ai-reports .db-skeleton.--error [role=alert] p")
      .hasText(i18n("admin.dashboard.ask_ai.reports.load_failed"));
    await click(".ask-ai-reports [role=alert] button");
    assert
      .dom(".ask-ai-report-subjects__summary")
      .hasText("Questions about 猫");
    assert.dom(".ask-ai-reports [role=alert]").doesNotExist();
    assert.strictEqual(historyRequests, 1);
    assert.strictEqual(detailRequests, 2);
  });

  // parity: plugin-ai.ask-ai-reports.first-report-empty-state
  test("shows the first-report empty state", async function (assert) {
    await render(
      <template>
        <AskAiReports
          @endDate="2026-09-09"
          @questions={{12}}
          @startDate="2026-09-01"
        />
      </template>
    );
    assert
      .dom(".ask-ai-reports")
      .includesText("No reports generated yet.", "explains the empty history");
    assert
      .dom(".ask-ai-reports .db-section__row-block-title a")
      .hasAttribute(
        "href",
        "/admin/plugins/discourse-data-explorer/queries/-48?params=" +
          encodeURIComponent(
            JSON.stringify({ start_date: "2026-09-01", end_date: "2026-09-09" })
          )
      );
    assert
      .dom(".ask-ai-reports__period-picker")
      .doesNotExist("has no period selector before the first report");
    assert
      .dom(".ask-ai-reports__generate")
      .isNotDisabled("can generate the first report");
  });

  // parity: plugin-ai.ask-ai-reports.requests-selected-period-recipient-pending
  test("requests the selected period and recipient and shows its pending state", async function (assert) {
    pretender.post(endpoint, (request) => {
      const params = new URLSearchParams(request.requestBody);
      assert.strictEqual(
        params.get("start_date"),
        "2026-09-01",
        "sends the selected start"
      );
      assert.strictEqual(
        params.get("end_date"),
        "2026-09-09",
        "sends the selected end"
      );
      assert.strictEqual(
        params.get("send_to_groups"),
        "true",
        "sends the chosen recipient"
      );
      return response({
        report: {
          id: 1,
          start_date: "2026-09-01",
          end_date: "2026-09-09",
          report_status: "queued",
          reported_ask_count: 12,
          total_ask_count: 12,
          subjects: [],
        },
      });
    });

    await render(
      <template>
        <ModalContainer />
        <AskAiReports
          @endDate="2026-09-09"
          @questions={{12}}
          @startDate="2026-09-01"
        />
      </template>
    );
    assert
      .dom(
        ".ask-ai-reports .db-section__row-block-header .db-section__row-block-title"
      )
      .hasText(
        "What users are asking",
        "uses the shared dashboard block header"
      );
    assert.dom("form").doesNotExist("keeps the dashboard controls subtle");
    await waitFor(".ask-ai-reports__generate:not([disabled])");
    await click(".ask-ai-reports__generate");
    await waitFor('input[type="checkbox"]');
    assert
      .dom("body", document)
      .includesText("Sep 1, 2026", "confirms the selected period");
    assert
      .dom('input[type="checkbox"]')
      .isNotChecked("defaults to delivery to the requester");
    assert
      .dom(".d-modal", document)
      .doesNotIncludeText("New reports appear", "omits the delivery paragraph");
    assert
      .dom(".d-modal .fk-d-tooltip__trigger", document)
      .doesNotExist("uses one settings link instead of help indicators");
    assert
      .dom(".ask-ai-reports__settings", document)
      .hasAttribute(
        "href",
        "/admin/site_settings/category/all_results?filter=ai_ask_ai_report_",
        "opens report site settings"
      )
      .hasAttribute("target", "_blank")
      .hasAttribute("rel", "noopener noreferrer");
    assert
      .dom(".d-modal", document)
      .includesText(
        "Also send a PM to admins, community_team",
        "names the configured groups"
      );
    await click('input[type="checkbox"]');
    await click(".d-modal .btn-primary");
    assert
      .dom(".ask-ai-reports__report-header")
      .includesText("Queued", "shows the queued report");
    assert
      .dom(".ask-ai-reports__generate")
      .isDisabled("prevents another request while pending");
  });

  // parity: plugin-ai.ask-ai-reports.stored-subjects-pm-previous-period
  test("shows stored subjects and the PM for a previous period", async function (assert) {
    pretender.get(`${endpoint}/1`, () =>
      response({
        report: {
          id: 1,
          report_status: "completed",
          reported_ask_count: 200,
          total_ask_count: 300,
          subjects: [
            {
              id: 9,
              name: "Email",
              description: "Setting up email.",
              ask_count: 200,
            },
          ],
          topic_url: "/t/report/123",
        },
      })
    );
    pretender.get(endpoint, () =>
      response({
        reports: [
          {
            id: 1,
            start_date: "2026-08-01",
            end_date: "2026-08-31",
            report_status: "completed",
          },
        ],
      })
    );
    await render(
      <template>
        <ModalContainer />
        <AskAiReports
          @endDate="2026-09-09"
          @questions={{0}}
          @startDate="2026-09-01"
        />
      </template>
    );
    await this.observations[0].trigger();
    assert
      .dom(".ask-ai-report-subject__toggle")
      .includesText("Email", "shows saved subject");
    assert
      .dom(".ask-ai-reports__report a")
      .hasAttribute("href", "/t/report/123", "links to the report PM");
    assert
      .dom(".ask-ai-reports")
      .doesNotIncludeText("Ready", "does not label completed reports");
    assert
      .dom(".db-section__row-block")
      .exists({ count: 1 }, "keeps reports in one section");
    assert
      .dom(".ask-ai-reports__generate")
      .isDisabled("does not request an empty period");
  });

  // parity: plugin-ai.ask-ai-reports.generate-refused
  test("shows why a report wasn't requested and keeps the dialog open", async function (assert) {
    pretender.post(endpoint, () =>
      response(422, { errors: ["Pick a shorter period"] })
    );
    await render(
      <template>
        <ModalContainer />
        <DialogHolder />
        <AskAiReports
          @endDate="2026-09-09"
          @questions={{12}}
          @startDate="2026-09-01"
        />
      </template>
    );
    await waitFor(".ask-ai-reports__generate:not([disabled])");

    await click(".ask-ai-reports__generate");
    await click(".d-modal .btn-primary");

    assert.dom(".dialog-body").includesText("Pick a shorter period");
    assert
      .dom(".d-modal .btn-primary", document)
      .isNotDisabled("the request can be sent again");
    assert.dom(".ask-ai-reports__report").doesNotExist();
  });

  // parity: plugin-ai.ask-ai-reports.retries-history-failure
  test("offers to reload when the reports can't be loaded", async function (assert) {
    pretender.get(endpoint, () => response(500, {}));
    await render(
      <template>
        <AskAiReports @endDate="2026-09-09" @startDate="2026-09-01" />
      </template>
    );
    assert
      .dom(".ask-ai-reports [role=alert] p")
      .hasText(i18n("admin.dashboard.ask_ai.reports.load_failed"));

    pretender.get(endpoint, () => response({ reports: [] }));
    await click(".ask-ai-reports [role=alert] button");

    assert.dom(".ask-ai-reports [role=alert]").doesNotExist();
    assert
      .dom(".ask-ai-reports")
      .includesText(i18n("admin.dashboard.ask_ai.reports.empty"));
  });

  test("picks a previous report from the report select", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    const loaded = [];
    pretender.get(`${endpoint}/:id`, (request) => {
      loaded.push(request.params.id);
      return response({
        report: {
          id: Number(request.params.id),
          report_status: "completed",
          reported_ask_count: 0,
          total_ask_count: 0,
          subjects: [],
        },
      });
    });
    pretender.get(endpoint, () =>
      response({
        reports: [
          {
            id: 2,
            start_date: "2026-08-01",
            end_date: "2026-08-31",
            report_status: "completed",
          },
          {
            id: 1,
            start_date: "2026-07-01",
            end_date: "2026-07-31",
            report_status: "completed",
          },
        ],
      })
    );

    await render(
      <template>
        <ModalContainer />
        <AskAiReports
          @endDate="2026-09-09"
          @questions={{0}}
          @startDate="2026-09-01"
        />
      </template>
    );
    await this.observations[0].trigger();

    const select = ".ask-ai-reports .d-select";
    assert
      .dSelect(select)
      .hasAccessibleName(i18n("admin.dashboard.ask_ai.reports.report_period"));

    await dSelect(select).select(1);

    assert.deepEqual(loaded, ["2", "1"], "loads the picked report");
  });
});
