import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import { associateDestroyableChild } from "@ember/destroyable";
import { hash } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { guidFor } from "@ember/object/internals";
import Owner, { getOwner } from "@ember/owner";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import willDestroy from "@ember/render-modifiers/modifiers/will-destroy";
import { service } from "@ember/service";
import { TrackedAsyncData } from "ember-async-data";
import { hasContentPluginApiCallbacks } from "discourse/select-kit/lib/plugin-api";
import type A11yService from "discourse/services/a11y";
import type { CapabilitiesService } from "discourse/services/capabilities";
import DAsyncContent from "discourse/ui-kit/d-async-content";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import SelectHost from "discourse/ui-kit/select/-internals/coordinators/select-host";
import SelectListInteraction from "discourse/ui-kit/select/-internals/coordinators/select-list-interaction";
import SelectListPresenter from "discourse/ui-kit/select/-internals/coordinators/select-list-presenter";
import type { SelectConfig } from "discourse/ui-kit/select/-internals/engine/customizations";
import { legacySelectKitIdentifiers } from "discourse/ui-kit/select/-internals/modify-select-kit-bridge";
import ComboboxQueryInput from "discourse/ui-kit/select/-internals/parts/combobox-query-input";
import MultiChips from "discourse/ui-kit/select/-internals/parts/multi-chips";
import SelectPanel, {
  type SelectPanelState,
} from "discourse/ui-kit/select/-internals/parts/select-panel";
import type { DSelectSignature } from "discourse/ui-kit/select/d-select";
import type {
  SelectHeldRow,
  SelectLoadRequest,
  SelectRecord,
  SelectResolvedOption,
  SelectValue,
} from "discourse/ui-kit/select/select-engine";

/** Live state yielded to the list's `:listHeader` and `:footer` blocks. */
export type SelectListState = SelectPanelState;

/** Public API for a persistent select with an optional static list body. */
/** The arguments `DSelectList` shares with `DSelect`, documented there. */
type SharedArgs =
  | "value"
  | "onChange"
  | "onSelect"
  | "onDeselect"
  | "options"
  | "load"
  | "loadContext"
  | "filterBy"
  | "valueField"
  | "normalizeKey"
  | "labelField"
  | "iconField"
  | "descriptionField"
  | "valueRecords"
  | "resolveValue"
  | "resolveValues"
  | "allowCreate"
  | "createOption"
  | "createUnresolvedRecord"
  | "parsePaste"
  | "debounce"
  | "minChars"
  | "maxLoaded"
  | "hideSelected"
  | "groupBy"
  | "groupHeader"
  | "maximum"
  | "minimum"
  | "lockedValues"
  | "suppressFooter"
  | "kind"
  | "legacyKind"
  | "kindConfig"
  | "texts"
  | "kindTexts"
  | "kindTextWrappers"
  | "identifier"
  | "kindContext"
  | "instanceContext"
  | "searchIcon"
  | "loadingStatus"
  | "disabled"
  | "retryable"
  | "selectedIcon";

interface DSelectListSignature {
  Args: Pick<DSelectSignature["Args"], SharedArgs> & {
    /**
     * Whether the list holds several values (the default) or one. With `false` a pick replaces
     * the held value, `@value` is one value or `null`, and `@onChange` receives one record.
     */
    multiple?: boolean;
    /** Native search-input id, for a label's for attribute. */
    id?: string;
    /** Additional search-input description ids. */
    describedBy?: string;
    /** Marks the search input invalid. */
    invalid?: boolean;
  };
  Element: HTMLDivElement;
  Blocks: {
    /** Custom option content. */
    option?: [
      /** The option the row shows, as the select resolved it. */ option: SelectResolvedOption,
      /** Resolved config. */ config: SelectConfig,
    ];
    /** Custom held-chip content. */
    selection?: [
      /** The held option, as the select resolved it. */ option: SelectResolvedOption,
      /** Resolved config. */ config: SelectConfig,
    ];
    /** Stands in for each held chip while held values resolve. */
    selectionLoading?: [];
    /** Content for unavailable held values. */
    unresolved?: [
      /** The held option the select could not resolve. */ option: SelectResolvedOption,
      /** Resolved config. */ config: SelectConfig,
    ];
    /**
     * Custom no-results content for a nonempty query. Its rendered text is what the empty state
     * announces. Yields the live list state, whose `query` names the search the empty result is
     * for.
     */
    empty?: [
      /** The live list state. */
      state: SelectListState,
      /** Resolved core and recipe values. */
      config: SelectConfig,
    ];
    /** Custom source-error content. */
    error?: [
      /** Rejection reason. */ error: Error,
      /** Reloads the source. */ retry: () => void,
    ];
    /** Pinned content between held chips and results, outside the listbox. */
    listHeader?: [
      /** Live list state. */ state: SelectListState,
      /** Resolved config. */ config: SelectConfig,
    ];
    /** Pinned content after results; dismissal belongs to the containing panel. */
    footer?: [
      /** Live list state. */ state: SelectListState,
      /** Resolved config. */ config: SelectConfig,
    ];
  };
}

/** Always-open searchable select; focus and dismissal belong to its containing panel. */
export default class DSelectList extends Component<DSelectListSignature> {
  @service declare a11y: A11yService;
  @service declare capabilities: CapabilitiesService;

  interaction: SelectListInteraction;

  host: SelectHost = new SelectHost({
    owner: getOwner(this),
    getA11y: () => this.a11y,
    args: this.args,
    getPresenter: () => this.presenter,
    getMultiple: () => this.multiple,
    isLive: () => !this.isDestroying,
    session: () => this.interaction.session,
    clearQuery: () => this.engine.setFilter(""),
    requestClose: () => {},
    getElement: () => this.interaction.root,
    getListboxId: () => this.listboxId,
    isStaticModal: () => false,
    shouldSuppressEntryCount: () => false,
    canReport: () => this.interaction.canReport(),
    speaksSinglePick: () => true,
  });

  engine = this.host.engine;
  announcer = this.host.announcer;
  feedback = this.host.feedback;
  listbox = this.host.listbox;

  presenter: SelectListPresenter = new SelectListPresenter({
    engine: this.engine,
    getArgs: () => this.args,
    canSeed: () => this.interaction.canSeed,
    usesDirectFocus: () => this.interaction.usesDirectFocus,
  });

  #listboxId = `d-select-listbox-${guidFor(this)}`;

  /**
   * TODO (select-kit-replacement-cleanup): Legacy content callbacks read the root while the list
   * builds, so the list waits one render for it only when such a callback targets this select.
   */
  #needsBridgeAnchor = hasContentPluginApiCallbacks(
    legacySelectKitIdentifiers(this.engine)
  );

  constructor(owner: Owner, args: DSelectListSignature["Args"]) {
    super(owner, args);
    this.interaction = new SelectListInteraction({
      engine: this.engine,
      presenter: this.presenter,
      announcer: this.announcer,
      listbox: this.listbox,
      platform: this.capabilities,
    });
    associateDestroyableChild(this, this.host);
    associateDestroyableChild(this, this.interaction);
  }

  @cached
  get heldSelection(): TrackedAsyncData<readonly SelectHeldRow[] | undefined> {
    return new TrackedAsyncData(this.resolveHeld(this.args.value));
  }

  get multiple(): boolean {
    return this.args.multiple ?? true;
  }

  get listboxId(): string {
    return this.#listboxId;
  }

  /** Names the held value for a single list's search, which shows no chip. */
  get heldDescriptionId(): string {
    return `${this.listboxId}-held`;
  }

  get limitId(): string {
    return `${this.listboxId}-limit`;
  }

  get activeListboxId(): string | undefined {
    return this.interaction.listboxElement ? this.listboxId : undefined;
  }

  get renderOptions(): boolean {
    return !this.#needsBridgeAnchor || !!this.interaction.root;
  }

  /** Resolves the held value to chip rows, one chip for a single held value. */
  @action
  resolveHeld(
    value: unknown,
    opts?: SelectLoadRequest
  ):
    | readonly SelectHeldRow[]
    | Promise<readonly SelectHeldRow[] | undefined>
    | undefined {
    if (this.multiple) {
      return this.host.resolveMulti(value, opts);
    }
    const held = this.engine.resolveSelection(value as SelectValue, opts) as
      | SelectRecord
      | Promise<SelectRecord | undefined>
      | undefined;
    if (held instanceof Promise) {
      return held.then((record) =>
        record === undefined ? undefined : this.engine.describeRecords([record])
      );
    }
    return held === undefined ? undefined : this.engine.describeRecords([held]);
  }

  <template>
    <div
      {{! TODO (select-kit-replacement-cleanup): Retain legacy root classes during rollout. }}
      class={{dConcatClass "d-select" "--list" this.engine.legacyKinds}}
      data-select-id={{this.listboxId}}
      data-selection-removal={{if this.multiple "panel-chips"}}
      ...attributes
      {{this.interaction.registerRoot}}
      {{this.host.selectionHooks}}
      {{this.host.watchLoadContext}}
      {{this.interaction.watchCursor}}
      {{didInsert
        this.feedback.trackLoadFeedback
        this.engine.serverPending
        this.engine.serverQueryPending
      }}
      {{didUpdate
        this.feedback.trackLoadFeedback
        this.engine.serverPending
        this.engine.serverQueryPending
      }}
      {{willDestroy this.feedback.releaseLoadFeedback}}
    >
      <SelectPanel
        @blocks={{hash
          option=(has-block "option")
          selection=(has-block "selection")
          unresolved=(has-block "unresolved")
          groupHeader=false
          groupFooter=false
          skeleton=false
          empty=(has-block "empty")
          error=(has-block "error")
          listHeader=(has-block "listHeader")
          footer=(and (has-block "footer") (not @suppressFooter))
        }}
        @filterInput={{this.interaction.filterInput}}
        @focusFallback={{this.interaction.focusInput}}
        @focusStrip={{this.interaction.focusStrip}}
        @hideEmptyQuery={{true}}
        @hintRole={{if this.interaction.focused "status"}}
        @host={{this.host}}
        @label={{this.presenter.ariaLabelText}}
        @limitId={{this.limitId}}
        @limitMessage={{this.presenter.limitMessage}}
        @listboxId={{this.listboxId}}
        @locked={{this.presenter.isLocked}}
        @multiple={{this.multiple}}
        @onOptionMousedown={{this.interaction.preventPointerBlur}}
        @onRegisterListbox={{this.interaction.registerListbox}}
        @onRegisterRoving={{this.interaction.registerRoving}}
        @onRegisterStripRoving={{this.interaction.registerStripRoving}}
        @onStripResize={{this.listbox.remeasureListbox}}
        @presenter={{this.presenter}}
        @renderOptions={{this.renderOptions}}
        @reportsActive={{this.interaction.focused}}
        @resolveSelection={{this.resolveHeld}}
        @state={{hash
          filter=this.engine.filter
          query=this.host.query
          pending=this.engine.serverPending
          showingSkeleton=this.feedback.showingSkeleton
          value=this.engine.value
          hasValue=this.engine.hasValue
          total=this.engine.total
          loadedCount=this.engine.loadedCount
          maximum=this.engine.maximum
          minimum=this.engine.minimum
          atMaximum=this.engine.atMaximum
          belowMinimum=this.engine.belowMinimum
          remaining=this.engine.remaining
        }}
        @tabIndex={{-1}}
        @value={{@value}}
      >
        <:field>
          {{! A single list shows its held value by the selected row alone; a chip would repeat it. }}
          {{#if this.multiple}}
            <MultiChips
              @ariaOwns={{false}}
              @closeMenu={{this.interaction.focusInput}}
              @composeDescribedBy={{this.host.describedBy}}
              @describedBy={{@describedBy}}
              @editing={{true}}
              @engine={{this.engine}}
              @expanded={{true}}
              @fieldRendersInput={{true}}
              @focusChip={{this.interaction.focusChip}}
              @focusInput={{this.interaction.focusInput}}
              @hasSelectionBlock={{has-block "selection"}}
              @hasSelectionLoadingBlock={{has-block "selectionLoading"}}
              @hasUnresolvedBlock={{has-block "unresolved"}}
              @id={{@id}}
              @invalid={{@invalid}}
              @label={{this.presenter.ariaLabelText}}
              @listboxId={{this.activeListboxId}}
              @onChipFocus={{this.interaction.clearActive}}
              @onEscape={{this.interaction.handleEscape}}
              @onInputKeydown={{this.interaction.handleInputKeydown}}
              @onPaste={{this.host.handlePaste}}
              @onRegisterChipRoving={{this.interaction.registerChipRoving}}
              @onResize={{this.listbox.remeasureListbox}}
              @pending={{this.engine.pending}}
              @placeholder={{this.presenter.searchPlaceholderText}}
              @presenter={{this.presenter}}
              @queryDisplay="always"
              @registerInput={{this.interaction.registerFilter}}
              @roleMode="search"
              @searchIcon={{this.engine.config.searchIcon}}
              @selection={{this.heldSelection}}
              @showMenu={{this.interaction.focusInput}}
              @tabPassthrough={{true}}
              @triggerChipsInteractive={{true}}
              @value={{@value}}
            >
              <:selection as |option|>
                {{~yield option this.engine.config to="selection"~}}
              </:selection>
              <:selectionLoading>
                {{~yield to="selectionLoading"~}}
              </:selectionLoading>
              <:unresolved as |option|>
                {{~yield option this.engine.config to="unresolved"~}}
              </:unresolved>
            </MultiChips>
          {{else}}
            <div
              class={{dConcatClass
                "d-select__search"
                (if this.engine.config.searchIcon "--with-icon")
              }}
            >
              <ComboboxQueryInput
                aria-invalid={{if @invalid "true"}}
                class="d-select__filter"
                id={{@id}}
                @describedBy={{this.host.describedBy
                  (if this.engine.hasValue this.heldDescriptionId)
                  @describedBy
                }}
                @disabled={{this.presenter.isDisabled}}
                @editing={{true}}
                @engine={{this.engine}}
                @expanded={{true}}
                @label={{this.presenter.ariaLabelText}}
                @listboxId={{this.activeListboxId}}
                @onEscape={{this.interaction.handleEscape}}
                @onOpen={{this.interaction.focusInput}}
                @onRequestClose={{this.interaction.focusInput}}
                @placeholder={{this.presenter.searchPlaceholderText}}
                @queryDisplay="always"
                @registerInput={{this.interaction.registerFilter}}
                @roleMode="search"
                @tabPassthrough={{true}}
                {{on "paste" this.host.handlePaste}}
                {{on
                  "keydown"
                  this.interaction.handleInputKeydown
                  capture=true
                }}
              />
              {{#if this.engine.config.searchIcon}}
                {{dIcon
                  this.engine.config.searchIcon
                  class="d-select__search-icon"
                }}
              {{/if}}
            </div>
            {{#if this.engine.hasValue}}
              {{! Resolving here also fills the root's name hooks for a held value no page lists. }}
              <span class="sr-only" id={{this.heldDescriptionId}}>
                <DAsyncContent @asyncData={{this.heldSelection}}>
                  <:loading></:loading>
                  <:content as |rows|>
                    {{#each rows key="key" as |row|}}
                      {{this.engine.text
                        "optionSelected"
                        (hash item=(this.engine.getSelectionLabel row.record))
                      }}
                    {{/each}}
                  </:content>
                  <:error></:error>
                </DAsyncContent>
              </span>
            {{/if}}
          {{/if}}
        </:field>
        <:option as |option config|>
          {{~yield option config to="option"~}}
        </:option>
        <:selection as |option config|>
          {{~yield option config to="selection"~}}
        </:selection>
        <:unresolved as |option config|>
          {{~yield option config to="unresolved"~}}
        </:unresolved>
        <:empty as |state config|>
          {{~yield state config to="empty"~}}
        </:empty>
        <:error as |error retry|>
          {{~yield error retry to="error"~}}
        </:error>
        <:listHeader as |state config|>
          {{~yield state config to="listHeader"~}}
        </:listHeader>
        <:footer as |state config|>
          {{~yield state config to="footer"~}}
        </:footer>
      </SelectPanel>
    </div>
  </template>
}
