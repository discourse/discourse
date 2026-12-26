import { click, findAll, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import ActivityByCategory from "discourse/admin/components/dashboard/engagement/activity-by-category";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import selectKit from "discourse/tests/helpers/select-kit-helper";

module(
  "Integration | Component | Dashboard | ActivityByCategory",
  function (hooks) {
    setupRenderingTest(hooks);

    // Local day boundaries, as the dashboard controller passes them.
    const start = moment("2026-04-01").startOf("day").toDate();
    const end = moment("2026-04-30").endOf("day").toDate();

    const activity = {
      total: 100,
      rows: [
        {
          category_id: 3,
          name: "Support & Help",
          color: "0088CC",
          topics: 412,
          posts: 2184,
          page_views: 28400,
          share: 42,
          share_change: 12,
          share_formatted: "42%",
          share_change_formatted: "+12%",
        },
        {
          category_id: 6,
          name: "General",
          color: "009C00",
          topics: 231,
          posts: 1196,
          page_views: 14200,
          share: 23,
          share_change: 5,
          share_formatted: "23%",
          share_change_formatted: "+5%",
        },
        {
          category_id: 7,
          name: "Bug Reports",
          color: "E45735",
          topics: 61,
          posts: 364,
          page_views: 4600,
          share: 7,
          share_change: -8,
          share_formatted: "7%",
          share_change_formatted: "-8%",
        },
      ],
    };

    test("renders one row per category in the report", async function (assert) {
      await render(
        <template>
          <ActivityByCategory
            @activity={{activity}}
            @endDate={{end}}
            @startDate={{start}}
          />
        </template>
      );

      assert.dom(".db-activity-table tbody tr").exists({ count: 3 });
    });

    test("renders the section title as a link to the standalone report", async function (assert) {
      await render(
        <template>
          <ActivityByCategory
            @activity={{activity}}
            @endDate={{end}}
            @startDate={{start}}
          />
        </template>
      );

      assert
        .dom("a.db-section__row-block-title")
        .hasText("Activity by category")
        .hasAttribute(
          "href",
          /\/admin\/features\/reports\/reports\/activity_by_category/
        );
    });

    test("renders share_change with positive class for gains and negative for losses", async function (assert) {
      await render(
        <template>
          <ActivityByCategory
            @activity={{activity}}
            @endDate={{end}}
            @startDate={{start}}
          />
        </template>
      );

      assert.dom(".db-delta.--pos").exists({ count: 2 });
      assert.dom(".db-delta.--neg").exists({ count: 1 });
      assert.dom(".db-delta.--neg").hasText("-8%");
    });

    test("links topic and post counts to the category's filtered topic list", async function (assert) {
      await render(
        <template>
          <ActivityByCategory
            @activity={{activity}}
            @endDate={{end}}
            @startDate={{start}}
          />
        </template>
      );

      assert
        .dom(".db-activity-table tbody td:nth-child(2) a")
        .exists({ count: 3 }, "every topic count is linked");
      assert
        .dom(".db-activity-table tbody td:nth-child(3) a")
        .exists({ count: 3 }, "every post count is linked");
      assert
        .dom(".db-activity-table tbody tr:nth-child(1) td:nth-child(2) a")
        .hasAttribute(
          "href",
          `/filter?q=${encodeURIComponent(
            "created-after:2026-04-01 created-before:2026-05-01 =category:meta"
          )}`,
          "the topic count filters new topics by category and date range"
        );
      assert
        .dom(".db-activity-table tbody tr:nth-child(1) td:nth-child(3) a")
        .hasAttribute(
          "href",
          `/filter?q=${encodeURIComponent(
            "activity-after:2026-04-01 activity-before:2026-05-01 =category:meta"
          )}`,
          "the post count filters activity by category and date range"
        );
    });

    test("formats page views with k suffix when over 1000", async function (assert) {
      await render(
        <template>
          <ActivityByCategory
            @activity={{activity}}
            @endDate={{end}}
            @startDate={{start}}
          />
        </template>
      );

      const cells = document.querySelectorAll(
        ".db-activity-table tbody tr td:nth-child(4)"
      );
      assert.strictEqual(cells[0].textContent.trim(), "28.4k");
      assert.strictEqual(cells[1].textContent.trim(), "14.2k");
      assert.strictEqual(cells[2].textContent.trim(), "4.6k");
    });

    test("renders an empty-state message when there are no rows", async function (assert) {
      const empty = { total: 0, rows: [] };

      await render(
        <template>
          <ActivityByCategory
            @activity={{empty}}
            @endDate={{end}}
            @startDate={{start}}
          />
        </template>
      );

      assert.dom(".db-activity-table").doesNotExist();
      assert.dom(".db-activity__empty").exists();
    });

    test("includes a category selector for filtering", async function (assert) {
      await render(
        <template>
          <ActivityByCategory
            @activity={{activity}}
            @endDate={{end}}
            @startDate={{start}}
          />
        </template>
      );

      assert.dom(".multiple-categories-selector").exists();
    });

    // parity: dashboard.engagement.activity-by-category.refused
    test("says when the picked categories can't be shown or saved", async function (assert) {
      const toasts = this.owner.lookup("service:toasts");
      const errorToast = sinon.spy(toasts.error);
      sinon.replaceGetter(toasts, "error", () => errorToast);
      this.currentUser.admin = true;
      pretender.get("/admin/reports/activity_by_category.json", () =>
        response(422, { errors: ["No report"] })
      );
      pretender.put(
        "/admin/dashboard/sections/engagement/settings/activity_by_category.json",
        () => response(500, {})
      );
      await render(
        <template>
          <ActivityByCategory
            @activity={{activity}}
            @endDate={{end}}
            @startDate={{start}}
          />
          <DialogHolder />
        </template>
      );
      const picker = selectKit(".multiple-categories-selector");
      await picker.expand();
      await picker.deselectItemByValue(7);

      assert.dom(".dialog-body").includesText("No report");
      assert.true(errorToast.calledOnce);
      assert.dom(".db-activity-table tbody tr").exists({ count: 3 });
    });

    // parity: dashboard.engagement.activity-by-category.sort
    test("sorts by a column, highest first, then lowest first", async function (assert) {
      await render(
        <template>
          <ActivityByCategory
            @activity={{activity}}
            @endDate={{end}}
            @startDate={{start}}
          />
        </template>
      );
      const header = ".db-activity-table th:last-child";
      const changes = () =>
        findAll(".db-activity-table tbody tr").map((row) =>
          row.lastElementChild.textContent.trim()
        );

      await click(`${header} button`);
      assert.deepEqual(changes(), ["+12%", "+5%", "-8%"]);
      assert.dom(header).hasAria("sort", "descending");

      await click(`${header} button`);
      assert.deepEqual(changes(), ["-8%", "+5%", "+12%"]);
      assert.dom(header).hasAria("sort", "ascending");
    });

    test("prefills the selector with the categories shown by default", async function (assert) {
      await render(
        <template>
          <ActivityByCategory
            @activity={{activity}}
            @endDate={{end}}
            @startDate={{start}}
          />
        </template>
      );

      assert.strictEqual(
        selectKit(".multiple-categories-selector").header().value(),
        "3,6,7"
      );
    });

    test("renders a category badge for each row instead of a bare swatch", async function (assert) {
      await render(
        <template>
          <ActivityByCategory
            @activity={{activity}}
            @endDate={{end}}
            @startDate={{start}}
          />
        </template>
      );

      assert
        .dom(".db-activity-table__cell-category .badge-category")
        .exists({ count: 3 });
      assert.dom(".db-activity-table__swatch").doesNotExist();
    });
  }
);
