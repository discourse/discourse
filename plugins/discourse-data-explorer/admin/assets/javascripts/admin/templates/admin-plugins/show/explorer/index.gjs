import { LinkTo } from "@ember/routing";
import AdminList from "discourse/admin/components/admin-list";
import DMenu from "discourse/float-kit/components/d-menu";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import DFilterControls from "discourse/ui-kit/d-filter-controls";
import DMultiSelect from "discourse/ui-kit/d-multi-select";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import DPickFilesButton from "discourse/ui-kit/d-pick-files-button";
import DTableHeaderToggle from "discourse/ui-kit/d-table-header-toggle";
import DUserLink from "discourse/ui-kit/d-user-link";
import dAgeWithTooltip from "discourse/ui-kit/helpers/d-age-with-tooltip";
import dBoundAvatarTemplate from "discourse/ui-kit/helpers/d-bound-avatar-template";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import QueryGroups from "discourse/plugins/discourse-data-explorer/discourse/components/query-groups";

export default <template>
  <div class="admin-detail">
    <DPageSubheader @titleLabel={{i18n "explorer.queries"}}>
      <:actions as |actions|>
        <actions.Wrapped>
          <DPickFilesButton
            class="d-page-action-button btn-small"
            @acceptedFormatsOverride={{@controller.acceptedImportFileTypes}}
            @icon="upload"
            @label="explorer.import.label"
            @onFilesPicked={{@controller.import}}
            @showButton="true"
          />
        </actions.Wrapped>
        <actions.Primary
          @icon="plus"
          @label="explorer.add_query"
          @route="adminPlugins.show.explorer.new"
        />
      </:actions>
    </DPageSubheader>

    <DFilterControls
      @additionalFiltersActive={{@controller.hasTagFilter}}
      @array={{@controller.queries}}
      @initialTextFilter={{@controller.textFilter}}
      @inputPlaceholder={{i18n "explorer.search_placeholder"}}
      @loading={{@controller.searchLoading}}
      @noResultsMessage={{i18n "explorer.no_search_results"}}
      @onResetFilters={{@controller.onResetFilters}}
      @onTextFilterChange={{@controller.onTextFilterChange}}
    >
      <:additionalFilters>
        {{! TODO (select-kit-replacement-cleanup) }}
        {{#if @controller.siteSettings.enable_new_select_controls}}
          <DSelect
            class="query-tag-filter"
            @multiple={{true}}
            @onChange={{@controller.onTagNamesChange}}
            @options={{@controller.tagOptions}}
            @texts={{hash
              ariaLabel=(i18n "explorer.filter_by_tag")
              placeholder=(i18n "explorer.filter_by_tag")
            }}
            @value={{@controller.currentTags}}
          />
        {{else}}
          {{! TODO (select-kit-replacement-cleanup) }}
          <DMultiSelect
            class="query-tag-filter"
            @label={{i18n "explorer.filter_by_tag"}}
            @loadFn={{@controller.loadTags}}
            @onChange={{@controller.onTagFilterChange}}
            @selection={{@controller.tagSelection}}
          >
            <:selection as |tag|>{{tag.name}}</:selection>
            <:result as |tag|>{{tag.name}}</:result>
          </DMultiSelect>
        {{/if}}
      </:additionalFilters>

      <:content as |filteredQueries|>
        {{#if @controller.queries.length}}
          <DConditionalLoadingSpinner @condition={{@controller.loading}} />

          <div class="discourse-data-explorer-query-list">
            <AdminList
              class="recent-queries"
              @canLoadMore={{@controller.canLoadMore}}
              @itemKey="id"
              @items={{filteredQueries}}
              @loadingMore={{@controller.loadingMore}}
              @loadMore={{@controller.loadMore}}
              @rowClass="query-row"
            >
              <:head as |Th|>
                <Th>
                  <DTableHeaderToggle
                    @asc={{not @controller.sortDescending}}
                    @automatic={{true}}
                    @field="name"
                    @labelKey="explorer.name"
                    @onToggle={{@controller.updateSortProperty}}
                    @order={{@controller.sortByProperty}}
                  />
                </Th>
                <Th class="query-created-by">
                  <DTableHeaderToggle
                    @asc={{not @controller.sortDescending}}
                    @automatic={{true}}
                    @field="username"
                    @labelKey="explorer.query_user"
                    @onToggle={{@controller.updateSortProperty}}
                    @order={{@controller.sortByProperty}}
                  />
                </Th>
                <Th class="query-group-names">
                  {{i18n "explorer.query_groups"}}
                </Th>
                <Th class="query-created-at">
                  <DTableHeaderToggle
                    @asc={{not @controller.sortDescending}}
                    @automatic={{true}}
                    @field="last_run_at"
                    @labelKey="explorer.query_time"
                    @onToggle={{@controller.updateSortProperty}}
                    @order={{@controller.sortByProperty}}
                  />
                </Th>
                <Th />
              </:head>
              <:row as |query cell|>
                <cell.Overview
                  @model={{query.id}}
                  @name={{query.name}}
                  @route="adminPlugins.show.explorer.edit"
                >
                  <:default>
                    <div
                      class="query-desc"
                      title={{query.description}}
                    >{{query.description}}</div>
                  </:default>
                  <:badges>
                    {{#each query.tags as |tag|}}
                      <cell.Badge
                        title={{i18n "explorer.filter_by_this_tag"}}
                        @href={{@controller.tagFilterHref tag}}
                        {{on "click" (fn @controller.addTagFilter tag)}}
                      >{{tag}}</cell.Badge>
                    {{/each}}
                  </:badges>
                </cell.Overview>
                <cell.Detail
                  class="query-created-by"
                  @label={{i18n "explorer.query_user"}}
                >
                  {{#if query.user}}
                    <DUserLink
                      class="query-created-by__link"
                      @username={{query.user.username}}
                    >
                      {{dBoundAvatarTemplate
                        query.user.avatarTemplate
                        "tiny"
                        (hash title=query.user.username)
                      }}
                      <span>{{query.user.username}}</span>
                    </DUserLink>
                  {{/if}}
                </cell.Detail>
                <cell.Detail
                  class="query-group-names"
                  @label={{i18n "explorer.query_groups"}}
                >
                  <div class="group-names">
                    <QueryGroups @query={{query}} />
                  </div>
                </cell.Detail>
                <cell.Detail
                  class="query-created-at"
                  @label={{i18n "explorer.query_time"}}
                >
                  {{#if query.lastRunAt}}
                    <span>
                      {{dAgeWithTooltip query.lastRunAt format="medium"}}
                    </span>
                  {{else}}
                    -
                  {{/if}}
                </cell.Detail>
                <cell.Controls>
                  <LinkTo
                    class="btn btn-text btn-default btn-small query-row__edit"
                    @model={{query.id}}
                    @route="adminPlugins.show.explorer.edit"
                    {{on "click" @controller.scrollTop}}
                  >
                    {{#if query.isDefault}}
                      {{i18n "explorer.view_query"}}
                    {{else}}
                      {{i18n "edit"}}
                    {{/if}}
                  </LinkTo>

                  <DMenu
                    @icon="ellipsis-vertical"
                    @identifier="query-row-menu"
                    @placement="bottom-end"
                    @title={{i18n "more_options"}}
                    @triggerClass="btn-default btn-small query-row__menu-trigger"
                  >
                    <:content as |menu|>
                      <DDropdownMenu as |dropdown|>
                        <dropdown.item>
                          <DButton
                            class="btn-transparent query-row__dashboard-toggle"
                            @action={{fn
                              @controller.toggleDashboard
                              query
                              menu.close
                            }}
                            @disabled={{and
                              (not query.dashboardMounted)
                              (not query.dashboardMountable)
                            }}
                            @icon={{if
                              query.dashboardMounted
                              "thumbtack-slash"
                              "thumbtack"
                            }}
                            @label={{if
                              query.dashboardMounted
                              "explorer.dashboard.remove"
                              "explorer.dashboard.add"
                            }}
                            @translatedTitle={{if
                              (not
                                (or
                                  query.dashboardMounted
                                  query.dashboardMountable
                                )
                              )
                              (i18n "explorer.dashboard.unmountable")
                            }}
                          />
                        </dropdown.item>
                        {{#unless query.isDefault}}
                          <dropdown.item>
                            <DButton
                              class="btn-transparent --danger query-row__delete"
                              @action={{fn
                                @controller.deleteQuery
                                query
                                menu.close
                              }}
                              @icon="trash-can"
                              @label="explorer.delete"
                            />
                          </dropdown.item>
                        {{/unless}}
                      </DDropdownMenu>
                    </:content>
                  </DMenu>
                </cell.Controls>
              </:row>
            </AdminList>
          </div>
        {{/if}}
      </:content>
    </DFilterControls>
  </div>
</template>
