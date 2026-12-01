import Component from "@glimmer/component";
import { array, hash } from "@ember/helper";
import { action } from "@ember/object";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import { ajax } from "discourse/lib/ajax";
import DAsyncContent from "discourse/ui-kit/d-async-content";
import DButton from "discourse/ui-kit/d-button";
import DFilterControls from "discourse/ui-kit/d-filter-controls";
import DPageHeader from "discourse/ui-kit/d-page-header";
import DUserLink from "discourse/ui-kit/d-user-link";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import dBoundCategoryLink from "discourse/ui-kit/helpers/d-bound-category-link";
import dDiscourseTags from "discourse/ui-kit/helpers/d-discourse-tags";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import { loadCategories } from "../lib/boards-categories.js";
import BoardsBoardSettings from "./modal/boards-board-settings.gjs";

export default class BoardsPage extends Component {
  @service modal;
  @service router;
  @service toasts;

  get statusOptions() {
    return {
      status: [
        { value: "all", label: i18n("boards.status.all") },
        {
          value: "open",
          label: i18n("boards.status.open"),
          filterFn: (board) => !board.archived,
        },
        {
          value: "archived",
          label: i18n("boards.status.archived"),
          filterFn: (board) => board.archived,
        },
      ],
    };
  }

  @action
  openNewBoardModal() {
    this.modal.show(BoardsBoardSettings, {
      model: {
        board: null,
        isNew: true,
        onSave: (boardData) => this.createBoard(boardData),
        onDelete: () => {},
      },
    });
  }

  @action
  async createBoard(boardData) {
    const payload = {
      board: {
        ...boardData,
        columns: [],
      },
    };

    const result = await ajax("/boards/api/boards", {
      type: "POST",
      contentType: "application/json",
      data: JSON.stringify(payload),
    });

    this.toasts.success({
      data: { message: i18n("saved") },
      duration: "short",
    });

    const savedBoard = result.board;
    this.router.transitionTo("boardsBoard", savedBoard.slug, savedBoard.id);
  }

  <template>
    <div class="discourse-boards-manage">
      <DPageHeader
        @descriptionLabel={{i18n "boards.manage.description"}}
        @hideTabs={{true}}
        @titleLabel={{i18n "boards.manage.title"}}
      >
        <:actions as |actions|>
          {{#if @canManageBoards}}
            <PluginOutlet
              @name="board-new-button"
              @outletArgs={{lazyHash actions=actions}}
            >
              <actions.Primary
                class="btn-primary discourse-boards-manage__new-board"
                @action={{this.openNewBoardModal}}
                @icon="plus"
                @label="boards.manage.new"
              />
            </PluginOutlet>
          {{/if}}
        </:actions>
      </DPageHeader>

      <DFilterControls
        @additionalFiltersActive={{true}}
        @array={{@boards}}
        @defaultDropdownValue={{hash status="open"}}
        @dropdownFilterQueryParams={{hash status="status"}}
        @dropdownOptions={{this.statusOptions}}
        @inputPlaceholder={{i18n "boards.filter_boards"}}
        @minItemsForFilter={{1}}
        @noResultsMessage={{i18n "boards.filter_boards_no_results"}}
        @searchableProps={{array "name"}}
        @showCustomEmptyState={{true}}
        @showResetButton={{false}}
        @textFilterQueryParam="filter"
      >
        <:content as |filteredBoards|>
          <div class="discourse-boards-boards-grid">
            {{#each filteredBoards as |board|}}
              <div class="discourse-boards-board-card">
                <div class="discourse-boards-board-card__header">
                  <LinkTo
                    class="discourse-boards-board-card__name"
                    @models={{array board.slug board.id}}
                    @route="boardsBoard"
                  >
                    {{board.fancyTitle}}
                  </LinkTo>
                </div>

                {{#if (or board.category_ids.length board.tag_names.length)}}
                  <div class="discourse-boards-board-card__constraints">
                    <DAsyncContent
                      @asyncData={{loadCategories}}
                      @context={{board.category_ids}}
                    >
                      <:content as |categories|>
                        {{#each categories as |category|}}
                          {{dBoundCategoryLink category link=false}}
                        {{/each}}
                      </:content>
                    </DAsyncContent>
                    {{#if board.tag_names.length}}
                      <div class="list-tags">
                        {{dDiscourseTags null tags=board.tag_names}}
                      </div>
                    {{/if}}
                  </div>
                {{/if}}

                {{#if board.description_excerpt}}
                  <p class="discourse-boards-board-card__description">
                    {{board.description_excerpt}}
                  </p>
                {{/if}}

                <div class="discourse-boards-board-card__columns">
                  {{#if board.columns.length}}
                    {{#each board.columns as |column|}}
                      <span class="discourse-boards-column-pill">
                        {{#if column.icon}}
                          {{dIcon column.icon}}
                        {{/if}}
                        {{column.fancyTitle}}
                      </span>
                    {{/each}}
                  {{else}}
                    <span class="discourse-boards-board-card__no-columns">
                      {{i18n "boards.manage.no_columns"}}
                    </span>
                  {{/if}}
                </div>

                <div class="discourse-boards-board-card__footer">
                  <div
                    class="discourse-boards-board-card__owners discourse-boards-badge"
                  >
                    <span>
                      {{i18n "boards.board.owners" count=board.owners.length}}
                    </span>
                    <span class="discourse-boards-board-card__owner-avatars">
                      {{#each board.owners as |owner|}}
                        <DUserLink
                          class="discourse-boards-board-card__owner"
                          @user={{owner}}
                        >
                          {{dAvatar owner imageSize="micro"}}
                        </DUserLink>
                      {{/each}}
                    </span>
                  </div>

                  <span class="discourse-boards-badge">
                    {{i18n
                      "boards.manage.column_count"
                      count=board.columns.length
                    }}
                  </span>
                  {{#if (eq board.card_style "simple")}}
                    <span class="discourse-boards-badge">
                      {{i18n "boards.manage.card_style_simple"}}
                    </span>
                  {{/if}}
                  {{#unless board.anonymous_can_read}}
                    <span
                      class="discourse-boards-badge discourse-boards-badge--restricted"
                      title={{i18n "boards.manage.restricted_access"}}
                    >
                      {{dIcon "lock"}}
                    </span>
                  {{/unless}}
                </div>
              </div>
            {{/each}}
          </div>
        </:content>
        <:customEmptyState>
          <div class="discourse-boards-boards-empty">
            {{dIcon "table-columns"}}
            <h3>{{i18n "boards.manage.empty_title"}}</h3>
            {{#if @canManageBoards}}
              <p>{{i18n "boards.manage.get_started"}}</p>
              <DButton
                class="btn-primary"
                @action={{this.openNewBoardModal}}
                @icon="plus"
                @label="boards.manage.new"
              />
            {{/if}}
          </div>
        </:customEmptyState>
      </DFilterControls>
    </div>
  </template>
}
