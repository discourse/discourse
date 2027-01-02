import { cached, tracked } from "@glimmer/tracking";
import { associateDestroyableChild, isDestroying } from "@ember/destroyable";
import { action } from "@ember/object";
import { cancel, schedule } from "@ember/runloop";
import { TrackedAsyncData } from "ember-async-data";
import { modifier } from "ember-modifier";
import helperFn from "discourse/helpers/helper-fn";
import { makeArray } from "discourse/lib/helpers";
import type A11yService from "discourse/services/a11y";
import LoadFeedbackTracker from "discourse/ui-kit/select/-internals/coordinators/load-feedback";
import SelectAnnouncer from "discourse/ui-kit/select/-internals/coordinators/select-announcer";
import { handlePaste } from "discourse/ui-kit/select/-internals/coordinators/select-paste";
import type {
  OptionsPresenter,
  SelectPresenterArgs,
} from "discourse/ui-kit/select/-internals/coordinators/select-presenter-base";
import WindowedListCoordinator from "discourse/ui-kit/select/-internals/coordinators/windowed-list-coordinator";
import type { SelectConfig } from "discourse/ui-kit/select/-internals/engine/types";
import SelectEngine, {
  type SelectChangeHandler,
  type SelectEngineHooks,
  type SelectEngineInit,
  type SelectHeldRow,
  type SelectLoadRequest,
  type SelectOption,
  type SelectOptionLike,
  type SelectRecord as SelectRecordModel,
  type SelectValue,
} from "discourse/ui-kit/select/select-engine";

/** A loaded list: its options, with the filter and the query they answer. */
export interface SelectListContent {
  /** The options the list shows. */
  options: SelectOption[];
  /** The filter that produced these rows, retained with them for create checks during a reload. */
  readonly filter: string;
  /**
   * The key of the query these rows answer, captured when the load resolved.
   * `@retainWhileReloading` keeps the previous rows mounted while a new query is in flight, so
   * `engine.queryKey` is the query being *asked* while this is the query being *shown*. They
   * differ for the whole debounce plus fetch. Anything reacting to "the results changed" has to
   * key on this one.
   */
  queryKey: string;
}

/** Snapshot supplied to a paste parser before its asynchronous work begins. */
export interface SelectPasteContext {
  /** The select's resolved presentation and recipe config. */
  config: SelectConfig;
  /** The current controlled selection. */
  value: SelectValue;
}

/** Arguments consumed by the shared select host. */
export interface SelectHostArgs
  extends
    SelectPresenterArgs,
    Omit<SelectEngineInit, keyof SelectEngineHooks | "multiple"> {
  /** Called when the value changes, with the whole next value. */
  onChange?: SelectChangeHandler;
  /** Number of initial loading placeholders. */
  skeletonCount?: number;
  /** Parses pasted text into a selection batch. */
  parsePaste?: (
    text: string,
    context: SelectPasteContext
  ) =>
    | readonly SelectOptionLike[]
    | null
    | undefined
    | Promise<readonly SelectOptionLike[] | null | undefined>;
}

/** Hosting component callbacks; readers stay live across argument updates. */
export interface SelectHostInit {
  /** Shared screen-reader announcement service. */
  getA11y: () => A11yService;
  /** The call site's arguments, read live: the component's own `args`. */
  args: SelectHostArgs;
  /** Reads presentation after construction of the engine. */
  getPresenter: () => OptionsPresenter;
  /** Whether list-state reports may speak. Defaults to always true. */
  canReport?: () => boolean;
  /** Whether selection accepts multiple values. */
  getMultiple: () => boolean | undefined;
  /** Whether deferred source-context checks still have authority. */
  isLive: () => boolean;
  /** Focuses the element that controls the list: its search, or the trigger. */
  focusControl: () => void;
  /** Clears the engine query and the host's editing state together. */
  clearQuery: () => void;
  /** Requests dismissal when the host has an open overlay. */
  requestClose: () => void;
  /** Stable listbox identity. */
  getListboxId: () => string;
  /** Whether list entry must move DOM focus into a modal. */
  isStaticModal: () => boolean;
  /** Whether cursor entry already conveys the result count. */
  shouldSuppressEntryCount: () => boolean;
  /** Whether a single-select pick is spoken, as no trigger reads it back. Defaults to false. */
  speaksSinglePick?: () => boolean;
}

/**
 * The part both components share: it builds the engine and the helpers around it, announces each
 * change before forwarding it to `@onChange`, and adapts engine calls for the templates.
 */
export default class SelectHost {
  /** Stable engine identity shared with parts and compatibility callbacks. */
  engine: SelectEngine;

  /** Decides what a screen reader hears about the select. */
  announcer: SelectAnnouncer;

  /** Decides when loading feedback shows. */
  feedback: LoadFeedbackTracker;

  /** Feeds the windowed listbox. */
  listbox: WindowedListCoordinator;

  /**
   * A change can remove the focused row, as `@hideSelected` and `@minChars` do, at once or when
   * the parent applies the value later. When no other row took the focus, the page would keep it
   * and a screen reader would lose its place. Only Chromium fires `focusout` for a removed
   * element, so the listbox watches its rows instead.
   */
  recoverRemovedFocus = modifier((listbox: HTMLElement) => {
    let focused: Element | null = null;
    const note = (event: FocusEvent) => (focused = event.target as Element);
    const forget = (event: FocusEvent) => {
      const row = event.target as Element;
      // Chromium fires this while removing the row too; only a row still there was left.
      schedule(
        "afterRender",
        () => row.isConnected && focused === row && (focused = null)
      );
    };
    const recover = () => {
      if (focused?.isConnected !== false) {
        return;
      }
      focused = null;
      if (
        !isDestroying(this) &&
        this.#init.isLive() &&
        document.activeElement === document.body
      ) {
        this.#init.focusControl();
      }
    };
    const observer = new MutationObserver(recover);
    listbox.addEventListener("focusin", note);
    listbox.addEventListener("focusout", forget);
    observer.observe(listbox, { childList: true, subtree: true });
    return () => {
      observer.disconnect();
      listbox.removeEventListener("focusin", note);
      listbox.removeEventListener("focusout", forget);
      // The last row can leave with the whole listbox, which the observer doesn't see.
      schedule("afterRender", recover);
    };
  });

  /**
   * Writes `data-value` and `data-name` on the root. It reads names from the cache only, so it
   * never starts a lookup and updates when one lands.
   */
  dataAttributes = modifier((element: HTMLElement) => {
    const value = this.engine.value;
    const values: unknown[] = makeArray(value);
    element.setAttribute("data-value", values.map(String).join(","));
    element.setAttribute(
      "data-name",
      values
        .map((id) =>
          this.engine.getSelectionLabel(this.engine.resolveSingleSync(id))
        )
        .join(",")
    );
  });

  /**
   * Defers checks of the load context, so a reactive argument never writes state during render.
   */
  watchLoadContext = helperFn((_named, on) => {
    const context = this.#init.args.loadContext ?? {};
    // Reading each entry subscribes the modifier to it, and an array's elements to an array
    // that changes in place.
    for (const key of Reflect.ownKeys(context)) {
      const value: unknown = Reflect.get(context, key);
      if (Array.isArray(value)) {
        value.slice();
      }
    }
    const check = schedule("afterRender", () => {
      if (!isDestroying(this) && this.#init.isLive()) {
        this.engine.reloadIfContextChanged();
      }
    });
    on.cleanup(() => cancel(check));
  });

  #init: SelectHostInit;

  /** The search the last loaded results answer, written when a load resolves. */
  #loadedFilter = tracked("");

  /** @param init - The component's arguments, and the readers and callbacks the host calls back. */
  constructor(init: SelectHostInit) {
    this.#init = init;
    this.engine = new SelectEngine(init.args, {
      multiple: init.getMultiple,
      locked: () => this.#init.getPresenter().isLocked,
      onChange: this.handleChange,
      onReloadList: () => this.announcer.reloadList(),
      onReconfirm: (record, origin) => this.announcer.reconfirm(record, origin),
      onBulkUnchanged: (skipped) => this.announcer.bulkUnchanged(skipped),
      onUpdateStart: (isCurrent) => this.announcer.updateStarted(isCurrent),
      requestClose: () => this.#init.requestClose(),
    });
    this.feedback = new LoadFeedbackTracker({
      engine: this.engine,
      getSkeletonCountArg: () => this.#init.args.skeletonCount,
    });

    this.listbox = new WindowedListCoordinator({
      engine: this.engine,
      feedback: this.feedback,
      onStillLoading: () => this.announcer.announceStillLoading(),
      getListboxId: () => this.#init.getListboxId(),
      isStaticModal: () => this.#init.isStaticModal(),
    });

    this.announcer = new SelectAnnouncer({
      a11y: this.#init.getA11y(),
      canReport: this.#init.canReport,
      engine: this.engine,
      getActiveOptionKey: () => this.listbox.activeOptionKey,
      reannounceActive: () => this.listbox.reannounceActive(),
      getShouldSuppressEntryCount: () => this.#init.shouldSuppressEntryCount(),
      listsHeldRows: () =>
        this.engine.multiple && !this.#init.args.hideSelected,
      isRevealDue: () => this.feedback.showRevealPlaceholder,
      speaksSinglePick: this.#init.speaksSinglePick,
    });
    associateDestroyableChild(this, this.engine);
    associateDestroyableChild(this, this.feedback);
    associateDestroyableChild(this, this.listbox);
    associateDestroyableChild(this, this.announcer);
  }

  /** The held values as rows, shared by the chips, the strip and the held-labels description. */
  /**
   * The search the visible results are for. While a new search loads, the previous results stay
   * on screen and this keeps naming their search until the new results arrive. Below
   * `@minChars` only the hint shows, so it is empty.
   *
   * @returns The search the visible results answer.
   */
  get appliedFilter(): string {
    return this.engine.belowMinChars ? "" : this.#loadedFilter.value;
  }

  @cached
  get heldSelection(): TrackedAsyncData<readonly SelectHeldRow[] | undefined> {
    return new TrackedAsyncData(
      this.engine.resolveHeldRows(this.#init.args.value as SelectValue)
    );
  }

  /** The list source for `DAsyncContent`: loads a page and records the query it answers. */
  @action
  loadListContent(
    context: unknown,
    opts?: SelectLoadRequest
  ): SelectListContent | Promise<SelectListContent> {
    // Called once any debounce has passed, so the placeholder's delay starts with the request.
    this.feedback.loadStarted(opts?.signal);
    const options = this.engine.loadOptions(
      context,
      opts,
      this.feedback.holdForSkeleton
    );
    const report = (content: SelectListContent): SelectListContent => {
      if (!isDestroying(this) && !opts?.signal?.aborted) {
        this.#loadedFilter.value = content.filter;
      }
      return content;
    };
    // Stamped on resolve: a superseded load resolves with the current query's rows, so the query
    // read here is the one they belong to. `report` skips aborted loads.
    if (options instanceof Promise) {
      return options.then((loaded) =>
        report(
          Object.freeze({
            options: loaded,
            filter: this.engine.filter,
            queryKey: this.engine.queryKey,
          })
        )
      );
    }
    const content = Object.freeze({
      options,
      filter: this.engine.filter,
      queryKey: this.engine.queryKey,
    });
    // Local sources resolve during render, after the header and footer have read the query.
    schedule("afterRender", () => report(content));
    return content;
  }

  /**
   * Announces a value change, then forwards it to `@onChange`. It clears the query when a value was
   * added under one.
   *
   * @param nextValue - The whole next value.
   * @param payload - The record or records the value stands for.
   * @param change - Why the value changed, with the config snapshot.
   */
  @action
  handleChange(
    nextValue: SelectValue,
    payload: SelectRecordModel | SelectRecordModel[] | null,
    change: Parameters<NonNullable<SelectEngineHooks["onChange"]>>[2]
  ): void {
    // This must be read before forwarding because the parent applies nextValue synchronously.
    const oldValues = this.#init.args.value;
    this.announcer.valueChanged(oldValues, nextValue, {
      ...change,
      onAddedWithQuery: () => {
        this.#init.clearQuery();
      },
    });
    const { reason, config } = change;
    this.#init.args.onChange?.(nextValue, payload, { reason, config });
  }

  /** Adds a parsed paste as an update (see `handlePaste`). */
  @action
  handlePaste(event: ClipboardEvent): void | Promise<void> {
    return handlePaste(event, {
      engine: this.engine,
      parsePaste: this.#init.args.parsePaste,
      locked: this.#init.getPresenter().isLocked,
      announce: (message) => this.announcer.say(message),
    });
  }
}
