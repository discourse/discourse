import Component from "@glimmer/component";
import type { TemplateOnlyComponent } from "@ember/component/template-only";
import { assert } from "@ember/debug";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import willDestroy from "@ember/render-modifiers/modifiers/will-destroy";
import { cancel, schedule } from "@ember/runloop";
import type { ModifierLike } from "@glint/template";
import { modifier as createModifier } from "ember-modifier";
import DAsyncContent from "discourse/ui-kit/d-async-content";
import DButton from "discourse/ui-kit/d-button";
import DSkeleton from "discourse/ui-kit/d-skeleton";
import DVirtualList from "discourse/ui-kit/d-virtual-list";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import dRovingFocus, {
  type DRovingFocusApi,
} from "discourse/ui-kit/modifiers/d-roving-focus";
import type SelectHost from "discourse/ui-kit/select/-internals/coordinators/select-host";
import type { OptionsPresenter } from "discourse/ui-kit/select/-internals/coordinators/select-presenter-base";
import type { SelectConfig } from "discourse/ui-kit/select/-internals/engine/types";
import SelectOptionContent from "discourse/ui-kit/select/-internals/parts/select-option-content";
import SelectionStrip from "discourse/ui-kit/select/-internals/parts/selection-strip";
import {
  type SelectGroupInfo,
  type SelectHeldRow,
  type SelectLoadRequest,
  type SelectResolvedOption,
  type SelectRow,
  type SelectValue,
} from "discourse/ui-kit/select/select-engine";

/** Stands in for a host that doesn't measure its rows. */
const observeNothing = createModifier(() => {});

/** Registers only a rendered listbox, independently of loading and empty states. */
const registerListbox = createModifier(
  (
    element: HTMLElement,
    [register, controller]: [
      (element: HTMLElement | null) => void,
      HTMLElement | null | undefined,
    ]
  ) => {
    // Roving can seed before the deferred registration updates the input's rendered attributes.
    controller?.setAttribute("aria-controls", element.id);
    const registration = schedule("afterRender", () => register(element));
    return () => {
      if (controller?.getAttribute("aria-controls") === element.id) {
        controller.removeAttribute("aria-controls");
      }
      cancel(registration);
      schedule("afterRender", () => register(null));
    };
  }
);

/** The group a boundary row belongs to; the composer tags every boundary with one. */
function groupOf(row: SelectRow): SelectGroupInfo {
  assert("A group boundary row carries its group", row.group);
  return row.group;
}

interface LoadingListSignature {
  /** The component's arguments. */
  Args: {
    /** The host whose list is loading. */
    host: SelectHost;
    /** Whether the call site supplied a `:skeleton` block. */
    hasSkeletonBlock: boolean;
    /** Whether filler bars pad the list where its height is held. */
    fill?: boolean;
    /** The type hint the results will show, copied above the list where its height is held. */
    hint?: string;
  };
  /** The component's blocks. */
  Blocks: {
    /** Draws the call site's own loading rows. */
    skeleton: [];
  };
  /** The list element. */
  Element: HTMLUListElement;
}

/** Enough filler bars to cover the default list cap. */
const FILLERS = Array.from({ length: 16 }, (_, index) => index);

/** The list while rows are loading, or while hidden rows page on. */
const LoadingList: TemplateOnlyComponent<LoadingListSignature> = <template>
  {{#if @hint}}
    {{! Only holds the hint's place: the real hint is spoken once per opening, and a copy
      read out would repeat it on every reload. }}
    <div aria-hidden="true" class="d-select__type-hint-copy">{{@hint}}</div>
  {{/if}}
  <ul
    aria-busy="true"
    class="d-select__listbox --loading"
    ...attributes
    {{didInsert @host.feedback.loadingListShown}}
    {{willDestroy @host.feedback.loadingListGone}}
  >
    {{#if @host.engine.config.loadingStatus}}
      {{! Spoken through the announcer: a live region mounted with its text speaks
        unreliably. }}
      <li
        class="d-select__loading-status"
        {{didInsert @host.announcer.announceLoading}}
      >
        {{dIcon "spinner" class="d-select__pending-icon"}}
        <span>
          {{~@host.engine.text "loadingLabel"~}}
        </span>
      </li>
    {{/if}}
    {{! Placeholders, not options: a screen reader would list them as blank items. The loading
      state is said through aria-busy and the announcer. A call site's own skeleton keeps its
      content exposed. }}
    {{#each @host.feedback.skeletonRows key="key" as |row|}}
      <li
        aria-hidden={{unless @hasSkeletonBlock "true"}}
        class="d-select__skeleton"
        data-key={{row.key}}
        role="presentation"
      >
        {{#if @hasSkeletonBlock}}
          {{yield to="skeleton"}}
        {{else}}
          <DSkeleton @variant="text" />
        {{/if}}
      </li>
    {{/each}}
    {{#if (and @fill (not @hasSkeletonBlock))}}
      {{! Hidden by the stylesheet unless the list area is held. }}
      {{#each FILLERS}}
        <li
          aria-hidden="true"
          class="d-select__skeleton-filler"
          role="presentation"
        >
          <DSkeleton @variant="text" />
        </li>
      {{/each}}
    {{/if}}
  </ul>
</template>;

/** Live state yielded to a select's `:listHeader` and `:footer` blocks. */
export interface SelectPanelState {
  /** The text in the search field right now. */
  filter: string;
  /**
   * The search the visible results are for. While a new search loads, the previous results stay
   * on screen and this keeps naming their search until the new results arrive.
   */
  appliedFilter: string;
  /**
   * Whether results are loading: the first page, a new search, a reload or the next page. True
   * from the moment it starts (for a search, the keystroke), before any skeleton shows.
   */
  pending: boolean;
  /**
   * Whether skeleton rows stand in for the results: at once while the first page loads or every
   * loaded row is hidden, and once a new search runs past a short delay. While true, no results
   * are on screen and `appliedFilter` names the last search that finished.
   */
  showingSkeleton: boolean;
  /** Held values in selection order, or the single held value. */
  value: SelectValue;
  /** Whether anything is held. */
  hasValue: boolean;
  /** The whole result-set size, or `undefined` when a paginating source has not reported one. */
  total: number | undefined;
  /** How many results are loaded so far. */
  loadedCount: number;
  /** The selection cap, or `null` when uncapped. */
  maximum: number | null;
  /** The advisory selection minimum (`0` means none). */
  minimum: number;
  /** Whether the selection reached its cap. */
  atMaximum: boolean;
  /** Whether the selection is below its advisory minimum. */
  belowMinimum: boolean;
  /** How many more items may be added, or `undefined` when uncapped. */
  remaining: number | undefined;
}

/** Which of a select's blocks the call site supplied. */
export interface SelectBlocks {
  /** Whether the call site supplied an `:option` block. */
  option: boolean;
  /** Whether the call site supplied a `:selection` block. */
  selection: boolean;
  /** Whether the call site supplied an `:unresolved` block. */
  unresolved: boolean;
  /** Whether the call site supplied a `:groupHeader` block. */
  groupHeader: boolean;
  /** Whether the call site supplied a `:groupFooter` block. */
  groupFooter: boolean;
  /** Whether the call site supplied a `:skeleton` block. */
  skeleton: boolean;
  /** Whether the call site supplied an `:empty` block. */
  empty: boolean;
  /** Whether the call site supplied an `:error` block. */
  error: boolean;
  /** Whether the call site supplied a `:listHeader` block. */
  listHeader: boolean;
  /** Whether the call site supplied a `:footer` block. */
  footer: boolean;
}

interface SelectPanelSignature<State> {
  /** The component's arguments. */
  Args: {
    /** The host's engine, its helpers and its list loader. */
    host: SelectHost;
    /**
     * Whether a reload holds the list area: filler bars and a copy of the hint stand in, and the
     * real hint follows the search being typed rather than the rows on screen.
     */
    holdsLoading?: boolean;
    /** Which of the host's blocks the call site supplied. */
    blocks: SelectBlocks;
    /** Presentation state for the option list. */
    presenter: OptionsPresenter;
    /** Visible selection-limit text; omitted when the hint is hidden. */
    limitMessage?: string;
    /** Installs on each option row, for a host that measures them. */
    observeRow?: ModifierLike<{ Element: HTMLElement }>;
    /** Stable id for the selection-limit hint. */
    limitId: string;
    /** The held items' strip above the results, drawn while `show` is true. */
    strip?: {
      /** Whether the strip shows. */
      show: boolean;
      /** Focuses the host when the final held chip is removed. */
      focusFallback: () => void;
      /** Focuses a held chip by index. */
      focusStrip: (index: number) => boolean;
      /** Registers the held strip cursor with the host. */
      onRegisterRoving: (api: DRovingFocusApi | null) => void;
      /** Remeasures the results after the held strip changes size. */
      onResize: () => void;
    };
    /** Resolves held items through the host cache. */
    resolveSelection: (
      value: unknown,
      request?: SelectLoadRequest
    ) =>
      | readonly SelectHeldRow[]
      | Promise<readonly SelectHeldRow[] | undefined>
      | undefined;
    /** Returns navigation from the held strip to the query input. */
    returnToInput?: () => void;
    /** Whether held items are protected from removal. */
    locked: boolean;
    /** Controlled held values in selection order. */
    value?: SelectValue;
    /**
     * The element that keeps focus and drives `aria-activedescendant`: the query input or the
     * static trigger.
     */
    filterInput: HTMLElement | null;
    /** Suppresses an empty result state for an empty query. */
    hideEmptyQuery?: boolean;
    /** Preserves host focus when an option is pressed. */
    onOptionMousedown: (event: MouseEvent) => void;
    /** Reports listbox mounting and teardown to the host. */
    onRegisterListbox: (element: HTMLElement | null) => void;
    /** Registers the results cursor with the host. */
    onRegisterRoving?: (api: DRovingFocusApi | null) => void;
    /** Whether the panel reports its states; a change re-announces the visible hints. */
    reportsActive?: boolean;
    /** Whether the option list accepts multiple values. */
    multiple?: boolean;
    /** Accessible name for the option list. */
    label?: string;
    /** Ids of the elements naming the option list, used instead of `label`. */
    labelledBy?: string;
    /** Stable id of the rendered listbox. */
    listboxId: string;
    /** Explicit tab index for the option body. */
    tabIndex?: number;
    /** Host-built live state for the pinned header, the footer and the empty state. */
    state: State;
  };
  /** The call site's blocks, passed through. */
  Blocks: {
    /** Optional search field sharing this panel with its results. */
    field?: [];
    /** Custom option content. */
    option?: [
      /** The option the row shows, as the select resolved it. */ option: SelectResolvedOption,
      /** Resolved core and recipe config. */ config: SelectConfig,
    ];
    /** Custom groupHeader content. */
    groupHeader?: [
      /** The header's resolved option. */ option: SelectResolvedOption,
      /** Resolved core and recipe config. */ config: SelectConfig,
      /** The group the header belongs to. */ group: SelectGroupInfo,
    ];
    /** Custom groupFooter content. */
    groupFooter?: [
      /** The footer's resolved option, like the header's. */ option: SelectResolvedOption,
      /** Resolved core and recipe config. */ config: SelectConfig,
      /** The group the footer belongs to. */ group: SelectGroupInfo,
    ];
    /** Custom selection content. */
    selection?: [
      /** The held option, as the select resolved it. */ option: SelectResolvedOption,
      /** Resolved core and recipe config. */ config: SelectConfig,
    ];
    /** Custom unresolved content. */
    unresolved?: [
      /** The held option the select could not resolve. */ option: SelectResolvedOption,
      /** Resolved core and recipe config. */ config: SelectConfig,
    ];
    /** Custom skeleton content. */
    skeleton?: [];
    /** Custom empty content. */
    empty?: [
      /** Host-built live state. */ state: State,
      /** Resolved core and recipe config. */ config: SelectConfig,
    ];
    /** Custom source-error content. */
    error?: [
      /** The source rejection. */ error: Error,
      /** Reloads the source. */ retry: () => void,
    ];
    /** Pinned listHeader content outside the listbox. */
    listHeader?: [
      /** Host-built live state. */ state: State,
      /** Resolved core and recipe config. */ config: SelectConfig,
    ];
    /** Pinned footer content outside the listbox. */
    footer?: [
      /** Host-built live state. */ state: State,
      /** Resolved core and recipe config. */ config: SelectConfig,
    ];
  };
}

/** Shared panel siblings; the host owns their root and search input. */
export default class SelectPanel<State> extends Component<
  SelectPanelSignature<State>
> {
  /** The engine's resolved config, yielded to blocks. */
  get config(): SelectConfig {
    return this.args.host.engine.config;
  }

  /** The type hint a held reload copies above its skeleton, for the search being typed. */
  get heldHint(): string | undefined {
    if (this.args.holdsLoading) {
      return this.args.presenter.typeHint(this.args.host.engine.filter, true);
    }
    return undefined;
  }

  /** The host's row modifier, or one that does nothing. */
  get observeRow(): ModifierLike<{ Element: HTMLElement }> {
    return this.args.observeRow ?? observeNothing;
  }

  /**
   * The options' tabindex while the field drives the highlight. Keep it even though most browsers
   * behave the same without it: Firefox gives assistive technology an option's states as they were
   * when it rendered, so an option `aria-activedescendant` reaches later is never focusable there.
   * A screen reader then says no selected or not selected state while arrowing, and the current
   * value can't be told apart. A negative tabindex makes every option focusable from the start
   * without a tab stop, and a press on an option still keeps focus in the field. Roving focus sets
   * its own.
   *
   * @returns `"-1"` while the field drives the highlight, else nothing.
   */
  get optionTabIndex(): "-1" | undefined {
    return this.args.presenter.usesActiveRoving ? "-1" : undefined;
  }

  <template>
    {{yield to="field"}}
    {{#if @limitMessage}}
      {{! A pinned top zone (sibling of the list, above it), so the cap/floor hint never
        stacks with the footer or an error body. Only the announcer speaks it: a live region
        here would read it a second time. }}
      <div
        class="d-select__limit"
        id={{@limitId}}
        {{didInsert @host.announcer.announceLimitOnEntry @limitMessage}}
        {{didUpdate @host.announcer.announceLimit @limitMessage @reportsActive}}
      >
        {{@limitMessage}}
      </div>
    {{/if}}

    {{#if @strip.show}}
      <SelectionStrip
        @engine={{@host.engine}}
        @focusFallback={{@strip.focusFallback}}
        @focusStrip={{@strip.focusStrip}}
        @hasSelectionBlock={{@blocks.selection}}
        @hasUnresolvedBlock={{@blocks.unresolved}}
        @locked={{@locked}}
        @onRegisterRoving={{@strip.onRegisterRoving}}
        @onResize={{@strip.onResize}}
        @resolveSelection={{@resolveSelection}}
        @returnToInput={{@returnToInput}}
        @value={{@value}}
      >
        <:selection as |option|>
          {{~yield option this.config to="selection"~}}
        </:selection>
        <:unresolved as |option|>
          {{~yield option this.config to="unresolved"~}}
        </:unresolved>
      </SelectionStrip>
    {{/if}}

    {{#if @blocks.listHeader}}
      <div class="d-select__list-header">
        {{~yield @state this.config to="listHeader"~}}
      </div>
    {{/if}}

    {{#if @host.engine.belowMinChars}}
      {{! Below the minimum query length: no source call (no request, no skeleton flash), and
        the truthy-empty-array routing and stray create-row are sidestepped by not rendering the
        list at all. Not a live region: its count changes as the reader types, and the a11y
        service announces it once typing settles. The search that reaches the minimum mounts a
        new list, whose first request skips the debounce; accepted, see the README. }}
      {{#let
        (@host.engine.text
          "minChars" (hash count=@host.engine.remainingMinChars)
        )
        as |hint|
      }}
        {{#if hint}}
          <div
            class="d-select__min-chars"
            {{didInsert
              @host.announcer.announceMinCharsOnEntry
              @host.engine.remainingMinChars
            }}
            {{didUpdate
              @host.announcer.announceMinChars
              @host.engine.remainingMinChars
              @reportsActive
            }}
          >
            {{hint}}
          </div>
        {{/if}}
      {{/let}}
    {{else}}
      <DAsyncContent
        @asyncData={{@host.loadListContent}}
        @context={{@host.engine.loadContext}}
        @debounce={{@presenter.debounceFor}}
        @retainWhileReloading={{@host.feedback.retainRowsWhileReloading}}
      >
        <:loading>
          <LoadingList
            @fill={{@holdsLoading}}
            @hasSkeletonBlock={{@blocks.skeleton}}
            @hint={{this.heldHint}}
            @host={{@host}}
          >
            <:skeleton>
              {{yield to="skeleton"}}
            </:skeleton>
          </LoadingList>
        </:loading>

        <:content as |content|>
          {{#let
            (@host.listbox.buildListRows content.options content.filter)
            as |list|
          }}
            {{#if list.rows.length}}
              {{#unless @host.engine.atCapWithMore}}
                {{! Where a reload holds the list area, the hint leaves on the keystroke and
                  comes back only with rows it belongs to, never over a typed search's rows. }}
                {{#let
                  (@presenter.typeHint
                    (if
                      @holdsLoading
                      (or @host.engine.filter content.filter)
                      content.filter
                    )
                    true
                  )
                  as |hint|
                }}
                  {{#if hint}}
                    {{! Ahead of the listbox, which admits only options. Focus is already on the
              field or an option when it appears, so the a11y service speaks it. }}
                    <div
                      class="d-select__type-hint"
                      {{didInsert @host.announcer.announceTypeHint}}
                    >
                      {{hint}}
                    </div>
                  {{/if}}
                {{/let}}
              {{/unless}}

              {{! The controller (query input, or the desktop-static trigger div) keeps
          focus and drives the highlight via aria-activedescendant. Static in the
          mobile modal roves the tabindex through the options instead, since its
          out-of-modal trigger cannot be the controller. Where the cursor lands on
          open is the presenter's entry convention; re-seed when async lands. }}
              <DVirtualList
                {{! A reveal or re-query keeps its rows mounted, so aria-busy reports the
          fetch itself; the frontier skeleton is the sighted counterpart. }}
                aria-busy={{if @host.engine.serverPending "true" "false"}}
                aria-label={{unless @labelledBy @label}}
                aria-labelledby={{@labelledBy}}
                aria-multiselectable={{if @multiple "true"}}
                class="d-select__listbox"
                id={{@listboxId}}
                tabindex={{@tabIndex}}
                @as="ul"
                @estimateSize={{@host.listbox.estimateRowSize}}
                @initialAlign="center"
                {{! First render only, so it reveals the held value on open and never
            fights a reader who has scrolled. Centred rather than aligned to the top:
            a selection pinned to the first row hides the options around it, which are
            the reason the list was opened. }}
                @initialIndex={{@host.listbox.revealRowIndex list.rows}}
                @items={{list.rows}}
                @keepMounted={{@host.listbox.mountedRows list.rows}}
                @key="key"
                @onReachEnd={{@host.engine.revealMore}}
                @onRegisterApi={{@host.listbox.registerListboxApi}}
                @ownedRow={{true}}
                @role="listbox"
                @stickyCount={{list.stickyCount}}
                {{! Rows carry no tabindex under active roving, so a browser would make the
                  scroller a Tab stop. }}
                @viewportTabbable={{false}}
                {{! Keyed on engine.queryKey: the payload dirties on every page load, and a
                  reveal would scroll back to the top. }}
                {{didUpdate
                  @host.listbox.resetListScroll
                  @host.engine.queryKey
                }}
                {{registerListbox
                  @onRegisterListbox
                  (if @presenter.usesActiveRoving @filterInput)
                }}
                {{willDestroy @host.listbox.releaseListbox}}
                {{didInsert @host.feedback.recordRowCount list.rows.length}}
                {{didUpdate @host.feedback.recordRowCount list.rows.length}}
                {{! Keyed on the query too: a new query that returns the same rows must still be
                  announced. }}
                {{didInsert
                  @host.announcer.announceCountOnEntry
                  list.setSize
                  @host.engine.total
                  content.queryKey
                  list.selectedCount
                  content.filter
                }}
                {{didUpdate
                  @host.announcer.announceCount
                  list.setSize
                  @host.engine.total
                  content.queryKey
                  list.selectedCount
                  content.filter
                }}
                {{didUpdate
                  @host.announcer.announceReveal
                  @host.engine.serverPending
                  @host.announcer.revealDue
                }}
                {{didUpdate
                  @host.listbox.rearmEndAfterPage
                  @host.engine.canRevealMore
                }}
                {{dRovingFocus
                  focusStrategy=(if
                    @presenter.usesActiveRoving
                    "active-descendant"
                    "roving-tabindex"
                  )
                  controllerElement=(if
                    @presenter.usesActiveRoving @filterInput
                  )
                  disabledItems="focusable"
                  itemSelector="[role=option]"
                  itemsKey=(@presenter.rovingItemsKey list.rows)
                  resetKey=content.queryKey
                  logicalCount=list.navigableCount
                  onActivate=@host.listbox.activateElement
                  onActiveChange=@host.listbox.trackActiveOption
                  onJump=@host.listbox.handleJump
                  onRegisterApi=(or
                    @onRegisterRoving @host.listbox.registerListboxRoving
                  )
                  entryFocus=@presenter.entryFocus
                  typeAhead=@presenter.isStatic
                  wrap=@presenter.wrapsNavigation
                  fallbackSkipsMarked=@multiple
                }}
                {{@host.recoverRemovedFocus}}
                as |descriptor row|
              >
                {{#let (modifier row.place row.start row.index) as |place|}}
                  {{! A shrinking list can briefly yield an index with no item; render nothing
                    for it. }}
                  {{#if descriptor}}
                    {{#let (@host.listbox.optionRow descriptor) as |option|}}
                      {{#if option.flags.textBoundary}}
                        {{! A text header or footer: presentational, so it is skipped by roving
                  navigation and carries no option position. The hidden label
                  stays the description its group's options point at. }}
                        {{#let
                          (if
                            option.flags.groupFooter
                            @blocks.groupFooter
                            @blocks.groupHeader
                          )
                          as |hasBlock|
                        }}
                          <li
                            class={{if
                              option.flags.groupFooter
                              "d-select__group-footer"
                              "d-select__group-header"
                            }}
                            data-option-key={{option.key}}
                            role="presentation"
                            {{place}}
                            {{row.measure}}
                          >
                            {{#if hasBlock}}
                              {{#if option.flags.groupFooter}}
                                {{yield
                                  option.resolved
                                  this.config
                                  (groupOf option)
                                  to="groupFooter"
                                }}
                              {{else}}
                                {{yield
                                  option.resolved
                                  this.config
                                  (groupOf option)
                                  to="groupHeader"
                                }}
                              {{/if}}
                            {{/if}}
                            <span hidden={{hasBlock}} id={{option.boundaryId}}>
                              {{option.resolved.label}}
                            </span>
                          </li>
                        {{/let}}
                      {{else if option.flags.divider}}
                        <li
                          aria-hidden="true"
                          class="d-select__divider"
                          role="presentation"
                          {{place}}
                          {{row.measure}}
                        ></li>
                      {{else if option}}
                        <SelectOptionContent
                          aria-disabled={{if
                            (or @presenter.isLocked option.flags.disabled)
                            "true"
                          }}
                          aria-posinset={{option.posInSet}}
                          aria-setsize={{option.setSize}}
                          data-index={{row.index}}
                          data-logical-index={{option.logicalIndex}}
                          data-option-key={{option.key}}
                          tabindex={{this.optionTabIndex}}
                          @active={{eq
                            option.key
                            @host.listbox.activeOptionKey
                          }}
                          @describedBy={{option.groupDescribedBy}}
                          @descriptor={{option}}
                          @engine={{@host.engine}}
                          @icon={{if
                            (not
                              (or
                                (and
                                  option.flags.groupHeader @blocks.groupHeader
                                )
                                (and
                                  option.flags.groupFooter @blocks.groupFooter
                                )
                              )
                            )
                            (or
                              option.resolved.icon
                              (if option.flags.create "plus")
                            )
                          }}
                          @limitId={{if @limitMessage @limitId}}
                          @locked={{@presenter.isLocked}}
                          @stickyLast={{eq row.index list.lastStickyIndex}}
                          {{place}}
                          {{row.measure}}
                          {{this.observeRow}}
                          {{! Static in the mobile modal moves DOM focus into the list once its rows mount. }}
                          {{didInsert @host.listbox.focusModalEntry}}
                          {{! mousedown, not click: blur fires first, and keeping focus on the
                            controller stops it from closing the menu before the pick. }}
                          {{! eslint-disable-next-line ember/template-no-pointer-down-event-binding }}
                          {{on "mousedown" @onOptionMousedown}}
                        >
                          {{! A group's action row is drawn by its group block, never the option
                block. The drawing is hidden and the builder's label is the
                name, so the name never depends on what the block draws. }}
                          {{#if
                            (and option.flags.groupHeader @blocks.groupHeader)
                          }}
                            <span class="sr-only">
                              {{~option.resolved.label~}}
                            </span>
                            <span aria-hidden="true">
                              {{~yield
                                option.resolved
                                this.config
                                (groupOf option)
                                to="groupHeader"
                              ~}}
                            </span>
                          {{else if
                            (and option.flags.groupFooter @blocks.groupFooter)
                          }}
                            <span class="sr-only">
                              {{~option.resolved.label~}}
                            </span>
                            <span aria-hidden="true">
                              {{~yield
                                option.resolved
                                this.config
                                (groupOf option)
                                to="groupFooter"
                              ~}}
                            </span>
                          {{else if
                            (or
                              option.flags.groupHeader option.flags.groupFooter
                            )
                          }}
                            {{option.resolved.label}}
                          {{else if @blocks.option}}
                            {{yield option.resolved this.config to="option"}}
                          {{else if option.flags.create}}
                            {{@host.engine.text
                              "createOption"
                              (hash label=option.resolved.label)
                            }}
                          {{else}}
                            {{option.resolved.label}}
                          {{/if}}
                        </SelectOptionContent>
                      {{else}}
                        {{! Frontier placeholder for an in-flight reveal: presentation, no
              posinset, so pending rows never enter the option set. }}
                        <li
                          aria-hidden="true"
                          class="d-select__skeleton"
                          role="presentation"
                          {{place}}
                          {{row.measure}}
                        >
                          {{#if @blocks.skeleton}}
                            {{yield to="skeleton"}}
                          {{else}}
                            <DSkeleton @variant="text" />
                          {{/if}}
                        </li>
                      {{/if}}
                    {{/let}}
                  {{/if}}
                {{/let}}
              </DVirtualList>

            {{else if
              (or @host.engine.serverPending @host.engine.canRevealMore)
            }}
              {{! Every loaded row is hidden, as held values are with hideSelected, but more can
                load. With no list to scroll, this asks for the next page. The reveal limit stops
                a run of pages that add nothing. A new search after one that found nothing also
                shows loading rows at once. Keeping the message would claim the new search found
                nothing too. }}
              <LoadingList
                @fill={{@holdsLoading}}
                @hasSkeletonBlock={{@blocks.skeleton}}
                @hint={{this.heldHint}}
                @host={{@host}}
                {{didInsert @host.engine.revealMore}}
                {{didUpdate @host.engine.revealMore @host.engine.serverPending}}
              >
                <:skeleton>
                  {{yield to="skeleton"}}
                </:skeleton>
              </LoadingList>
            {{else if
              (and
                (not @host.engine.atCapWithMore)
                (or content.filter (not @hideEmptyQuery))
              )
            }}
              {{! Recorded here too, not only on the list: a query that found nothing is a
            rendered state with a row count of zero, and leaving the previous count
            standing would size the next reload's skeleton to a list that is gone. }}
              {{! didUpdate is needed because the node stays mounted across empty queries. Key on
                the resolved query, not the in-flight one. Not a live region: the text names the
                query. }}
              {{#let
                (or
                  (@presenter.typeHint content.filter)
                  (@host.engine.text "noResults" (hash query=content.filter))
                )
                as |noResults|
              }}
                <div
                  class="d-select__empty"
                  {{didInsert @host.feedback.recordRowCount 0}}
                  {{didInsert
                    @host.announcer.announceNoResults
                    content.queryKey
                  }}
                  {{didUpdate
                    @host.announcer.announceNoResults
                    content.queryKey
                  }}
                >
                  {{#if @blocks.empty}}
                    {{yield @state this.config to="empty"}}
                  {{else}}
                    {{noResults}}
                  {{/if}}
                </div>
              {{/let}}
            {{/if}}

            {{#if @host.engine.atCapWithMore}}
              {{#let (@host.engine.text "maxLoaded") as |narrow|}}
                {{#if narrow}}
                  {{! Sits outside the listbox, which admits only list items, and shows with or
                    without rows: held values hidden from the list may be all that loaded. The
                    text also goes through the a11y service because a live region announces
                    unreliably on the render that mounts it. }}
                  <div
                    class="d-select__narrow"
                    role={{unless (eq @reportsActive false) "status"}}
                    {{didInsert @host.announcer.announceNarrow}}
                    {{! A list that answers at once keeps the hint mounted across searches. }}
                    {{didUpdate
                      @host.announcer.announceNarrow
                      @host.engine.filter
                    }}
                  >
                    {{narrow}}
                  </div>
                {{/if}}
              {{/let}}
            {{/if}}
          {{/let}}
        </:content>

        <:error as |error|>
          {{! The wrapper stays ours so role=alert survives an :error block; the block gets
            reload for its own retry. An inserted role=status is not reliably spoken. }}
          <div
            class="d-select__error"
            role={{unless (eq @reportsActive false) "alert"}}
          >
            {{#if @blocks.error}}
              {{yield error @host.engine.reload to="error"}}
            {{else}}
              <span class="d-select__error-message">
                {{dIcon "triangle-exclamation"}}
                {{@host.engine.text "loadError"}}
              </span>
              {{#if @presenter.retryable}}
                <DButton
                  class="d-select__retry btn-flat"
                  @action={{@host.engine.reload}}
                  @translatedLabel={{@host.engine.text "retry"}}
                />
              {{/if}}
            {{/if}}
          </div>
        </:error>
      </DAsyncContent>
    {{/if}}
    {{#if @blocks.footer}}
      <div
        aria-label={{@host.engine.text "footerLabel"}}
        class="d-select__footer"
        role="group"
      >
        {{yield @state this.config to="footer"}}
      </div>
    {{/if}}
  </template>
}
