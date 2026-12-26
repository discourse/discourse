import { get } from "@ember/helper";
import { LinkTo } from "@ember/routing";
import getURL from "discourse/lib/get-url";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DLoadMore from "discourse/ui-kit/d-load-more";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";

const HeaderCell = <template>
  <th class="d-table__header-cell" ...attributes>{{yield}}</th>
</template>;

const OverviewCell = <template>
  <td class="d-table__cell --overview" ...attributes>
    <LinkTo
      class="d-table__overview-link admin-list__link"
      @model={{@model}}
      @route={{@route}}
    >
      <div class="d-table__overview-name admin-list__name">
        {{~#if (has-block "name")~}}
          {{yield to="name"}}
        {{~else~}}
          {{@name}}
        {{~/if~}}
      </div>
      {{yield}}
      {{#if @about}}
        <div class="d-table__overview-about admin-list__about">{{@about}}</div>
      {{/if}}
    </LinkTo>
    {{#if (has-block "badges")}}
      <div class="d-table__badges admin-list__badges">
        {{yield to="badges"}}
      </div>
    {{/if}}
  </td>
</template>;

const Badge = <template>
  {{#if @href}}
    <a
      class="d-table-badge admin-list__badge"
      href={{getURL @href}}
      ...attributes
    >
      <span class="d-table-badge__content">{{yield}}</span>
    </a>
  {{else}}
    <span class="d-table-badge admin-list__badge" ...attributes>
      <span class="d-table-badge__content">{{yield}}</span>
    </span>
  {{/if}}
</template>;

const DetailCell = <template>
  <td class="d-table__cell --detail" ...attributes>
    <div class="d-table__mobile-label">{{@label}}</div>
    {{yield}}
  </td>
</template>;

const ControlsCell = <template>
  <td class="d-table__cell --controls" ...attributes>
    <div class="d-table__cell-actions">{{yield}}</div>
  </td>
</template>;

// DLoadMore treats a missing @enabled as enabled, and would then call a
// missing @loadMore when the list's end scrolls into view.
const canLoadMore = (loadMore, can) => Boolean(loadMore && can);

/**
 * The admin list table shared by Reports, Groups, Categories and Data
 * Explorer's queries, in the shape of Workflows' list: an overview cell
 * (linked `@name` or `:name` block, about line, badges), detail cells with
 * their phone labels, and a controls cell.
 *
 * @component AdminList
 * @param {Array} items
 * @param {string} [itemKey] - the item property for each row's `data-item-id`
 * @param {string} [rowClass]
 * @param {() => void} [loadMore] - loads the next page as the list's end scrolls into view
 * @param {boolean} [canLoadMore]
 * @param {boolean} [loadingMore]
 *
 * Blocks: `head` (yields `HeaderCell`) and `row` (yields the item and
 * `{ Overview, Badge, Detail, Controls }`). It renders nothing without items.
 */
const AdminList = <template>
  {{#if @items.length}}
    <DLoadMore
      @action={{@loadMore}}
      @enabled={{canLoadMore @loadMore @canLoadMore}}
      @isLoading={{@loadingMore}}
    >
      <table class="d-table admin-list" ...attributes>
        <thead class="d-table__header">
          <tr class="d-table__row">
            {{yield HeaderCell to="head"}}
          </tr>
        </thead>
        <tbody class="d-table__body">
          {{#each @items as |item|}}
            <tr
              class={{dConcatClass "d-table__row admin-list__row" @rowClass}}
              data-item-id={{if @itemKey (get item @itemKey)}}
            >
              {{yield
                item
                (hash
                  Overview=OverviewCell
                  Badge=Badge
                  Detail=DetailCell
                  Controls=ControlsCell
                )
                to="row"
              }}
            </tr>
          {{/each}}
        </tbody>
      </table>
    </DLoadMore>
    <DConditionalLoadingSpinner @condition={{@loadingMore}} />
  {{/if}}
</template>;

export default AdminList;
