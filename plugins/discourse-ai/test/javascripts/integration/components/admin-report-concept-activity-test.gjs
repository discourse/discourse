import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";
import AdminReportConceptActivity from "discourse/plugins/discourse-ai/discourse/components/admin-report-concept-activity";

const MODEL = {
  available_filters: [
    { id: "category", default: 4 },
    { id: "group", default: 5 },
  ],
  data: { concepts: [], neighbors: [], group_views: false, metric: "posts" },
};

module(
  "Integration | Component | AdminReportConceptActivity",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      const toasts = this.owner.lookup("service:toasts");
      this.toast = sinon.spy(toasts.success);
      sinon.replaceGetter(toasts, "success", () => this.toast);
      this.addToDashboard = async (answer) => {
        pretender.post("/admin/dashboard/reports/mount", answer);
        await render(
          <template>
            <AdminReportConceptActivity @model={{MODEL}} />
            <DialogHolder />
          </template>
        );
        await click(".admin-report-concept-activity .btn-default");
      };
    });

    // parity: plugin-ai.concepts.activity.add-to-dashboard
    test("adds the report to the dashboard with its filters", async function (assert) {
      await this.addToDashboard((request) => {
        assert.deepEqual(parsePostData(request.requestBody), {
          source: "ai_concept_activity",
          identifier: "category=4&metric=posts",
        });
        return response(201, {});
      });

      assert.strictEqual(
        this.toast.lastCall.args[0].data.message,
        i18n("discourse_ai.concepts.activity.added_to_dashboard")
      );
    });

    // parity: plugin-ai.concepts.activity.add-to-dashboard-refused
    test("shows why the report wasn't added to the dashboard", async function (assert) {
      await this.addToDashboard(() =>
        response(422, { errors: ["The dashboard is full"] })
      );

      assert.dom(".dialog-body").includesText("The dashboard is full");
      assert.false(this.toast.called);
    });
  }
);
