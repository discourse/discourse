import DReorderableList, {
  type ReorderableDestination,
  type ReorderableGroupApi,
  type ReorderableGroupMember,
  type ReorderableMenuAction,
  type ReorderableMove,
  type ReorderableRowApi,
} from "discourse/ui-kit/d-reorderable-list";
import DReorderableListGroup from "discourse/ui-kit/d-reorderable-list-group";

interface Section {
  id: string;
  name: string;
}

declare const sections: Section[];
declare function applyMove(move: ReorderableMove<Section>): void;
declare function canMoveTo(section: Section, listId: string): boolean;
declare function destinationTree(
  listIds: readonly string[]
): ReorderableDestination[];
declare function label(section: Section): string;
declare function movable(section: Section): boolean;
declare function menuActions(
  section: Section
): readonly ReorderableMenuAction[] | undefined;
declare function removeSection(section: Section, index: number): void;
declare const group: ReorderableGroupApi;

// The interfaces are re-exported from the component's own module path,
// which is the only thing keeping the group's `import type` working. Nothing
// else in the repo pins that, so these two lines are the guard.
declare const member: ReorderableGroupMember;
declare const rowApi: ReorderableRowApi;
declare const someMove: ReorderableMove;

const usesNamedExports: string = [
  member.listId,
  someMove.fromList,
  rowApi.index.toString(),
].join("");

const Test = <template>
  {{! The minimum: items, a label, and somewhere to report the move }}
  <DReorderableList @items={{sections}} @label={{label}} @onMove={{applyMove}}>
    <:row as |section|>
      <span>{{section.name}}</span>
    </:row>
  </DReorderableList>

  {{! The row block yields the item first, then its controls }}
  <DReorderableList
    @items={{sections}}
    @key="id"
    @label={{label}}
    @menuActions={{menuActions}}
    @menuOnly={{movable}}
    @movable={{movable}}
    @onMove={{applyMove}}
    @onRemove={{removeSection}}
    @removeIcon="trash-can"
  >
    <:row as |section controls|>
      <span>{{section.name}} {{controls.index}}</span>
    </:row>
  </DReorderableList>

  {{! Manual placement yields the pre-wired controls on the same block param }}
  <DReorderableList
    @controls="manual"
    @items={{sections}}
    @key="id"
    @label={{label}}
    @onMove={{applyMove}}
    @onRemove={{removeSection}}
  >
    <:row as |section controls|>
      <controls.handle />
      <span>{{section.name}}</span>
      {{! Manual mode lets the yielded remove control take its own buttonClass }}
      {{#if controls.remove}}
        <controls.remove @buttonClass="btn-default" />
      {{/if}}
    </:row>
  </DReorderableList>

  {{! The optional blocks, and the shell arguments that retag the elements }}
  <DReorderableList
    class="styled"
    @allowCreate={{true}}
    @items={{sections}}
    @itemTag="tr"
    @key="id"
    @label={{label}}
    @onMove={{applyMove}}
    @tag="tbody"
  >
    <:hint>Drag to reorder</:hint>
    <:header>Sections</:header>
    <:row as |section|>
      <td>{{section.name}}</td>
    </:row>
    <:empty>Nothing yet</:empty>
  </DReorderableList>

  {{! A custom create block, holding the handle's place }}
  <DReorderableList
    @allowCreate={{true}}
    @items={{sections}}
    @label={{label}}
    @onMove={{applyMove}}
  >
    <:row as |section|>{{section.name}}</:row>
    <:create as |create|>
      <li><create.handleSlot />New section</li>
    </:create>
  </DReorderableList>

  {{! A member list routes its moves through the group instead }}
  <DReorderableListGroup
    @canMoveTo={{canMoveTo}}
    @destinationTree={{destinationTree}}
    @onMove={{applyMove}}
    as |groupApi|
  >
    <DReorderableList
      @group={{groupApi}}
      @items={{sections}}
      @key="id"
      @label={{label}}
      @listId="primary"
      @listLabel="Primary"
    >
      <:row as |section|>
        <span>{{section.name}}</span>
      </:row>
    </DReorderableList>
  </DReorderableListGroup>

  {{! A group API obtained elsewhere satisfies the same argument }}
  <DReorderableList
    @group={{group}}
    @items={{sections}}
    @key="id"
    @label={{label}}
    @listId="secondary"
  >
    <:row as |section|>
      <span>{{section.name}}</span>
    </:row>
  </DReorderableList>
</template>;

export { Test, usesNamedExports };
