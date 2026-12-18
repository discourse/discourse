import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { trackedArray } from "@ember/reactive/collections";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { extractError } from "discourse/lib/ajax-error";
import BadgeGrouping, {
  badgeGroupingDisplayName,
} from "discourse/models/badge-grouping";
import DBadgeButton from "discourse/ui-kit/d-badge-button";
import DButton from "discourse/ui-kit/d-button";
import DReorderableList from "discourse/ui-kit/d-reorderable-list";
import DReorderableListGroup from "discourse/ui-kit/d-reorderable-list-group";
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

class GroupingRow {
  @tracked name;
  @tracked editing = false;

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
}

/**
 * Spike: Recognition › Badges › Groupings. One screen for the groupings,
 * their order and the badges in each, after the documentation index editor.
 * Saving writes the groupings, then each moved badge, through today's
 * endpoints. Deleting a grouping moves its badges to Other.
 */
export default class AdminBadgeGroupings extends Component {
  @service toasts;

  @tracked error;
  @tracked saving = false;
  @tracked dirty = false;

  groupings = trackedArray(this.#rows());

  groupingLabel = (grouping) => grouping.label;
  badgeLabel = (badge) => badge.name;
  canRemove = (grouping) => !grouping.system;
  canMoveTo = (item, listId) =>
    item instanceof GroupingRow === (listId === GROUPINGS_LIST);

  get saveDisabled() {
    return !this.dirty || this.saving;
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

  #rowFor(listId) {
    return this.groupings.find((grouping) => grouping.key === listId);
  }

  <template>
    <div class="admin-badge-groupings">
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
              <div class="admin-badge-groupings__header">
                <controls.handle />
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
                <span class="admin-badge-groupings__count">
                  {{grouping.badges.length}}
                </span>
                {{#if controls.remove}}
                  <controls.remove />
                {{/if}}
              </div>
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
                  <badgeControls.handle />
                  <DBadgeButton @badge={{badge}} />
                </:row>
                <:empty>
                  <p class="admin-badge-groupings__empty">
                    {{i18n "admin.new_navigation.badge_groupings.empty"}}
                  </p>
                </:empty>
              </DReorderableList>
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
          @label="admin.badges.save"
        />
      </div>
    </div>
  </template>
}
