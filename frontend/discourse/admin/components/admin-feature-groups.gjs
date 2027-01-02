import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import AdminList from "discourse/admin/components/admin-list";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import { popupAjaxError } from "discourse/lib/ajax-error";
import discourseDebounce from "discourse/lib/debounce";
import { INPUT_DELAY } from "discourse/lib/environment";
import { applyQueryParams } from "discourse/lib/url";
import DButton from "discourse/ui-kit/d-button";
import DFilterControls from "discourse/ui-kit/d-filter-controls";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import DTableHeaderToggle from "discourse/ui-kit/d-table-header-toggle";
import { i18n } from "discourse-i18n";

const ALL_TYPES = "all";

/**
 * The badges of a group's kind. Each one that is also a type filter on the
 * server (`GroupDirectoryQuery::TYPE_FILTERS`) carries that type, so
 * clicking it filters the list the way `?type=` does.
 */
export function groupBadges(group) {
  const badges = [];

  if (group.automatic) {
    badges.push({ type: "automatic", label: i18n("groups.index.automatic") });
  } else if (group.public_admission) {
    badges.push({ type: "public", label: i18n("groups.index.public") });
  } else {
    badges.push({ type: "close", label: i18n("groups.index.closed") });
  }

  if (group.visibility_level > 1) {
    badges.push({ label: i18n("groups.index.private") });
  }

  if (group.allow_membership_requests && !group.public_admission) {
    badges.push({ label: i18n("admin.groups.list.join_requests") });
  }

  if (group.is_group_owner) {
    badges.push({ type: "owner", label: i18n("groups.index.is_group_owner") });
  } else if (group.is_group_user) {
    badges.push({ type: "my", label: i18n("groups.index.is_group_user") });
  }

  return badges;
}

/** The name the groups page shows: full name, else an automatic group's localized name. */
export function groupDisplayName(group) {
  return group.full_name || group.display_name || group.name;
}

/** The group's @name, when the shown name isn't already it. */
export function groupHandle(group) {
  return groupDisplayName(group) === group.name ? null : `@${group.name}`;
}

// Spike: Groups › All groups lists the groups in the shape of Data
// Explorer's and Reports' lists. Search, type and sort live in the tab's
// query params (filter, type, order, asc); username from the URL is passed on.
export default class AdminFeatureGroups extends Component {
  @service currentUser;
  @service router;
  @service store;

  @tracked groups = null;
  @tracked loading = false;
  @tracked filter = "";
  @tracked type = null;
  @tracked order = null;
  @tracked asc = null;

  #sequence = 0;

  constructor() {
    super(...arguments);
    const queryParams = this.args.queryParams ?? {};
    this.filter = queryParams.filter ?? "";
    this.type = queryParams.type ?? null;
    this.order = queryParams.order ?? null;
    this.asc = queryParams.asc ?? null;
  }

  get typeOptions() {
    return [
      { value: ALL_TYPES, label: i18n("groups.index.all") },
      ...(this.groups?.extras?.type_filters ?? []).map((type) => ({
        value: type,
        label: i18n(`groups.index.${type}_groups`),
      })),
    ];
  }

  // With a search or type, DFilterControls says there are no results.
  get isEmpty() {
    return !this.groups?.content.length && !this.filter && !this.type;
  }

  get isAscending() {
    return this.asc === true || this.asc === "true";
  }

  @action
  async load() {
    const sequence = ++this.#sequence;
    this.loading = true;
    try {
      const { username } = this.args.queryParams ?? {};
      const groups = await this.store.findAll("group", {
        filter: this.filter,
        type: this.type,
        ...(this.order && { order: this.order }),
        ...(this.asc && { asc: this.asc }),
        ...(username && { username }),
      });
      if (sequence === this.#sequence) {
        this.groups = groups;
      }
    } finally {
      if (sequence === this.#sequence) {
        this.loading = false;
      }
    }
  }

  async refresh() {
    try {
      await this.load();
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  async loadMore() {
    try {
      await this.groups?.loadMore();
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  onTextFilterChange(event) {
    discourseDebounce(this, this.#filter, event.target.value, INPUT_DELAY);
  }

  @action
  onTypeChange(type) {
    this.#setType(type === ALL_TYPES ? null : type);
  }

  @action
  filterByType(type, event) {
    event.preventDefault();
    this.#setType(type);
  }

  @action
  resetFilters() {
    this.filter = "";
    this.type = null;
    this.args.onChangeQueryParams?.({ filter: null, type: null });
    this.refresh();
  }

  @action
  updateSort(field, asc) {
    this.order = field;
    this.asc = asc ? "true" : null;
    this.args.onChangeQueryParams?.({ order: this.order, asc: this.asc });
    this.refresh();
  }

  @action
  typeHref(type) {
    return applyQueryParams(this.router.currentURL || "/admin/groups", {
      type,
    });
  }

  @action
  canManage(group) {
    return Boolean(group.can_admin_group || group.can_edit_group);
  }

  #filter(filter) {
    this.filter = filter;
    this.args.onChangeQueryParams?.({ filter: filter || null });
    this.refresh();
  }

  #setType(type) {
    this.type = type;
    this.args.onChangeQueryParams?.({ type });
    this.refresh();
  }

  <template>
    <DPageSubheader>
      <:actions as |actions|>
        {{#if this.currentUser.can_create_group}}
          <actions.Primary
            class="groups-header-new"
            @icon="plus"
            @label="admin.new_navigation.actions.add_group"
            @route="groups.new"
          />
        {{/if}}
      </:actions>
    </DPageSubheader>
    <AdminLoadedContent @load={{this.load}} @loaded={{this.groups}}>
      <DFilterControls
        @array={{this.groups.content}}
        @dropdownOptions={{this.typeOptions}}
        @dropdownValue={{if this.type this.type "all"}}
        @initialTextFilter={{this.filter}}
        @inputPlaceholder={{i18n "admin.groups.list.search_placeholder"}}
        @loading={{this.loading}}
        @noResultsMessage={{i18n "groups.index.empty"}}
        @onDropdownFilterChange={{this.onTypeChange}}
        @onResetFilters={{this.resetFilters}}
        @onTextFilterChange={{this.onTextFilterChange}}
      >
        <:content as |groups|>
          <AdminList
            class="admin-groups-list"
            @canLoadMore={{this.groups.canLoadMore}}
            @itemKey="name"
            @items={{groups}}
            @loadingMore={{this.groups.loadingMore}}
            @loadMore={{this.loadMore}}
            @rowClass="admin-groups-list__row"
          >
            <:head as |Header|>
              <Header>
                <DTableHeaderToggle
                  @asc={{this.isAscending}}
                  @automatic={{true}}
                  @field="name"
                  @labelKey="admin.groups.list.name"
                  @onToggle={{this.updateSort}}
                  @order={{this.order}}
                />
              </Header>
              <Header>
                <DTableHeaderToggle
                  @asc={{this.isAscending}}
                  @automatic={{true}}
                  @field="user_count"
                  @labelKey="admin.groups.list.members"
                  @onToggle={{this.updateSort}}
                  @order={{this.order}}
                />
              </Header>
              <Header />
            </:head>
            <:row as |group cell|>
              <cell.Overview
                @about={{if group.bio_excerpt (trustHTML group.bio_excerpt)}}
                @model={{group.name}}
                @name={{groupDisplayName group}}
                @route={{if
                  (this.canManage group)
                  "group.manage"
                  "group.members"
                }}
              >
                <:default>
                  {{#if (groupHandle group)}}
                    <div
                      class="d-table__overview-author admin-groups-list__handle"
                    >{{groupHandle group}}</div>
                  {{/if}}
                </:default>
                <:badges>
                  {{#each (groupBadges group) as |badge|}}
                    {{#if badge.type}}
                      <cell.Badge
                        class="admin-groups-list__type"
                        data-type={{badge.type}}
                        title={{i18n "admin.groups.list.filter_by_type"}}
                        @href={{this.typeHref badge.type}}
                        {{on "click" (fn this.filterByType badge.type)}}
                      >{{badge.label}}</cell.Badge>
                    {{else}}
                      <cell.Badge>{{badge.label}}</cell.Badge>
                    {{/if}}
                  {{/each}}
                </:badges>
              </cell.Overview>
              <cell.Detail
                class="admin-groups-list__members"
                @label={{i18n "admin.groups.list.members"}}
              >{{group.user_count}}</cell.Detail>
              <cell.Controls>
                {{#if (this.canManage group)}}
                  <DButton
                    class="btn-default btn-small admin-groups-list__manage"
                    @label="admin.groups.list.manage"
                    @route="group.manage"
                    @routeModels={{group.name}}
                  />
                {{/if}}
              </cell.Controls>
            </:row>
          </AdminList>
        </:content>
      </DFilterControls>
      {{#if this.isEmpty}}
        <p class="admin-groups-list__empty" role="status">
          {{i18n "groups.index.empty"}}
        </p>
      {{/if}}
    </AdminLoadedContent>
  </template>
}
