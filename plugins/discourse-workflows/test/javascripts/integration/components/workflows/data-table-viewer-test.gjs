import { next } from "@ember/runloop";
import {
  blur,
  click,
  fillIn,
  find,
  findAll,
  render,
  settled,
  triggerKeyEvent,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import ModalContainer from "discourse/components/modal-container";
import { capabilities } from "discourse/services/capabilities";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import stubIntersectionObserver from "discourse/tests/helpers/stub-intersection-observer";
import {
  disableLoadMoreObserver,
  enableLoadMoreObserver,
} from "discourse/ui-kit/d-load-more";
import DataTableViewer from "discourse/plugins/discourse-workflows/admin/components/workflows/data-table/viewer";

const BASE_PATH = "/admin/plugins/discourse-workflows/data-tables/1";
const VIEWER = ".workflows-data-table-viewer__";
const CELL_INPUT = `${VIEWER}cell-input`;
const CELL_VALUE = `${VIEWER}cell-value`;

function renderViewerWithModal() {
  return render(
    <template>
      <DataTableViewer @dataTableId={{1}} />
      <ModalContainer />
    </template>
  );
}

async function columnAction(name, action) {
  await click(`th[data-column="${name}"] ${VIEWER}col-menu`);
  await waitFor(`${VIEWER}${action}`);
  await click(`${VIEWER}${action}`);
}

module("Integration | Component | DataTableViewer", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.row = { id: 1, first: "a", second: "b" };
    this.savedData = [];

    pretender.get(`${BASE_PATH}.json`, () =>
      response({
        data_table: {
          id: 1,
          name: "Contacts",
          columns: [
            { name: "id", type: "number", reserved: true },
            { name: "first", type: "string" },
            { name: "second", type: "string" },
            { name: "active", type: "boolean" },
            { name: "created_at", type: "date", reserved: true },
            { name: "updated_at", type: "date", reserved: true },
          ],
        },
      })
    );
    pretender.get(`${BASE_PATH}/rows.json`, async (request) => {
      this.params = new URL(request.url, location.origin).searchParams;
      await this.pendingRows;
      return response({ rows: [this.row], count: 1 });
    });
    pretender.put(`${BASE_PATH}/rows/1.json`, async (request) => {
      const { data } = parsePostData(request.requestBody);
      this.savedData.push(data);
      await this.pendingSave;
      this.row = { ...this.row, ...data };
      return response({ row: this.row });
    });
  });

  // parity: plugin-workflows.data-tables.sort
  test("sorts by a system column, reverses the sort and clears it", async function (assert) {
    await render(<template><DataTableViewer @dataTableId={{1}} /></template>);
    await click(`tbody ${VIEWER}checkbox`);
    await columnAction("created_at", "sort-desc");
    const header = 'th[data-column="created_at"]';
    assert.dom(header).hasAttribute("aria-sort", "descending");
    assert.dom(`tbody ${VIEWER}checkbox`).isNotChecked();
    assert.strictEqual(this.params.get("sort_by"), "created_at");
    assert.strictEqual(this.params.get("sort_direction"), "desc");

    await click(`${VIEWER}toggle-sort`);
    assert.dom(header).hasAttribute("aria-sort", "ascending");
    assert.strictEqual(this.params.get("sort_direction"), "asc");
    await click(`${VIEWER}clear-sort`);
    assert.dom(header).doesNotHaveAttribute("aria-sort");
    assert.dom(`${VIEWER}query`).doesNotExist();
    assert.false(this.params.has("sort_by"));
  });

  // parity: plugin-workflows.data-tables.filter
  test("combines filters and a sort for the grid and CSV, edits a filter and clears the view", async function (assert) {
    await renderViewerWithModal();
    await columnAction("second", "filter-column");
    await formKit().field("value").fillIn("A & B");
    await formKit().submit();
    assert.dom(`${VIEWER}edit-filter`).includesText("A & B");
    await click(`${VIEWER}edit-filter`);
    await formKit().field("value").fillIn("B + C");
    await formKit().submit();
    await columnAction("first", "filter-column");
    await formKit().field("value").fillIn("Ada");
    await formKit().submit();
    await columnAction("first", "sort-asc");
    assert.deepEqual(this.params.getAll("filter[filters][][columnName]"), [
      "second",
      "first",
    ]);
    assert.deepEqual(this.params.getAll("filter[filters][][value]"), [
      "B + C",
      "Ada",
    ]);
    assert.strictEqual(this.params.get("filter[type]"), "and");
    assert.strictEqual(this.params.get("sort_by"), "first");
    assert
      .dom(`${VIEWER}export`)
      .hasAttribute("href", `${BASE_PATH}/rows.csv?${this.params}`);
    await click(`${VIEWER}remove-filter`);
    assert.deepEqual(this.params.getAll("filter[filters][][columnName]"), [
      "first",
    ]);
    await click(`${VIEWER}clear-all`);
    assert.dom(`${VIEWER}query`).doesNotExist();
    assert.strictEqual(this.params.size, 0);
  });

  test("removing two filters before the first request finishes clears both", async function (assert) {
    await renderViewerWithModal();
    for (const column of ["first", "second"]) {
      await columnAction(column, "filter-column");
      await formKit().field("value").fillIn("Ada");
      await formKit().submit();
    }

    const pending = Promise.withResolvers();
    this.pendingRows = pending.promise;
    find(`${VIEWER}remove-filter`).click();
    await waitFor(`${VIEWER}scroll[aria-busy]`);
    const firstRequest = this.params;
    findAll(`${VIEWER}remove-filter`).at(-1).click();
    await waitUntil(() => this.params !== firstRequest);
    pending.resolve();
    await settled();
    assert.dom(`${VIEWER}query`).doesNotExist();
  });

  test("keeps the renamed column when a sort replaces the row reload", async function (assert) {
    await renderViewerWithModal();
    await columnAction("second", "sort-asc");
    pretender.patch(`${BASE_PATH}/columns/first/rename.json`, () =>
      response({
        data_table: {
          id: 1,
          name: "Contacts",
          columns: [
            { name: "renamed", type: "string" },
            { name: "second", type: "string" },
          ],
        },
      })
    );
    const pending = Promise.withResolvers();
    this.pendingRows = pending.promise;
    this.row = { id: 1, renamed: "Ada" };
    await click(`${VIEWER}col-name`);
    await fillIn(`${VIEWER}col-name-input`, "renamed");
    find(`${VIEWER}col-name-input`).blur();
    await waitFor(`${VIEWER}scroll[aria-busy]`);
    assert
      .dom(CELL_VALUE)
      .hasText("a", "keeps the value while the rows reload");
    find(`${VIEWER}toggle-sort`).click();
    await waitUntil(() => this.params.get("sort_direction") === "desc");
    pending.resolve();
    await settled();
    assert.dom('th[data-column="renamed"]').exists();
    assert.dom(CELL_VALUE).hasText("Ada");
  });

  test("does not append a page when a pending edit changes the sort order", async function (assert) {
    const observations = stubIntersectionObserver();
    const save = Promise.withResolvers();
    this.pendingSave = save.promise;
    pretender.get(`${BASE_PATH}/rows.json`, (request) => {
      const offset = new URL(request.url, location.origin).searchParams.get(
        "offset"
      );
      return response({ rows: [offset ? { id: 2 } : this.row], count: 2 });
    });
    await renderViewerWithModal();
    await columnAction("first", "sort-asc");
    await click(CELL_VALUE);
    await fillIn(CELL_INPUT, "Zoe");
    find(CELL_INPUT).blur();
    await waitUntil(() => this.savedData.length === 1);
    enableLoadMoreObserver();
    try {
      const loading = observations
        .findLast(({ element }) => element.matches(".load-more-sentinel"))
        .trigger();
      await waitFor(`${VIEWER}scroll[aria-busy]`);
      save.resolve();
      await loading;
      assert.dom(`${VIEWER}refresh`).exists();
      assert.dom(`${VIEWER}row`).exists({ count: 1 });
    } finally {
      save.resolve();
      disableLoadMoreObserver();
    }
  });

  // parity: plugin-workflows.data-tables.filter.value-control
  test("changes the value control by column type and matches whole UTC days", async function (assert) {
    await renderViewerWithModal();
    await columnAction("id", "filter-column");
    assert.dom('input[name="value"]').hasAttribute("type", "number");
    await formKit().field("operator").select("lte");
    await fillIn('input[name="value"]', "0");
    await formKit().submit();
    assert.strictEqual(this.params.get("filter[filters][][value]"), "0");

    await click(`${VIEWER}edit-filter`);
    await formKit().field("columnName").select("active");
    await formKit().field("operator").select("false");
    assert.dom('input[name="value"]').doesNotExist();
    await formKit().submit();
    assert.strictEqual(this.params.get("filter[filters][][value]"), "false");

    await click(`${VIEWER}edit-filter`);
    await formKit().field("columnName").select("created_at");
    await fillIn('input[name="value"]', "2024-02-29");
    await formKit().submit();
    assert.deepEqual(this.params.getAll("filter[filters][][condition]"), [
      "gte",
      "lt",
    ]);
    assert.deepEqual(
      this.params
        .getAll("filter[filters][][value]")
        .map((value) => new Date(value).toISOString()),
      ["2024-02-29T00:00:00.000Z", "2024-03-01T00:00:00.000Z"]
    );
  });

  test("a null filter omits the value and can be removed when nothing matches", async function (assert) {
    await renderViewerWithModal();
    pretender.get(`${BASE_PATH}/rows.json`, (request) => {
      this.params = new URL(request.url, location.origin).searchParams;
      if (this.params.has("filter[type]")) {
        return response({ rows: [], count: 0 });
      }
      return response({ rows: [this.row], count: 1 });
    });
    await columnAction("first", "filter-column");
    await formKit().field("operator").select("empty");
    await formKit().submit();
    assert.strictEqual(this.params.get("filter[filters][][condition]"), "eq");
    assert.false(this.params.has("filter[filters][][value]"));
    assert.dom(`${VIEWER}empty`).exists();
    assert.dom(`${VIEWER}row`).doesNotExist();
    await click(`${VIEWER}remove-filter`);
    assert.dom(`${VIEWER}row`).exists();
    assert.dom(`${VIEWER}empty`).doesNotExist();
  });

  test("keeps sorted rows in place during edits until refreshed", async function (assert) {
    await render(<template><DataTableViewer @dataTableId={{1}} /></template>);
    await columnAction("first", "sort-asc");
    await click(CELL_VALUE);
    await fillIn(CELL_INPUT, "Zoe");
    await blur(CELL_INPUT);
    assert.dom(CELL_VALUE).hasText("Zoe");
    await click(`${VIEWER}refresh`);
    assert.dom(`${VIEWER}refresh`).doesNotExist();
    assert.strictEqual(this.params.get("sort_by"), "first");
  });

  test("exports only after the last cell edit is saved", async function (assert) {
    const save = Promise.withResolvers();
    this.pendingSave = save.promise;
    await renderViewerWithModal();
    sinon.stub(capabilities, "isPwa").value(true);
    sinon.stub(HTMLAnchorElement.prototype, "click");
    const download = sinon.stub(window, "fetch").callsFake(async () => {
      assert.strictEqual(this.row.first, "Zoe");
      return new Response("Zoe");
    });
    await click(CELL_VALUE);
    await fillIn(CELL_INPUT, "Zoe");
    find(CELL_INPUT).blur();
    await waitUntil(() => this.savedData.length === 1);
    find(`${VIEWER}export`).dispatchEvent(
      new MouseEvent("click", { bubbles: true, cancelable: true })
    );
    await new Promise((resolve) => next(resolve));
    save.resolve();
    await settled();
    assert.true(download.calledOnce);
  });

  // parity: plugin-workflows.data-tables.export.link
  test("links to a full CSV export when no rows are selected", async function (assert) {
    await render(<template><DataTableViewer @dataTableId={{1}} /></template>);

    const link = `${VIEWER}export`;
    assert
      .dom(link)
      .hasClass("raw-link", "bypasses client-side routing for the download");
    assert
      .dom(link)
      .hasAttribute(
        "href",
        `${BASE_PATH}/rows.csv`,
        "downloads all rows for this table"
      );
    await click("tbody .workflows-data-table-viewer__checkbox");
    assert
      .dom(link)
      .doesNotExist("does not imply the selection will be exported");
  });

  test("edits multiline text with Shift+Enter and saves with Enter", async function (assert) {
    this.row.first = "First line\nSecond line";
    await render(<template><DataTableViewer @dataTableId={{1}} /></template>);

    await click(CELL_VALUE);
    assert
      .dom(`textarea${CELL_INPUT}`)
      .hasValue(this.row.first, "keeps line breaks when editing");
    await triggerKeyEvent(CELL_INPUT, "keydown", "Enter", { shiftKey: true });
    assert.dom(CELL_INPUT).isFocused("Shift+Enter keeps the editor open");
    await fillIn(CELL_INPUT, "First line\nUpdated line");
    await triggerKeyEvent(CELL_INPUT, "keydown", "Enter");
    assert.deepEqual(
      this.savedData,
      [{ first: "First line\nUpdated line" }],
      "sends the complete value"
    );
  });

  test("scrolls a wide table horizontally without losing the row id", async function (assert) {
    this.row.first = "x".repeat(1000);
    await render(
      <template>
        <div style="width: 500px">
          <DataTableViewer @dataTableId={{1}} />
        </div>
      </template>
    );

    const scroller = find(`${VIEWER}scroll`);
    const back = `${VIEWER}scroll-back`;
    const forward = `${VIEWER}scroll-forward`;
    const rowId = find(`tbody ${VIEWER}cell.--id`);
    const start = rowId.getBoundingClientRect().left;
    await waitUntil(() => find(forward));
    assert.dom(back).isDisabled("starts at the first column");
    assert.true(
      find(CELL_VALUE).offsetWidth < scroller.clientWidth,
      "long unbroken text wraps inside a column"
    );
    await click(forward);
    await waitUntil(() => !find(back).disabled);
    assert.true(scroller.scrollLeft > 0, "reveals later columns");
    assert.true(
      Math.abs(rowId.getBoundingClientRect().left - start) < 1,
      "keeps the ID in view"
    );
    await click(back);
    await waitUntil(() => scroller.scrollLeft === 0 && find(back).disabled);
    assert
      .dom(forward)
      .isEnabled("can move forward again after returning to the start");
  });

  test("saves edits made to successive cells of a row", async function (assert) {
    await render(<template><DataTableViewer @dataTableId={{1}} /></template>);

    const [firstCell, secondCell] = findAll(CELL_VALUE);

    await click(firstCell);
    await fillIn(CELL_INPUT, "a2");
    await triggerKeyEvent(CELL_INPUT, "keydown", "Enter");
    await click(secondCell);
    await fillIn(CELL_INPUT, "b2");
    await blur(CELL_INPUT);

    assert.deepEqual(this.savedData, [{ first: "a2" }, { second: "b2" }]);
  });

  test("keeps an edit when its cell is reopened before the save completes", async function (assert) {
    let completeSave;
    this.pendingSave = new Promise((resolve) => (completeSave = resolve));

    await render(<template><DataTableViewer @dataTableId={{1}} /></template>);

    await click(CELL_VALUE);
    await fillIn(CELL_INPUT, "a2");
    blur(CELL_INPUT);
    await waitUntil(() => this.savedData.length === 1);

    find(CELL_VALUE).click();
    completeSave();
    await settled();
    await blur(CELL_INPUT);

    assert.dom(CELL_VALUE).hasText("a2");
  });
});
