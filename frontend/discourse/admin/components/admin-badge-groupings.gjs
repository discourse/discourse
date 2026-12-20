import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { trackedArray } from "@ember/reactive/collections";
import { service } from "@ember/service";
import AdminBadgeForm from "discourse/admin/components/admin-badge-form";
import { ajax } from "discourse/lib/ajax";
import { extractError } from "discourse/lib/ajax-error";
import Badge from "discourse/models/badge";
import BadgeGrouping, {
  badgeGroupingDisplayName,
} from "discourse/models/badge-grouping";
import DBadgeButton from "discourse/ui-kit/d-badge-button";
import DButton from "discourse/ui-kit/d-button";
import DCollapseAllToggle from "discourse/ui-kit/d-collapse-all-toggle";
import DCollapseToggle from "discourse/ui-kit/d-collapse-toggle";
import DFilterControls from "discourse/ui-kit/d-filter-controls";
import DReorderableList from "discourse/ui-kit/d-reorderable-list";
import DReorderableListGroup from "discourse/ui-kit/d-reorderable-list-group";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dDragDwell from "discourse/ui-kit/modifiers/d-drag-dwell";
import { i18n } from "discourse-i18n";

const GROUPINGS_LIST = "groupings";
const OTHER_GROUPING_ID = 5;

let newGroupingKey = 0;

// Like the documentation index editor: member lists read their labels from
// the editor, so the outer list doesn't track its rows' arguments.
function editorGroup(group, editor) {
  return {
    ...group,
    registerMember(member) {
      return group.registerMember({
        ...member,
        listLabel: () => editor.listLabel(member.listId),
      });
    },
  };
}

const BadgeRow = <template>
  <div class="admin-badge-groupings__badge-row">
    {{yield}}
    <DButton
      class="btn-transparent admin-badge-groupings__badge-toggle"
      @action={{@onToggle}}
      @ariaExpanded={{@open}}
    >
      <DBadgeButton @badge={{@badge}} />
    </DButton>
  </div>
  {{#if @open}}
    <AdminBadgeForm
      class="admin-badge-groupings__form"
      @badge={{@badge}}
      @onCancel={{@onToggle}}
      @onDeleted={{@onDeleted}}
      @onSaved={{@onSaved}}
      @showHeader={{false}}
    />
  {{/if}}
</template>;

class GroupingRow {
  @tracked id;
  @tracked name;
  @tracked editing = false;
  @tracked collapsed = false;

  constructor({ id, name, system }, badges) {
    this.id = id;
    this.name = name;
    this.system = system;
    this.key = id ? `grouping-${id}` : `new-${++newGroupingKey}`;
    this.badges = trackedArray(badges);
  }

  get label() {
    return badgeGroupingDisplayName(this.name);
  }

  get bodyId() {
    return `admin-badge-groupings-${this.key}`;
  }
}

/**
 * Spike: Recognition › Badges. One screen for the badges, their groupings
 * and the order of the groupings, after the documentation index editor.
 * A badge opens its form in place; "New badge" adds one to a grouping.
 * Saving the groupings writes them, then each moved badge, through today's
 * endpoints. Deleting a grouping moves its badges to Other. While a filter
 * matches only some badges, they show as a flat list.
 */
export default class AdminBadgeGroupings extends Component {
  @service adminBadges;
  @service toasts;

  @tracked error;
  @tracked saving = false;
  @tracked dirty = false;
  @tracked openBadge;
  @tracked draft;

  groupings = trackedArray(this.#rows());

  groupingLabel = (grouping) => grouping.label;
  badgeLabel = (badge) => badge.name;
  canRemove = (grouping) => !grouping.system;
  canMoveTo = (item, listId) =>
    item instanceof GroupingRow === (listId === GROUPINGS_LIST);

  isFiltered = (filteredBadges) =>
    filteredBadges.length < (this.args.badges?.length ?? 0);

  isOpen = (badge) => this.openBadge === badge;

  hasDraftIn = (grouping) => this.draft?.grouping === grouping;

  canExpandForDrag = (grouping, { source, element }) =>
    grouping.collapsed && !source.element.contains(element);

  get searchableProps() {
    return ["name", "description"];
  }

  get saveDisabled() {
    return !this.dirty || this.saving;
  }

  get allExpanded() {
    return this.groupings.every((grouping) => !grouping.collapsed);
  }

  get other() {
    return (
      this.groupings.find((grouping) => grouping.id === OTHER_GROUPING_ID) ??
      this.groupings.find((grouping) => grouping.system)
    );
  }

  listLabel(listId) {
    return listId === GROUPINGS_LIST
      ? i18n("admin.badges.badge_groupings.modal_title")
      : this.#rowFor(listId)?.label;
  }

  // Badges have no order within a grouping, so only moves between lists count.
  @action
  move({ fromList, toList, proposedFromItems, proposedToItems }) {
    if (fromList === GROUPINGS_LIST) {
      this.groupings.splice(0, this.groupings.length, ...proposedToItems);
    } else if (fromList === toList) {
      return false;
    } else {
      const from = this.#rowFor(fromList).badges;
      const to = this.#rowFor(toList).badges;
      from.splice(0, from.length, ...proposedFromItems);
      to.splice(0, to.length, ...proposedToItems);
      this.#rowFor(toList).collapsed = false;
    }
    this.dirty = true;
  }

  @action
  add() {
    const row = new GroupingRow(
      { name: i18n("admin.badges.badge_grouping"), system: false },
      []
    );
    row.editing = true;
    this.groupings.push(row);
    this.dirty = true;
  }

  @action
  remove(grouping) {
    this.other?.badges.push(...grouping.badges);
    this.groupings.splice(this.groupings.indexOf(grouping), 1);
    this.dirty = true;
  }

  @action
  rename(grouping, event) {
    grouping.name = event.target.value;
    this.dirty = true;
  }

  @action
  setEditing(grouping, editing) {
    grouping.editing = editing;
  }

  @action
  toggleCollapsed(grouping) {
    grouping.collapsed = !grouping.collapsed;
  }

  @action
  expand(grouping) {
    grouping.collapsed = false;
  }

  @action
  toggleAll() {
    const collapse = this.allExpanded;
    this.groupings.forEach((grouping) => (grouping.collapsed = collapse));
  }

  @action
  toggleBadge(badge) {
    this.draft = null;
    this.openBadge = this.openBadge === badge ? null : badge;
  }

  @action
  addBadge(grouping) {
    grouping.collapsed = false;
    this.openBadge = null;
    this.draft = {
      grouping,
      badge: Badge.create({
        name: i18n("admin.badges.new_badge"),
        enabled: true,
        badge_type_id: this.adminBadges.badgeTypes[0]?.id,
        badge_grouping_id: grouping.id,
        trigger: this.adminBadges.badgeTriggers[0]?.id,
      }),
    };
  }

  @action
  closeDraft() {
    this.draft = null;
  }

  // A saved badge stays in its row, or moves if its grouping changed; a
  // new one joins its grouping.
  @action
  badgeSaved(badge) {
    const from = this.#rowWithBadge(badge);
    const row = from?.badges.find((other) => other.id === badge.id) ?? badge;
    const to = this.#rowForGroupingId(badge.badge_grouping_id) ?? from;

    if (from !== to) {
      from?.badges.splice(from.badges.indexOf(row), 1);
      to?.badges.push(row);
    }
    this.draft = null;
    this.openBadge = null;
  }

  @action
  badgeDeleted(badge) {
    const from = this.#rowWithBadge(badge);
    from?.badges.splice(
      from.badges.findIndex((other) => other.id === badge.id),
      1
    );
    this.draft = null;
    this.openBadge = null;
  }

  @action
  async save() {
    this.saving = true;
    this.error = null;
    try {
      const { badge_groupings: saved } = await ajax(
        "/admin/badges/badge_groupings",
        {
          type: "POST",
          data: {
            ids: this.groupings.map((grouping) => grouping.id ?? -1),
            names: this.groupings.map((grouping) => grouping.name),
          },
        }
      );
      this.groupings.forEach((grouping, index) => {
        grouping.id = saved[index].id;
        grouping.editing = false;
      });

      for (const grouping of this.groupings) {
        for (const badge of grouping.badges) {
          if (badge.badge_grouping_id !== grouping.id) {
            await ajax(`/admin/badges/${badge.id}`, {
              type: "PUT",
              data: { badge_grouping_id: grouping.id },
            });
            badge.badge_grouping_id = grouping.id;
          }
        }
      }

      this.args.onSaved?.(saved.map((json) => BadgeGrouping.create(json)));
      this.dirty = false;
      this.toasts.success({
        data: { message: i18n("admin.new_navigation.badge_groupings.saved") },
      });
    } catch (error) {
      this.error = extractError(error);
    } finally {
      this.saving = false;
    }
  }

  #rows() {
    const badges = this.args.badges ?? [];
    const groupings = this.args.groupings ?? [];
    const known = new Set(groupings.map((grouping) => grouping.id));
    const fallback =
      groupings.find((grouping) => grouping.id === OTHER_GROUPING_ID) ??
      groupings.at(-1);
    const groupingIdOf = (badge) =>
      known.has(badge.badge_grouping_id)
        ? badge.badge_grouping_id
        : fallback?.id;

    return groupings.map(
      (grouping) =>
        new GroupingRow(
          grouping,
          badges.filter((badge) => groupingIdOf(badge) === grouping.id)
        )
    );
  }

  #rowWithBadge(badge) {
    return badge.id == null
      ? null
      : this.groupings.find((grouping) =>
          grouping.badges.some((other) => other.id === badge.id)
        );
  }

  #rowForGroupingId(id) {
    return this.groupings.find((grouping) => grouping.id === id);
  }

  #rowFor(listId) {
    return this.groupings.find((grouping) => grouping.key === listId);
  }

  <template>
    <div class="admin-badge-groupings">
      <DFilterControls
        @array={{@badges}}
        @inputPlaceholder={{i18n "admin.badges.filter_placeholder"}}
        @noResultsMessage={{i18n "admin.badges.no_badges_found"}}
        @searchableProps={{this.searchableProps}}
        @textFilterQueryParam="filter"
      >
        <:actions>
          <DCollapseAllToggle
            class="admin-badge-groupings__toggle-all"
            @disabled={{not this.groupings.length}}
            @expanded={{this.allExpanded}}
            @onToggle={{this.toggleAll}}
          />
        </:actions>
        <:content as |filteredBadges|>
          {{#if (this.isFiltered filteredBadges)}}
            <div class="admin-badge-groupings__results">
              {{#each filteredBadges as |badge|}}
                <div class="admin-badge-groupings__badge">
                  <BadgeRow
                    @badge={{badge}}
                    @onDeleted={{this.badgeDeleted}}
                    @onSaved={{this.badgeSaved}}
                    @onToggle={{fn this.toggleBadge badge}}
                    @open={{this.isOpen badge}}
                  />
                </div>
              {{/each}}
            </div>
          {{else}}
            <DReorderableListGroup
              @canMoveTo={{this.canMoveTo}}
              @onMove={{this.move}}
              as |group|
            >
              {{#let (editorGroup group this) as |reorderGroup|}}
                <DReorderableList
                  class="admin-badge-groupings__list"
                  @controls="manual"
                  @group={{reorderGroup}}
                  @items={{this.groupings}}
                  @itemTag="div"
                  @key="key"
                  @label={{this.groupingLabel}}
                  @listId={{GROUPINGS_LIST}}
                  @listLabel={{i18n "admin.badges.badge_groupings.modal_title"}}
                  @onRemove={{this.remove}}
                  @removable={{this.canRemove}}
                  @rowClass="admin-badge-groupings__grouping"
                  @tag="div"
                >
                  <:row as |grouping controls|>
                    <div
                      class="admin-badge-groupings__header"
                      {{dDragDwell
                        types=reorderGroup.token
                        canDwell=(fn this.canExpandForDrag grouping)
                        onDwell=(fn this.expand grouping)
                      }}
                    >
                      <controls.handle />
                      <DCollapseToggle
                        class="admin-badge-groupings__collapse"
                        @collapsed={{grouping.collapsed}}
                        @controls={{grouping.bodyId}}
                        @label={{grouping.label}}
                        @onToggle={{fn this.toggleCollapsed grouping}}
                      />
                      {{#if grouping.editing}}
                        <input
                          aria-label={{i18n
                            "admin.new_navigation.badge_groupings.rename"
                            name=grouping.label
                          }}
                          class="admin-badge-groupings__name-input"
                          type="text"
                          value={{grouping.name}}
                          {{on "input" (fn this.rename grouping)}}
                        />
                        <DButton
                          class="btn-flat admin-badge-groupings__done"
                          @action={{fn this.setEditing grouping false}}
                          @icon="check"
                          @title="admin.new_navigation.badge_groupings.done"
                        />
                      {{else}}
                        <h3
                          class="admin-badge-groupings__name"
                        >{{grouping.label}}</h3>
                        {{#unless grouping.system}}
                          <DButton
                            class="btn-flat admin-badge-groupings__rename"
                            @action={{fn this.setEditing grouping true}}
                            @icon="pencil"
                            @translatedTitle={{i18n
                              "admin.new_navigation.badge_groupings.rename"
                              name=grouping.label
                            }}
                          />
                        {{/unless}}
                      {{/if}}
                      {{#if grouping.id}}
                        <DButton
                          class="btn-flat btn-small admin-badge-groupings__new-badge"
                          @action={{fn this.addBadge grouping}}
                          @icon="plus"
                          @label="admin.badges.new"
                        />
                      {{/if}}
                      <span class="admin-badge-groupings__count">
                        {{grouping.badges.length}}
                      </span>
                      {{#if controls.remove}}
                        <controls.remove />
                      {{/if}}
                    </div>
                    {{! Collapsed lists stay rendered as move destinations. }}
                    <div
                      aria-hidden={{if grouping.collapsed "true"}}
                      class={{dConcatClass
                        "admin-badge-groupings__body"
                        (if grouping.collapsed "--collapsed")
                      }}
                      id={{grouping.bodyId}}
                    >
                      <DReorderableList
                        class="admin-badge-groupings__badges"
                        @controls="manual"
                        @group={{reorderGroup}}
                        @items={{grouping.badges}}
                        @itemTag="div"
                        @key="id"
                        @label={{this.badgeLabel}}
                        @listId={{grouping.key}}
                        @listLabel={{grouping.label}}
                        @rowClass="admin-badge-groupings__badge"
                        @tag="div"
                      >
                        <:row as |badge badgeControls|>
                          <BadgeRow
                            @badge={{badge}}
                            @onDeleted={{this.badgeDeleted}}
                            @onSaved={{this.badgeSaved}}
                            @onToggle={{fn this.toggleBadge badge}}
                            @open={{this.isOpen badge}}
                          >
                            <badgeControls.handle />
                          </BadgeRow>
                        </:row>
                        <:empty>
                          <p class="admin-badge-groupings__empty">
                            {{i18n
                              "admin.new_navigation.badge_groupings.empty"
                            }}
                          </p>
                        </:empty>
                      </DReorderableList>
                      {{#if (this.hasDraftIn grouping)}}
                        <AdminBadgeForm
                          class="admin-badge-groupings__form admin-badge-groupings__draft"
                          @badge={{this.draft.badge}}
                          @onCancel={{this.closeDraft}}
                          @onDeleted={{this.closeDraft}}
                          @onSaved={{this.badgeSaved}}
                          @showHeader={{false}}
                        />
                      {{/if}}
                    </div>
                  </:row>
                </DReorderableList>
              {{/let}}
            </DReorderableListGroup>

            {{#if this.error}}
              <div
                class="alert alert-error admin-badge-groupings__error"
                role="alert"
              >
                {{this.error}}
              </div>
            {{/if}}

            <div class="admin-badge-groupings__actions">
              <DButton
                class="btn-default admin-badge-groupings__add"
                @action={{this.add}}
                @icon="plus"
                @label="admin.new_navigation.badge_groupings.add"
              />
              <DButton
                class="btn-primary admin-badge-groupings__save"
                @action={{this.save}}
                @disabled={{this.saveDisabled}}
                @isLoading={{this.saving}}
                @label="admin.new_navigation.badge_groupings.save"
              />
            </div>
          {{/if}}
        </:content>
      </DFilterControls>
    </div>
  </template>
}
