import Component from "@glimmer/component";
import { action } from "@ember/object";
import DMenu from "discourse/float-kit/components/d-menu";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import { i18n } from "discourse-i18n";

export default class ColumnHeader extends Component {
  get direction() {
    if (this.args.sort?.columnName === this.args.name) {
      return this.args.sort.direction;
    }
  }

  get ariaSort() {
    if (this.direction) {
      return this.direction === "asc" ? "ascending" : "descending";
    }
  }

  get menuIcon() {
    if (!this.direction) {
      return "ellipsis-vertical";
    }
    return this.direction === "asc" ? "arrow-up" : "arrow-down";
  }

  @action
  async sort(direction, close) {
    await close();
    this.args.onChange({
      sort: direction ? { columnName: this.args.name, direction } : null,
    });
  }

  @action
  async filter(close) {
    await close();
    this.args.onFilter(this.args.name);
  }

  <template>
    <th
      aria-sort={{this.ariaSort}}
      class="workflows-data-table-viewer__th"
      data-column={{@name}}
      ...attributes
    >
      {{yield to="label"}}
      <DMenu
        @icon={{this.menuIcon}}
        @identifier="workflows-data-table-column-menu"
        @title={{i18n
          "discourse_workflows.data_tables.column_actions"
          column=@name
        }}
        @triggerClass="btn-transparent btn-small workflows-data-table-viewer__col-menu"
      >
        <:content as |menu|>
          <DDropdownMenu as |dropdown|>
            <dropdown.item>
              <DButton
                class="btn-transparent workflows-data-table-viewer__sort-asc"
                @action={{fn this.sort "asc" menu.close}}
                @disabled={{eq this.direction "asc"}}
                @icon="arrow-up"
                @label="discourse_workflows.data_tables.sort_ascending"
              />
            </dropdown.item>
            <dropdown.item>
              <DButton
                class="btn-transparent workflows-data-table-viewer__sort-desc"
                @action={{fn this.sort "desc" menu.close}}
                @disabled={{eq this.direction "desc"}}
                @icon="arrow-down"
                @label="discourse_workflows.data_tables.sort_descending"
              />
            </dropdown.item>
            {{#if this.direction}}
              <dropdown.item>
                <DButton
                  class="btn-transparent"
                  @action={{fn this.sort null menu.close}}
                  @icon="xmark"
                  @label="discourse_workflows.data_tables.clear_sort"
                />
              </dropdown.item>
            {{/if}}
            <dropdown.item>
              <DButton
                class="btn-transparent workflows-data-table-viewer__filter-column"
                @action={{fn this.filter menu.close}}
                @icon="filter"
                @label="discourse_workflows.data_tables.filter_column"
              />
            </dropdown.item>
            {{#if (has-block "manage")}}
              <dropdown.divider />
              {{yield dropdown menu.close to="manage"}}
            {{/if}}
          </DDropdownMenu>
        </:content>
      </DMenu>
    </th>
  </template>
}
