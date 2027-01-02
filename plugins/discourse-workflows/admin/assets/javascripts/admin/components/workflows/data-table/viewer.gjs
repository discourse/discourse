import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { get } from "@ember/helper";
import { action } from "@ember/object";
import { trackedSet } from "@ember/reactive/collections";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import downloadBlob from "discourse/lib/download-blob";
import { attachmentDownloadStrategy } from "discourse/lib/download-strategy";
import getURL from "discourse/lib/get-url";
import { isDocumentRTL } from "discourse/lib/text-direction";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DLoadMore from "discourse/ui-kit/d-load-more";
import dOnResize from "discourse/ui-kit/modifiers/d-on-resize";
import { i18n } from "discourse-i18n";
import AddColumnModal from "./add-column-modal.gjs";
import CellEditor from "./cell-editor.gjs";
import ColumnHeader from "./column-header.gjs";
import FilterModal from "./filter-modal.gjs";
import { queryString } from "./filters.js";
import QueryBar from "./query-bar.gjs";

const autofocus = modifier((element) => {
  element.focus();
  element.select();
  syncInputWidth(element);
  const handler = () => syncInputWidth(element);
  element.addEventListener("input", handler);
  return () => element.removeEventListener("input", handler);
});

function syncInputWidth(input) {
  input.style.setProperty("--col-name-length", input.value.length || 1);
}

const indeterminate = modifier((element, [value]) => {
  element.indeterminate = value;
});

export default class DataTableViewer extends Component {
  @service modal;
  @service dialog;

  @tracked rows = null;
  @tracked dataTable = null;
  @tracked totalCount = 0;
  @tracked loadingRows = false;
  @tracked view = { filters: [], sort: null };
  @tracked pendingView = null;
  @tracked needsRefresh = false;
  @tracked selectedRowIds = new Set();
  @tracked editingColumnIndex = null;
  @tracked editingName = false;
  @tracked canScrollBack = false;
  @tracked canScrollForward = false;

  lastClickedRowIndex = null;

  setupScroller = modifier((element) => {
    this.#scroller = element;
    this.measureTopOffset();
    return () => {
      this.#scroller = null;
    };
  });

  #scroller;
  #requestId = 0;
  #pendingSaves = trackedSet();

  constructor() {
    super(...arguments);
    this.#loadRows({ includeTable: true });
  }

  get apiBasePath() {
    return `/admin/plugins/discourse-workflows/data-tables/${this.args.dataTableId}`;
  }

  get exportUrl() {
    return getURL(
      `${this.apiBasePath}/rows.csv${queryString(this.currentView)}`
    );
  }

  // Keyed on the download strategy rather than `exportAction`: a pending save
  // must not swap the link for a button in the middle of a click.
  get exportHref() {
    return attachmentDownloadStrategy() === "native"
      ? this.exportUrl
      : undefined;
  }

  get currentView() {
    return this.pendingView ?? this.view;
  }

  get exportAction() {
    if (this.#pendingSaves.size || attachmentDownloadStrategy() !== "native") {
      return this.exportCsv;
    }
  }

  get canLoadMore() {
    return this.rows && this.rows.length < this.totalCount;
  }

  get hasQuery() {
    return (
      this.currentView.filters.length > 0 || Boolean(this.currentView.sort)
    );
  }

  get rowCountLabel() {
    return i18n(
      this.view.filters.length
        ? "discourse_workflows.data_tables.match_count"
        : "discourse_workflows.data_tables.row_count",
      { count: this.totalCount }
    );
  }

  get isLoading() {
    return this.rows === null || this.dataTable === null;
  }

  @cached
  get columns() {
    return this.dataTable?.columns?.filter((c) => !c.reserved) ?? [];
  }

  get lastColumnIndex() {
    return this.columns.length - 1;
  }

  get hasSelection() {
    return this.selectedRowIds.size > 0;
  }

  get allSelected() {
    return (
      this.rows?.length > 0 && this.selectedRowIds.size === this.rows.length
    );
  }

  get isIndeterminate() {
    return this.hasSelection && !this.allSelected;
  }

  @action
  openFilter(columnName, filter) {
    this.modal.show(FilterModal, {
      model: {
        columns: this.dataTable.columns,
        columnName,
        filter,
        onApply: (nextFilter) => {
          const { filters } = this.currentView;
          return this.updateView({
            filters: filter
              ? filters.map((item) => (item === filter ? nextFilter : item))
              : [...filters, nextFilter],
          });
        },
      },
    });
  }

  @action
  updateView(changes) {
    this.pendingView = { ...this.currentView, ...changes };
    return this.#loadRows();
  }

  @action
  refresh() {
    return this.#loadRows();
  }

  @action
  async exportCsv() {
    const url = this.exportUrl;
    const saves = await Promise.allSettled(this.#pendingSaves);
    if (saves.some((save) => save.status === "rejected")) {
      return;
    }
    if (attachmentDownloadStrategy() === "native") {
      window.location.assign(url);
      return;
    }
    try {
      await downloadBlob(url);
    } catch {
      this.dialog.alert(i18n("generic_error"));
    }
  }

  @action
  measureTopOffset() {
    if (this.#scroller) {
      const top = this.#scroller.getBoundingClientRect().top + window.scrollY;
      this.#scroller.style.setProperty("--top-offset", `${top}px`);
    }
  }

  @action
  updateScrollState() {
    const { scrollLeft, scrollWidth, clientWidth } = this.#scroller;
    const offset = Math.abs(scrollLeft);
    this.canScrollBack = offset > 1;
    this.canScrollForward = scrollWidth - clientWidth - offset > 1;
  }

  @action
  scrollColumns(direction) {
    const distance = this.#scroller.clientWidth * 0.75;
    this.#scroller.scrollBy({
      left: direction * (isDocumentRTL() ? -distance : distance),
    });
  }

  @action
  loadMore() {
    if (this.canLoadMore && !this.loadingRows && !this.needsRefresh) {
      return this.#loadRows({ append: true });
    }
  }

  @action
  isRowSelected(rowId) {
    return this.selectedRowIds.has(rowId);
  }

  @action
  toggleRowSelection(rowId, event) {
    const currentIndex = this.rows.findIndex((r) => r.id === rowId);
    const next = new Set(this.selectedRowIds);

    if (event?.shiftKey && this.lastClickedRowIndex !== null) {
      const from = Math.min(this.lastClickedRowIndex, currentIndex);
      const to = Math.max(this.lastClickedRowIndex, currentIndex);
      for (let i = from; i <= to; i++) {
        next.add(this.rows[i].id);
      }
    } else if (next.has(rowId)) {
      next.delete(rowId);
    } else {
      next.add(rowId);
    }

    this.lastClickedRowIndex = currentIndex;
    this.selectedRowIds = next;
  }

  @action
  clearSelection() {
    this.selectedRowIds = new Set();
    this.lastClickedRowIndex = null;
  }

  @action
  toggleAllSelection() {
    if (this.allSelected) {
      this.selectedRowIds = new Set();
    } else {
      this.selectedRowIds = new Set(this.rows.map((r) => r.id));
    }
  }

  @action
  deleteSelectedRows() {
    this.dialog.deleteConfirm({
      message: i18n("discourse_workflows.data_tables.delete_rows_confirm", {
        count: this.selectedRowIds.size,
      }),
      didConfirm: async () => {
        try {
          await ajax(`${this.apiBasePath}/rows.json`, {
            type: "DELETE",
            data: { row_ids: [...this.selectedRowIds] },
          });
          this.clearSelection();
          await this.#loadRows();
        } catch (e) {
          popupAjaxError(e);
        }
      },
    });
  }

  @action
  async saveCell(row, columnName, value) {
    const save = ajax(`${this.apiBasePath}/rows/${row.id}.json`, {
      type: "PUT",
      data: { data: { [columnName]: value } },
    });
    this.#pendingSaves.add(save);
    try {
      const result = await save;
      const idx = this.rows.findIndex((r) => r.id === row.id);
      if (idx !== -1) {
        const updated = [...this.rows];
        updated[idx] = result.row;
        this.rows = updated;
        // Don't move a row out from under an admin editing successive cells.
        if (this.#usesColumn(columnName) || this.#usesColumn("updated_at")) {
          this.needsRefresh = true;
        }
      }
    } catch (e) {
      popupAjaxError(e);
    } finally {
      this.#pendingSaves.delete(save);
    }
  }

  @action
  async addRow() {
    try {
      const result = await ajax(`${this.apiBasePath}/rows.json`, {
        type: "POST",
        data: { data: {} },
      });
      this.rows = [...this.rows, result.row];
      if (!this.view.filters.length) {
        this.totalCount += 1;
      }
      this.needsRefresh = this.hasQuery;
    } catch (e) {
      popupAjaxError(e);
    }
  }

  @action
  startEditingName() {
    this.editingName = true;
  }

  @action
  handleEditKeydown(originalValue, event) {
    if (event.key === "Enter") {
      event.target.blur();
    } else if (event.key === "Escape") {
      event.target.value = originalValue;
      event.target.blur();
    }
  }

  @action
  async saveName(event) {
    this.editingName = false;
    const newName = event.target.value.trim();
    if (!newName || newName === this.dataTable.name) {
      return;
    }
    try {
      const result = await ajax(`${this.apiBasePath}.json`, {
        type: "PUT",
        data: { name: newName },
      });
      this.dataTable = result.data_table;
    } catch (e) {
      popupAjaxError(e);
    }
  }

  @action
  startEditingColumn(index) {
    this.editingColumnIndex = index;
  }

  @action
  async renameColumnFromMenu(index, closeMenu) {
    await closeMenu();
    this.editingColumnIndex = index;
  }

  @action
  async moveColumn(index, offset, closeMenu) {
    await closeMenu();
    try {
      const result = await ajax(
        `${this.apiBasePath}/columns/${this.columns[index].name}/move.json`,
        { type: "PUT", data: { position: index + offset } }
      );
      this.dataTable = result.data_table;
    } catch (e) {
      popupAjaxError(e);
    }
  }

  @action
  async deleteColumn(column, closeMenu) {
    await closeMenu();
    this.dialog.deleteConfirm({
      message: i18n("discourse_workflows.data_tables.delete_column_confirm", {
        name: column.name,
      }),
      didConfirm: async () => {
        try {
          await ajax(`${this.apiBasePath}/columns/${column.name}.json`, {
            type: "DELETE",
          });
          this.dataTable = {
            ...this.dataTable,
            columns: this.dataTable.columns.filter((c) => c !== column),
          };
          if (this.#usesColumn(column.name)) {
            this.#changeColumn(column.name);
            await this.#loadRows();
          }
        } catch (e) {
          popupAjaxError(e);
        }
      },
    });
  }

  @action
  async renameColumn(index, event) {
    this.editingColumnIndex = null;
    const newName = event.target.value.trim();
    const oldName = this.columns[index].name;
    if (!newName || newName === oldName) {
      return;
    }
    try {
      const result = await ajax(
        `${this.apiBasePath}/columns/${oldName}/rename.json`,
        {
          type: "PATCH",
          data: { name: newName },
        }
      );
      this.dataTable = result.data_table;
      this.rows = this.rows.map((row) => {
        if (!Object.hasOwn(row, oldName)) {
          return row;
        }
        const { [oldName]: value, ...rest } = row;
        return { ...rest, [newName]: value };
      });
      this.#changeColumn(oldName, newName);
      await this.#loadRows();
    } catch (e) {
      popupAjaxError(e);
    }
  }

  @action
  addColumn() {
    this.modal.show(AddColumnModal, {
      model: {
        onSave: async (data) => {
          const result = await ajax(`${this.apiBasePath}/columns.json`, {
            type: "POST",
            data: { name: data.name, column_type: data.type },
          });
          this.dataTable = result.data_table;
        },
      },
    });
  }

  #usesColumn(name) {
    return [this.view, this.pendingView].some(
      (view) =>
        view?.sort?.columnName === name ||
        view?.filters.some((filter) => filter.columnName === name)
    );
  }

  #changeColumn(oldName, newName) {
    const update = (item) => {
      if (item?.columnName !== oldName) {
        return item;
      }
      return newName ? { ...item, columnName: newName } : null;
    };
    const updateView = ({ sort, filters }) => ({
      sort: update(sort),
      filters: filters.map(update).filter(Boolean),
    });
    this.view = updateView(this.view);
    if (this.pendingView) {
      this.pendingView = updateView(this.pendingView);
    }
  }

  async #loadRows({ append = false, includeTable = false } = {}) {
    const requestId = ++this.#requestId;
    const view = this.currentView;
    this.loadingRows = true;
    try {
      if (this.#pendingSaves.size) {
        await Promise.allSettled(this.#pendingSaves);
      }
      if (append && this.needsRefresh) {
        return;
      }
      const query = queryString(view, append ? this.rows.length : 0);
      const [result, metadata] = await Promise.all([
        ajax(`${this.apiBasePath}/rows.json${query}`),
        includeTable && ajax(`${this.apiBasePath}.json`),
      ]);
      if (requestId !== this.#requestId || (append && this.needsRefresh)) {
        return;
      }
      if (metadata) {
        this.dataTable = metadata.data_table;
      }
      if (append) {
        this.rows = [...this.rows, ...result.rows];
      } else {
        this.clearSelection();
        this.view = view;
        this.rows = result.rows;
        this.needsRefresh = false;
        this.#scroller?.scrollTo({ top: 0, behavior: "instant" });
      }
      this.totalCount = result.count;
      return true;
    } catch (e) {
      if (requestId === this.#requestId) {
        popupAjaxError(e);
      }
    } finally {
      if (requestId === this.#requestId) {
        this.pendingView = null;
        this.loadingRows = false;
      }
    }
  }

  <template>
    <div class="workflows-data-table-viewer">
      <div
        class="workflows-data-table-viewer__header"
        {{dOnResize this.measureTopOffset}}
      >
        {{#if this.editingName}}
          <input
            class="workflows-data-table-viewer__title-input"
            type="text"
            value={{this.dataTable.name}}
            {{autofocus}}
            {{on "blur" this.saveName}}
            {{on "keydown" (fn this.handleEditKeydown this.dataTable.name)}}
          />
        {{else}}
          <button
            class="workflows-data-table-viewer__title"
            type="button"
            {{on "click" this.startEditingName}}
          >{{this.dataTable.name}}</button>
        {{/if}}
        {{#if this.dataTable}}
          <span
            aria-live="polite"
            class="workflows-data-table-viewer__count"
          >{{this.rowCountLabel}}</span>
        {{/if}}
        <div class="workflows-data-table-viewer__actions">
          {{#if this.hasSelection}}
            <DButton
              class="btn-danger btn-small"
              @action={{this.deleteSelectedRows}}
              @icon="trash-can"
              @label="discourse_workflows.data_tables.delete_selected"
            />
            <DButton
              class="btn-default btn-small"
              @action={{this.clearSelection}}
              @icon="xmark"
              @label="discourse_workflows.data_tables.clear_selection"
            />
          {{else if this.dataTable}}
            <DButton
              class="btn-default btn-small raw-link workflows-data-table-viewer__export"
              download
              @action={{this.exportAction}}
              @href={{this.exportHref}}
              @icon="download"
              @immediate={{true}}
              @label={{if
                this.currentView.filters.length
                "discourse_workflows.data_tables.export_filtered_csv"
                "discourse_workflows.data_tables.export_csv"
              }}
            />
          {{/if}}
          {{#if (or this.canScrollBack this.canScrollForward)}}
            <DButton
              class="btn-default btn-small workflows-data-table-viewer__scroll-back"
              @action={{fn this.scrollColumns -1}}
              @disabled={{not this.canScrollBack}}
              @icon="chevron-left"
              @title="discourse_workflows.data_tables.previous_columns"
            />
            <DButton
              class="btn-default btn-small workflows-data-table-viewer__scroll-forward"
              @action={{fn this.scrollColumns 1}}
              @disabled={{not this.canScrollForward}}
              @icon="chevron-right"
              @title="discourse_workflows.data_tables.next_columns"
            />
          {{/if}}
        </div>
        {{#if this.hasQuery}}
          <QueryBar
            @filters={{this.currentView.filters}}
            @needsRefresh={{this.needsRefresh}}
            @onChange={{this.updateView}}
            @onEditFilter={{this.openFilter}}
            @onRefresh={{this.refresh}}
            @sort={{this.currentView.sort}}
          />
        {{/if}}
      </div>

      <DConditionalLoadingSpinner @condition={{this.isLoading}}>
        <div
          aria-busy={{this.loadingRows}}
          class="workflows-data-table-viewer__scroll"
          {{this.setupScroller}}
          {{dOnResize this.updateScrollState}}
          {{on "scroll" this.updateScrollState passive=true}}
        >
          <DLoadMore
            class="workflows-data-table-viewer__content"
            @action={{this.loadMore}}
            @enabled={{this.canLoadMore}}
            @isLoading={{this.loadingRows}}
          >
            <table
              class="workflows-data-table-viewer__table"
              {{dOnResize this.updateScrollState}}
            >
              <thead>
                <tr>
                  <ColumnHeader
                    class="--id"
                    @name="id"
                    @onChange={{this.updateView}}
                    @onFilter={{this.openFilter}}
                    @sort={{this.view.sort}}
                  >
                    <:label>
                      <input
                        checked={{this.allSelected}}
                        class="workflows-data-table-viewer__checkbox"
                        type="checkbox"
                        {{indeterminate this.isIndeterminate}}
                        {{on "change" this.toggleAllSelection}}
                      />
                      id
                    </:label>
                  </ColumnHeader>
                  {{#each this.columns as |col index|}}
                    <ColumnHeader
                      @name={{col.name}}
                      @onChange={{this.updateView}}
                      @onFilter={{this.openFilter}}
                      @sort={{this.view.sort}}
                    >
                      <:label>
                        <span
                          class="workflows-data-table-viewer__col-type"
                        >{{col.type}}</span>
                        {{#if (eq this.editingColumnIndex index)}}
                          <input
                            class="workflows-data-table-viewer__col-name-input"
                            type="text"
                            value={{col.name}}
                            {{autofocus}}
                            {{on "blur" (fn this.renameColumn index)}}
                            {{on
                              "keydown"
                              (fn this.handleEditKeydown col.name)
                            }}
                          />
                        {{else}}
                          <button
                            class="workflows-data-table-viewer__col-name"
                            type="button"
                            {{on "click" (fn this.startEditingColumn index)}}
                          >{{col.name}}</button>
                        {{/if}}
                      </:label>
                      <:manage as |dropdown close|>
                        <dropdown.item>
                          <DButton
                            class="btn-transparent"
                            @action={{fn this.renameColumnFromMenu index close}}
                            @icon="pencil"
                            @label="discourse_workflows.data_tables.rename_column"
                          />
                        </dropdown.item>
                        {{#if (gt index 0)}}
                          <dropdown.item>
                            <DButton
                              class="btn-transparent"
                              @action={{fn this.moveColumn index -1 close}}
                              @icon="arrow-left"
                              @label="discourse_workflows.data_tables.move_column_left"
                            />
                          </dropdown.item>
                        {{/if}}
                        {{#if (lt index this.lastColumnIndex)}}
                          <dropdown.item>
                            <DButton
                              class="btn-transparent"
                              @action={{fn this.moveColumn index 1 close}}
                              @icon="arrow-right"
                              @label="discourse_workflows.data_tables.move_column_right"
                            />
                          </dropdown.item>
                        {{/if}}
                        <dropdown.divider />
                        <dropdown.item>
                          <DButton
                            class="btn-transparent btn-danger"
                            @action={{fn this.deleteColumn col close}}
                            @icon="trash-can"
                            @label="discourse_workflows.data_tables.delete_column"
                          />
                        </dropdown.item>
                      </:manage>
                    </ColumnHeader>
                  {{/each}}
                  {{#each (array "created_at" "updated_at") as |name|}}
                    <ColumnHeader
                      class="--system"
                      @name={{name}}
                      @onChange={{this.updateView}}
                      @onFilter={{this.openFilter}}
                      @sort={{this.view.sort}}
                    >
                      <:label>{{name}}</:label>
                    </ColumnHeader>
                  {{/each}}
                  <th class="workflows-data-table-viewer__th --add-column">
                    <DButton
                      class="btn-transparent btn-small"
                      @action={{this.addColumn}}
                      @icon="plus"
                    />
                  </th>
                </tr>
              </thead>
              <tbody>
                {{#each this.rows key="id" as |row|}}
                  <tr class="workflows-data-table-viewer__row">
                    <td class="workflows-data-table-viewer__cell --id">
                      <input
                        checked={{this.isRowSelected row.id}}
                        class="workflows-data-table-viewer__checkbox"
                        type="checkbox"
                        {{on "click" (fn this.toggleRowSelection row.id)}}
                      />
                      {{row.id}}
                    </td>
                    {{#each this.columns as |col|}}
                      <CellEditor
                        @column={{col}}
                        @onSave={{fn this.saveCell row}}
                        @value={{get row col.name}}
                      />
                    {{/each}}
                    <td
                      class="workflows-data-table-viewer__cell --system"
                    >{{row.created_at}}</td>
                    <td
                      class="workflows-data-table-viewer__cell --system"
                    >{{row.updated_at}}</td>
                    <td class="--add-column"></td>
                  </tr>
                {{/each}}
                {{#if (and this.view.filters.length (not this.rows.length))}}
                  <tr><td colspan="99"><span
                        class="workflows-data-table-viewer__empty"
                      >{{i18n
                          "discourse_workflows.data_tables.no_matches"
                        }}</span></td></tr>
                {{/if}}
                {{#unless this.canLoadMore}}
                  <tr class="workflows-data-table-viewer__add-row">
                    <td colspan="99">
                      <DButton
                        class="btn-transparent btn-small"
                        @action={{this.addRow}}
                        @icon="plus"
                      />
                    </td>
                  </tr>
                {{/unless}}
              </tbody>
            </table>
          </DLoadMore>
          <DConditionalLoadingSpinner @condition={{this.loadingRows}} />
        </div>
      </DConditionalLoadingSpinner>
    </div>
  </template>
}
