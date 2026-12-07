import Component from "@glimmer/component";
import type { TemplateOnlyComponent } from "@ember/component/template-only";
import { assert } from "@ember/debug";
import { hash } from "@ember/helper";
import { on } from "@ember/modifier";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import willDestroy from "@ember/render-modifiers/modifiers/will-destroy";
import { cancel, schedule } from "@ember/runloop";
import { modifier as createModifier } from "ember-modifier";
import DAsyncContent from "discourse/ui-kit/d-async-content";
import DButton from "discourse/ui-kit/d-button";
import DSkeleton from "discourse/ui-kit/d-skeleton";
import DVirtualList from "discourse/ui-kit/d-virtual-list";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import dRovingFocus, {
  type DRovingFocusApi,
} from "discourse/ui-kit/modifiers/d-roving-focus";
import type LoadFeedbackTracker from "discourse/ui-kit/select/-internals/coordinators/load-feedback";
import type SelectAnnouncer from "discourse/ui-kit/select/-internals/coordinators/select-announcer";
import type { OptionsPresenter } from "discourse/ui-kit/select/-internals/coordinators/select-presenter-base";
import type WindowedListCoordinator from "discourse/ui-kit/select/-internals/coordinators/windowed-list-coordinator";
import type { SelectConfig } from "discourse/ui-kit/select/-internals/engine/customizations";
import SelectOptionContent from "discourse/ui-kit/select/-internals/parts/select-option-content";
import SelectionStrip from "discourse/ui-kit/select/-internals/parts/selection-strip";
import SelectEngine, {
  type SelectGroupInfo,
  SelectHeldRow,
  SelectLoadRequest,
  type SelectOption,
  type SelectResolvedOption,
  type SelectRow,
  SelectValue,
} from "discourse/ui-kit/select/select-engine";

export interface SelectListContent {
  /** Loader inputs for these displayed rows, retained independently of the next request. */
  context?: Readonly<Record<string, unknown>>;
  options: SelectOption[];
  /** The filter that produced these rows, retained with them for create checks during a reload. */
  readonly filter: string;
  /**
   * The query these rows answer, captured when the load resolved. `@retainWhileReloading` keeps
   * the previous rows mounted while a new query is in flight, so `engine.queryKey` is the query
   * being *asked* while this is the query being *shown*. They differ for the whole debounce
   * plus fetch. Anything reacting to "the results changed" has to key on this one.
   */
  query: string;
}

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
  Args: {
    engine: SelectEngine;
    feedback: LoadFeedbackTracker;
    hasSkeletonBlock: boolean;
  };
  Blocks: { skeleton: [] };
}

/** The list while rows are loading, or while a paste resolves. */
const LoadingList: TemplateOnlyComponent<LoadingListSignature> = <template>
  {{! The skeleton scrolls itself, and its rows are inert placeholders, so it would be
  adopted as a tab stop by a browser with keyboard-focusable scrollers — a stop onto
  nothing, in a panel the reader is still waiting on. }}
  <ul
    aria-busy="true"
    class="d-select__listbox d-select__listbox--loading"
    tabindex="-1"
  >
    {{#if @engine.config.loadingStatus}}
      <li class="d-select__loading-status" role="status">
        {{dIcon "spinner" class="d-select__pending-icon"}}
        <span>
          {{~@engine.text "loadingLabel"~}}
        </span>
      </li>
    {{/if}}
    {{#each @feedback.skeletonRows key="key" as |row|}}
      <li class="d-select__skeleton" data-key={{row.key}}>
        {{#if @hasSkeletonBlock}}
          {{yield to="skeleton"}}
        {{else}}
          <DSkeleton @variant="text" />
        {{/if}}
      </li>
    {{/each}}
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
  query: string;
  /**
   * Whether results are loading: a new search, a reload or the next page. True from the moment
   * it starts (for a search, the keystroke), before any skeleton shows.
   */
  pending: boolean;
  /**
   * Whether skeleton rows stand in for the results, which happens once a search or the first
   * load runs past a short delay. While true, no results are on screen and `query` names the
   * last search that finished.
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

interface SelectPanelSignature<State> {
  Args: {
    /** The headless selection engine. */
    engine: SelectEngine;
    /** Presentation state for the option list. */
    presenter: OptionsPresenter;
    /** Loading feedback shared with the host. */
    feedback: LoadFeedbackTracker;
    /** The list controller shared with the host. */
    listbox: WindowedListCoordinator;
    /** Screen-reader announcements shared with the host. */
    announcer: SelectAnnouncer;
    /** Visible selection-limit text; omitted when the hint is hidden. */
    limitMessage?: string;
    /** Stable id for the selection-limit hint. */
    limitId: string;
    /** Live-region role for the selection-limit hint; omitted while it should stay quiet. */
    hintRole?: "status";
    /** Whether to render held items above the results. */
    showSelectionStrip?: boolean;
    /** Focuses the host when the final held chip is removed. */
    focusFallback: () => void;
    /** Focuses a held chip by index. */
    focusStrip: (index: number) => boolean;
    /** Registers the held strip cursor with the host. */
    onRegisterStripRoving: (api: DRovingFocusApi | null) => void;
    /** Remeasures the results after the held strip changes size. */
    onStripResize: () => void;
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
    /** Whether the host is ready to render the option source. */
    renderOptions?: boolean;
    /** The host input controlling active-descendant focus. */
    filterInput: HTMLElement | null;
    /** Loads options while preserving host-specific resolved-query state. */
    loadListContent: (
      context: unknown,
      request?: SelectLoadRequest
    ) => SelectListContent | Promise<SelectListContent>;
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
    /** Whether the host supplies the item block. */
    hasOptionBlock: boolean;
    /** Whether the host supplies the groupHeader block. */
    hasGroupHeaderBlock: boolean;
    /** Whether the host supplies the groupFooter block. */
    hasGroupFooterBlock: boolean;
    /** Whether the host supplies the skeleton block. */
    hasSkeletonBlock: boolean;
    /** Whether the host supplies the selection block. */
    hasSelectionBlock: boolean;
    /** Whether the host supplies the unresolved block. */
    hasUnresolvedBlock: boolean;
    /** Whether the host supplies the empty block. */
    hasEmptyBlock: boolean;
    /** Whether the host supplies the error block. */
    hasErrorBlock: boolean;
    /** Whether the host supplies the listHeader block. */
    hasListHeaderBlock: boolean;
    /** Whether the host supplies the footer block. */
    hasFooterBlock: boolean;
    /** Host-built live state for the pinned header, the footer and the empty state. */
    state: State;
  };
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
      /** The header's resolved option: the action option, or one carrying the text's label. */ option: SelectResolvedOption,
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
  get config(): SelectConfig {
    return this.args.engine.config;
  }

  <template>
    {{yield to="field"}}
    {{#if @limitMessage}}
      {{! A pinned top zone (sibling of the list, above it), so the cap/floor hint never
        stacks with the footer or an error body. Announced through the a11y service (a mounted
        live region speaks unreliably); the node stays a status region for sighted users. }}
      <div
        class="d-select__limit"
        id={{@limitId}}
        role={{@hintRole}}
        {{didInsert @announcer.announceLimitOnEntry @limitMessage}}
        {{didUpdate @announcer.announceLimit @limitMessage @reportsActive}}
      >
        {{@limitMessage}}
      </div>
    {{/if}}

    {{#if @showSelectionStrip}}
      <SelectionStrip
        @engine={{@engine}}
        @focusFallback={{@focusFallback}}
        @focusStrip={{@focusStrip}}
        @hasSelectionBlock={{@hasSelectionBlock}}
        @hasUnresolvedBlock={{@hasUnresolvedBlock}}
        @locked={{@locked}}
        @onRegisterRoving={{@onRegisterStripRoving}}
        @onResize={{@onStripResize}}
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

    {{#if @hasListHeaderBlock}}
      <div class="d-select__list-header">
        {{~yield @state this.config to="listHeader"~}}
      </div>
    {{/if}}

    {{#if @engine.belowMinChars}}
      {{! Below the minimum query length: no source call (no request, no skeleton flash), and
        the truthy-empty-array routing and stray create-row are sidestepped by not rendering the
        list at all. Not a live region: its count changes as the reader types, and the a11y
        service announces it once typing settles. }}
      {{#let
        (@engine.text "minChars" (hash count=@engine.remainingMinChars))
        as |hint|
      }}
        {{#if hint}}
          <div
            class="d-select__min-chars"
            {{didInsert
              @announcer.announceMinCharsOnEntry
              @engine.remainingMinChars
            }}
            {{didUpdate
              @announcer.announceMinChars
              @engine.remainingMinChars
              @reportsActive
            }}
          >
            {{hint}}
          </div>
        {{/if}}
      {{/let}}
    {{else if @renderOptions}}
      {{#if @engine.pastePending}}
        <LoadingList
          @engine={{@engine}}
          @feedback={{@feedback}}
          @hasSkeletonBlock={{@hasSkeletonBlock}}
        >
          <:skeleton>
            {{yield to="skeleton"}}
          </:skeleton>
        </LoadingList>
      {{else}}
        <DAsyncContent
          @asyncData={{@loadListContent}}
          @context={{@engine.loadContext}}
          @debounce={{@presenter.debounceFor}}
          @retainWhileReloading={{@feedback.retainRowsWhileReloading}}
        >
          <:loading>
            <LoadingList
              @engine={{@engine}}
              @feedback={{@feedback}}
              @hasSkeletonBlock={{@hasSkeletonBlock}}
            >
              <:skeleton>
                {{yield to="skeleton"}}
              </:skeleton>
            </LoadingList>
          </:loading>

          <:content as |content|>
            {{#let
              (@listbox.buildListRows content.options content.filter)
              as |items|
            }}
              {{#if items.length}}
                {{#unless @engine.atCapWithMore}}
                  {{#let (@presenter.typeHint content.filter true) as |hint|}}
                    {{#if hint}}
                      {{! Ahead of the listbox, which admits only options. Focus is already on the
              field or an option when it appears, so the a11y service speaks it. }}
                      <div
                        class="d-select__type-hint"
                        {{didInsert @announcer.announceTypeHint}}
                      >
                        {{hint}}
                      </div>
                    {{/if}}
                  {{/let}}
                {{/unless}}

                {{! The resolved query is a key as much as an argument: a query that lands
          on the rows it already had changes neither count, so without it this never
          re-runs and a reader typing on hears nothing at all. }}
                {{! The controller (query input, or the desktop-static trigger div) keeps
          focus and drives the highlight via aria-activedescendant. Static in the
          mobile modal roves the tabindex through the options instead, since its
          out-of-modal trigger cannot be the controller. Where the cursor lands on
          open is the presenter's entry convention; re-seed when async lands. }}
                <DVirtualList
                  {{! A reveal or re-query keeps its rows mounted, so aria-busy reports the
          fetch itself; the frontier skeleton is the sighted counterpart. }}
                  aria-busy={{if @engine.serverPending "true" "false"}}
                  aria-label={{unless @labelledBy @label}}
                  aria-labelledby={{@labelledBy}}
                  aria-multiselectable={{if @multiple "true"}}
                  class="d-select__listbox"
                  id={{@listboxId}}
                  tabindex={{@tabIndex}}
                  @as="ul"
                  @estimateSize={{@listbox.estimateRowSize}}
                  @initialAlign="center"
                  {{! First render only, so it reveals the held value on open and never
            fights a reader who has scrolled. Centred rather than aligned to the top:
            a selection pinned to the first row hides the options around it, which are
            the reason the list was opened. }}
                  @initialIndex={{@listbox.revealRowIndex items}}
                  @items={{items}}
                  @keepMounted={{@listbox.mountedRows items}}
                  @key="key"
                  @onReachEnd={{@engine.revealMore}}
                  @onRegisterApi={{@listbox.registerListboxApi}}
                  @ownedRow={{true}}
                  @role="listbox"
                  @stickyCount={{@listbox.stickyCount items}}
                  {{! The options are reached with the arrow keys from the combobox controller, so the
            scroll viewport must not also be a tab stop: in active roving mode the rows carry no
            tabindex, which is exactly the shape a browser adopts the scroller for, and it would
            land the reader on a wrapper with nothing to do. This is also what lets the panel's
            own Tab handling enumerate its tab stops truthfully — an adopted scroller reports
            a tabIndex of -1 and matches no focusable selector, so it is invisible to any such
            enumeration while still consuming a Tab press. }}
                  @viewportTabbable={{false}}
                  {{! Keyed on the engine's query, not the resolved payload's. This
          modifier does no value comparison; it re-runs whenever a tag it consumed
          is dirtied, and reading the payload entangles the async resolution itself,
          which dirties on every load. Keyed that way a reveal counts as a change and
          throws the reader back to row one at the moment they scrolled for more. The
          filter and reload nonce dirty only on a real query change. }}
                  {{didUpdate @listbox.resetListScroll @engine.queryKey}}
                  {{registerListbox
                    @onRegisterListbox
                    (if @presenter.usesActiveRoving @filterInput)
                  }}
                  {{willDestroy @listbox.releaseListbox}}
                  {{didInsert @feedback.recordRowCount items.length}}
                  {{didUpdate @feedback.recordRowCount items.length}}
                  {{didInsert
                    @announcer.announceCountOnEntry
                    (@listbox.setSizeOf items)
                    @engine.total
                    content.query
                    (@listbox.selectedCountOf items)
                    content.filter
                  }}
                  {{didUpdate
                    @announcer.announceCount
                    (@listbox.setSizeOf items)
                    @engine.total
                    content.query
                    (@listbox.selectedCountOf items)
                    content.filter
                  }}
                  {{didUpdate
                    @announcer.announceReveal
                    @engine.serverPending
                    @announcer.revealDue
                  }}
                  {{didUpdate @listbox.rearmEndAfterPage @engine.serverPending}}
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
                    itemsKey=(@presenter.rovingItemsKey items)
                    resetKey=content.query
                    logicalCount=(@listbox.navigableCount items)
                    onActivate=@listbox.activateElement
                    onActiveChange=@listbox.trackActiveOption
                    onJump=@listbox.handleJump
                    onRegisterApi=(or
                      @onRegisterRoving @listbox.registerListboxRoving
                    )
                    entryFocus=@presenter.entryFocus
                    typeAhead=@presenter.isStatic
                    wrap=@presenter.wrapsNavigation
                    fallbackSkipsMarked=@multiple
                  }}
                  as |descriptor row|
                >
                  {{#let (modifier row.place row.start row.index) as |place|}}
                    {{! A windowed list can yield a row whose backing item briefly does not
            exist: when the items array shrinks, the virtualizer's last published
            window still references the old indices until it re-flushes. Render
            nothing for that transient slot rather than dereferencing an absent
            descriptor. }}
                    {{#if descriptor}}
                      {{#let (@listbox.optionRow descriptor) as |option|}}
                        {{#if option.flags.textBoundary}}
                          {{! A text header or footer: presentational, so it is skipped by roving
                  navigation and carries no option position. The hidden label
                  stays the description its group's options point at. }}
                          {{#let
                            (if
                              option.flags.groupFooter
                              @hasGroupFooterBlock
                              @hasGroupHeaderBlock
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
                              <span
                                hidden={{hasBlock}}
                                id={{option.boundaryId}}
                              >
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
                            @active={{eq option.key @listbox.activeOptionKey}}
                            @describedBy={{option.groupDescribedBy}}
                            @descriptor={{option}}
                            @engine={{@engine}}
                            @icon={{if
                              (not
                                (or
                                  (and
                                    option.flags.groupHeader
                                    @hasGroupHeaderBlock
                                  )
                                  (and
                                    option.flags.groupFooter
                                    @hasGroupFooterBlock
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
                            @stickyLast={{@listbox.isLastSticky
                              items
                              row.index
                            }}
                            {{place}}
                            {{row.measure}}
                            {{! Static in the mobile modal moves DOM focus into the list once its rows mount. }}
                            {{didInsert @listbox.focusModalEntry}}
                            {{! Keep focus in the trigger input on pointer-select so the input
                does not blur-close the menu before the click resolves (needed for
                action rows, which keep the menu open). mousedown is required:
                blur fires before click; the handler no-ops for non-typeahead. }}
                            {{! eslint-disable-next-line ember/template-no-pointer-down-event-binding }}
                            {{on "mousedown" @onOptionMousedown}}
                          >
                            {{! A group's action row is drawn by its group block, never the option
                block. The drawing is hidden and the builder's label is the
                name, so the name never depends on what the block draws. }}
                            {{#if
                              (and
                                option.flags.groupHeader @hasGroupHeaderBlock
                              )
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
                              (and
                                option.flags.groupFooter @hasGroupFooterBlock
                              )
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
                                option.flags.groupHeader
                                option.flags.groupFooter
                              )
                            }}
                              {{option.resolved.label}}
                            {{else if @hasOptionBlock}}
                              {{yield option.resolved this.config to="option"}}
                            {{else if option.flags.create}}
                              {{@engine.text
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
                            {{#if @hasSkeletonBlock}}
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

                {{#if @engine.atCapWithMore}}
                  {{#let (@engine.text "maxLoaded") as |narrow|}}
                    {{#if narrow}}
                      {{! Sits outside the listbox, which admits only list items. The text also
              goes through the a11y service because a live region announces unreliably on
              the render that mounts it. }}
                      <div
                        class="d-select__narrow"
                        role={{unless (eq @reportsActive false) "status"}}
                        {{didInsert @announcer.announceNarrow}}
                      >
                        {{narrow}}
                      </div>
                    {{/if}}
                  {{/let}}
                {{/if}}
              {{else if (or content.filter (not @hideEmptyQuery))}}
                {{! Recorded here too, not only on the list: a query that found nothing is a
            rendered state with a row count of zero, and leaving the previous count
            standing would size the next reload's skeleton to a list that is gone. }}
                {{! The update hook is load-bearing, not belt-and-braces. The async content
            wrapper reports the same render mode for both the resolved and the
            retained-pending phase, so Glimmer keeps this node mounted across two
            successive empty queries — an insert-only announcement would report the
            first and then stay silent for the rest of the session.

            Keyed on the resolved query, never the engine query, which advances on
            a keystroke or reload. That would report an empty result for a query still in
            flight, over rows that still belong to the previous one. }}
                {{! Not a live region: the text names the query, so a live role would speak
            every keystroke's change ahead of the announcement, which reports the settled
            query. An empty text keeps the element, because it still records the row count
            and replaces a held result count. Before anything is typed, what typing is
            for says more than that nothing was found. }}
                {{#let
                  (or
                    (@presenter.typeHint content.filter)
                    (@engine.text "noResults" (hash query=content.filter))
                  )
                  as |noResults|
                }}
                  <div
                    class="d-select__empty"
                    {{didInsert @feedback.recordRowCount 0}}
                    {{didInsert @announcer.announceNoResults content.query}}
                    {{didUpdate @announcer.announceNoResults content.query}}
                  >
                    {{#if @hasEmptyBlock}}
                      {{yield @state this.config to="empty"}}
                    {{else}}
                      {{noResults}}
                    {{/if}}
                  </div>
                {{/let}}
              {{/if}}
            {{/let}}
          </:content>

          <:error as |error|>
            {{! A muted, recoverable state matching the empty/min-chars language — not a
        heavy alert box, but still role=alert so the failure is announced (an inserted
        role=status is not reliably spoken).

        The container is the component's, exactly as the empty state's is: a block
        supplies the contents, never the wrapper. Letting a block replace the wrapper
        would silently drop the alert role and the retry control, leaving the failure
        unannounced and unrecoverable. The reload action is still yielded, so a block
        that wants its own retry control can have one. }}
            <div
              class="d-select__error"
              role={{unless (eq @reportsActive false) "alert"}}
            >
              {{#if @hasErrorBlock}}
                {{yield error @engine.reload to="error"}}
              {{else}}
                <span class="d-select__error-message">
                  {{dIcon "triangle-exclamation"}}
                  {{@engine.text "loadError"}}
                </span>
                {{#if @presenter.retryable}}
                  <DButton
                    class="d-select__retry btn-flat"
                    @action={{@engine.reload}}
                    @translatedLabel={{@engine.text "retry"}}
                  />
                {{/if}}
              {{/if}}
            </div>
          </:error>
        </DAsyncContent>
      {{/if}}
    {{/if}}
    {{#if @hasFooterBlock}}
      {{! A labeled region pinned below the list (a sibling of the listbox, never inside it). }}
      <div
        aria-label={{@engine.text "footerLabel"}}
        class="d-select__footer"
        role="group"
      >
        {{yield @state this.config to="footer"}}
      </div>
    {{/if}}
  </template>
}
