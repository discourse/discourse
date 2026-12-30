import Component from "@glimmer/component";
import { action } from "@ember/object";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";
import { filterLabel } from "./filters.js";

export default class QueryBar extends Component {
  get showClearAll() {
    return this.args.filters.length + (this.args.sort ? 1 : 0) > 1;
  }

  @action
  removeFilter(filter) {
    this.args.onChange({
      filters: this.args.filters.filter((item) => item !== filter),
    });
  }

  @action
  toggleDirection() {
    const { sort } = this.args;
    this.args.onChange({
      sort: { ...sort, direction: sort.direction === "asc" ? "desc" : "asc" },
    });
  }

  <template>
    <div class="workflows-data-table-viewer__query">
      {{#each @filters as |filter|}}
        <span class="workflows-data-table-viewer__chip">
          <DButton
            class="btn-transparent btn-small workflows-data-table-viewer__edit-filter"
            @action={{fn @onEditFilter filter.columnName filter}}
            @translatedLabel={{filterLabel filter}}
            @translatedTitle={{filterLabel filter}}
          />
          <DButton
            class="btn-transparent btn-small workflows-data-table-viewer__remove-filter"
            @action={{fn this.removeFilter filter}}
            @icon="xmark"
            @translatedTitle={{i18n
              "discourse_workflows.data_tables.remove_filter"
              column=filter.columnName
            }}
          />
        </span>
      {{/each}}
      {{#if @sort}}
        <span class="workflows-data-table-viewer__chip">
          <DButton
            class="btn-transparent btn-small workflows-data-table-viewer__toggle-sort"
            @action={{this.toggleDirection}}
            @icon={{if (eq @sort.direction "asc") "arrow-up" "arrow-down"}}
            @title="discourse_workflows.data_tables.reverse_sort"
            @translatedLabel={{@sort.columnName}}
          />
          <DButton
            class="btn-transparent btn-small workflows-data-table-viewer__clear-sort"
            @action={{fn @onChange (hash sort=null)}}
            @icon="xmark"
            @title="discourse_workflows.data_tables.clear_sort"
          />
        </span>
      {{/if}}
      {{#if this.showClearAll}}
        <DButton
          class="btn-transparent btn-small workflows-data-table-viewer__clear-all"
          @action={{fn @onChange (hash filters=(array) sort=null)}}
          @label="discourse_workflows.data_tables.clear_all"
        />
      {{/if}}
      {{#if @needsRefresh}}
        <DButton
          class="btn-default btn-small workflows-data-table-viewer__refresh"
          @action={{@onRefresh}}
          @icon="arrows-rotate"
          @label="discourse_workflows.data_tables.refresh_results"
        />
      {{/if}}
    </div>
  </template>
}
