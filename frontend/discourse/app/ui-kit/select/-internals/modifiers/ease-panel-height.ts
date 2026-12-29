import { registerDestructor } from "@ember/destroyable";
import type Owner from "@ember/owner";
import { buildWaiter } from "@ember/test-waiters";
import Modifier, { type ArgsFor } from "ember-modifier";

/** Holds `settled()` while a check of the panel's height waits for its frame. */
const WAITER = buildWaiter("ease-panel-height");

/** The most frames the panel waits for its list to place its rows before measuring anyway. */
const MAX_ROW_WAITS = 4;

/**
 * An element's border-box height in layout pixels. Unlike `offsetHeight` it keeps the fraction,
 * so a height the panel is held or eased to matches the one it takes when it lets go.
 */
function layoutHeight(element: HTMLElement): number {
  const style = getComputedStyle(element);
  const height = parseFloat(style.height);
  if (style.boxSizing === "border-box") {
    return height;
  }
  return (
    height +
    parseFloat(style.paddingTop) +
    parseFloat(style.paddingBottom) +
    parseFloat(style.borderTopWidth) +
    parseFloat(style.borderBottomWidth)
  );
}

interface EasePanelHeightSignature {
  /** The select's panel. */
  Element: HTMLElement;
}

/**
 * Lets the stylesheet ease the panel from its old height to its new one whenever its content
 * changes: more or fewer results, or the list giving way to a message, a loading state or an
 * error. A CSS transition cannot run between two `auto` heights, so the panel is held at its old
 * height in pixels and then set to the new one, and the stylesheet's height transition on
 * `.d-select__panel` does the rest. Its duration and curve live there, with the rest of the
 * select's motion. Only a transition of `height` counts. When there is none, or it takes no time
 * because motion is off or reduced, a change is left alone and nothing is measured.
 *
 * A change to the panel's content is checked in the next animation frame, after a render's later
 * passes such as the list measuring its rows, so a passing state is never eased to. A change
 * outside the list, such as the list giving way to a message, also holds the panel at the height
 * it was painted at until then, so one made inside a frame callback is not shown at its new
 * height before the ease starts. Only nodes and text added or removed start a check, not
 * attributes or sizes, so a row that grows later, as when an image loads, resizes the panel
 * without easing. A resize observer keeps the painted height; it never changes it, since
 * resizing an observed element from its own callback is an error. Whether the panel eases is
 * read from its style once per check, not on every change.
 *
 * While it eases the panel carries `--sizing`, and `--sizing-gutter` when the list will scroll
 * once settled. A change that lands mid-ease, such as rows taking their measured height, turns
 * the ease toward the new height from where it is, rather than finishing it first.
 *
 * Skeleton rows that replace a list of results keep the list's height, with `--holding-list` and
 * `--d-select-held-list-height`, while the rest of the panel takes its new size at once: a chip
 * added to the field or a limit line is what the next content keeps too. The list's height is
 * read from its own resize entries, so it is known even when the panel's height did not change,
 * and this hold applies with motion off too. Skeleton rows with no list to stand in for, such as
 * a reload from a message, keep the whole panel's height instead, with `--holding`, and only
 * while it eases. Either way the panel changes height once, when the next content arrives.
 */
export default class EasePanelHeight extends Modifier<EasePanelHeightSignature> {
  #check: { frame: number; token: unknown } | null = null;
  #element: HTMLElement | null = null;

  /** Whether the panel has a height transition that takes time, as of its opening or last check. */
  #eases = false;
  #height = 0;

  /** The panel's list of results, watched for its height. */
  #list: HTMLElement | null = null;

  /** The list's content, watched for rows taking their measured height while the panel eases. */
  #listContent: HTMLElement | null = null;
  #listContentHeight = 0;

  /** The height of the list area to hold while skeleton rows stand in for the list. */
  #listHeight: number | null = null;
  #mutations: MutationObserver | null = null;

  /** How many checks in a row have waited for the list to place its rows. */
  #waits = 0;
  #resizes: ResizeObserver | null = null;
  #sizingTo: number | null = null;

  #changed = (records: MutationRecord[]): void => {
    this.#syncList();
    if (!this.#eases) {
      return;
    }
    // Rows swapping as the list scrolls leave the height alone, and are too frequent to hold for.
    const outside = records.some((record) => !this.#inList(record.target));
    if (this.#sizingTo !== null) {
      if (outside && !this.#check) {
        this.#scheduleCheck();
      }
      return;
    }
    // Held even when a check is already pending, as several changes can land in one frame.
    if (outside) {
      this.#holdForRows();
    }
    if (!this.#check) {
      this.#scheduleCheck();
    }
  };

  #checked = (): void => {
    this.#endCheck();
    const element = this.#element;
    if (!element) {
      return;
    }
    if (this.#sizingTo !== null) {
      if (this.#awaitsRows()) {
        this.#scheduleCheck();
      } else if (!this.#showsSkeleton() || this.#holdsList()) {
        // Skeleton rows that replace the whole panel keep the height it eases to, as on release.
        this.#retarget();
      }
      return;
    }
    this.#eases = this.#readEases();
    if (this.#eases && this.#awaitsRows()) {
      this.#holdForRows();
      this.#scheduleCheck();
      return;
    }
    element.classList.remove("--holding");
    element.style.removeProperty("height");
    const from = this.#height;
    if (from && this.#eases && this.#showsSkeleton() && !this.#holdsList()) {
      element.classList.remove("--sizing");
      this.#hold(from);
      return;
    }
    if (from && this.#eases) {
      this.#easeFrom(from);
    } else {
      element.classList.remove("--sizing", "--sizing-gutter");
      this.#height = layoutHeight(element);
    }
  };

  #resized = (entries: ResizeObserverEntry[]): void => {
    const content = entries.findLast(
      (entry) => entry.target === this.#listContent
    );
    if (content) {
      const height = content.borderBoxSize[0]?.blockSize ?? 0;
      // Rows measured after the ease began change where it should end.
      if (
        this.#sizingTo !== null &&
        !this.#check &&
        Math.abs(height - this.#listContentHeight) >= 1
      ) {
        this.#scheduleCheck();
      }
      this.#listContentHeight = height;
    }
    // While the panel eases the list is squeezed to the panel's passing height.
    if (this.#sizingTo !== null) {
      return;
    }
    for (const entry of entries) {
      if (entry.target === this.#list && this.#list.isConnected) {
        this.#listHeight = this.#readListArea(
          entry.borderBoxSize[0]?.blockSize
        );
      }
    }
    // A pending check still needs the height painted before the change.
    if (!this.#check) {
      // Layout pixels, so neither an ancestor's scale nor the panel's opening transform counts.
      // The list is observed too, so only the panel's own entry gives its height.
      this.#height =
        entries.findLast((entry) => entry.target === this.#element)
          ?.borderBoxSize[0]?.blockSize ?? this.#height;
    }
  };

  #settled = (event: TransitionEvent): void => {
    // A turned ease cancels the transition it replaced, and only the last one releases the panel.
    if (
      event.target === this.#element &&
      event.propertyName === "height" &&
      !this.#easing()
    ) {
      this.#release();
    }
  };

  /**
   * @param owner - The owner.
   * @param args - The modifier's arguments.
   */
  constructor(owner: Owner, args: ArgsFor<EasePanelHeightSignature>) {
    super(owner, args);
    registerDestructor(this, () => this.#cleanup());
  }

  /**
   * Starts watching the panel.
   *
   * @param element - The panel.
   */
  modify(element: HTMLElement): void {
    if (this.#element === element) {
      return;
    }
    this.#cleanup();
    this.#element = element;
    element.addEventListener("transitionend", this.#settled);
    element.addEventListener("transitioncancel", this.#settled);
    this.#resizes = new ResizeObserver(this.#resized);
    this.#resizes.observe(element);
    this.#mutations = new MutationObserver(this.#changed);
    this.#mutations.observe(element, {
      characterData: true,
      childList: true,
      subtree: true,
    });
    this.#syncList();
    this.#eases = this.#readEases();
    if (this.#eases) {
      this.#holdForRows();
    }
    // Records the height the panel opens at.
    this.#scheduleCheck();
  }

  /** Whether a node is inside the panel's list, where rows come and go as it scrolls. */
  #inList(node: Node): boolean {
    const element = node instanceof Element ? node : node.parentElement;
    return !!element?.closest(".d-select__panel > .d-virtual-list");
  }

  /**
   * Whether to wait a frame for the list to place its rows at their heights. A new list first
   * sizes itself from estimated rows, so taller rows overflow it, show a scrollbar and are
   * measured at the width it leaves; the list measures them again a frame or two later. Waits
   * a few frames at most.
   */
  #awaitsRows(): boolean {
    if (this.#rowsPlaced() || this.#waits >= MAX_ROW_WAITS) {
      this.#waits = 0;
      return false;
    }
    this.#waits++;
    return true;
  }

  /**
   * Whether the list's rows sit where their heights put them: each starts where the one before
   * it ends, and the list ends where its last row does, as far apart as its first row is from
   * its start.
   */
  #rowsPlaced(): boolean {
    const content = this.#listContent;
    if (!content?.isConnected) {
      return true;
    }
    const rows = [...content.children]
      .filter((row) => row instanceof HTMLElement && row.dataset.index)
      .map((row) => ({
        index: Number((row as HTMLElement).dataset.index),
        box: row.getBoundingClientRect(),
      }))
      .sort((a, b) => a.index - b.index);
    for (let i = 1; i < rows.length; i++) {
      if (
        rows[i].index === rows[i - 1].index + 1 &&
        Math.abs(rows[i].box.top - rows[i - 1].box.bottom) > 1
      ) {
        return false;
      }
    }
    const first = rows[0];
    const last = rows.at(-1);
    const count = Number(content.dataset.itemCount);
    if (first?.index === 0 && last?.index === count - 1) {
      const box = content.getBoundingClientRect();
      const inset = first.box.top - box.top;
      return Math.abs(box.bottom - inset - last.box.bottom) <= 1;
    }
    return true;
  }

  /**
   * Keeps the panel at the height it was painted at, if it has one yet, with the list's scrollbar
   * hidden. New rows squeezed into the old height, or overflowing a list sized from estimated
   * rows, would show a scrollbar, and the list would measure them at the width it leaves.
   */
  #holdForRows(): void {
    const element = this.#element!;
    if (this.#height) {
      element.style.height = `${this.#height}px`;
    }
    element.classList.add("--sizing");
  }

  /** Whether skeleton rows stand in for the panel's results. */
  #showsSkeleton(): boolean {
    return !!this.#element!.querySelector(
      ":scope > .d-select__listbox.--loading"
    );
  }

  /** Whether skeleton rows keep the list area's height. */
  #holdsList(): boolean {
    return this.#element!.classList.contains("--holding-list");
  }

  /**
   * The list area's height: the list, plus a capped list's narrowing line, which leaves with the
   * list during a reload and comes back if the results are capped again.
   */
  #readListArea(
    listHeight: number = this.#list ? layoutHeight(this.#list) : 0
  ): number {
    const narrow = this.#element!.querySelector<HTMLElement>(
      ":scope > .d-select__narrow"
    );
    return listHeight + (narrow ? layoutHeight(narrow) : 0);
  }

  /**
   * Watches the panel's current list, and holds the list area while skeleton rows stand in for
   * it. Runs on every change, before paint, so the rows never show at their own height. The held
   * height is kept until the panel shows neither a list nor skeleton rows.
   */
  #syncList(): void {
    const element = this.#element!;
    const list = element.querySelector<HTMLElement>(":scope > .d-virtual-list");
    if (list !== this.#list) {
      if (this.#list) {
        this.#resizes?.unobserve(this.#list);
      }
      this.#list = list;
      if (list) {
        this.#resizes?.observe(list);
      }
    }
    const content =
      list?.querySelector<HTMLElement>(":scope > .d-virtual-list__sizer") ??
      null;
    if (content !== this.#listContent) {
      if (this.#listContent) {
        this.#resizes?.unobserve(this.#listContent);
      }
      this.#listContent = content;
      this.#listContentHeight = content?.offsetHeight ?? 0;
      if (content) {
        this.#resizes?.observe(content);
      }
    }
    const loading = this.#showsSkeleton();
    if (!list && !loading) {
      this.#listHeight = null;
    }
    if (loading && this.#listHeight) {
      element.style.setProperty(
        "--d-select-held-list-height",
        `${this.#listHeight}px`
      );
      element.classList.add("--holding-list");
      element.classList.remove("--holding");
    } else if (this.#holdsList()) {
      element.style.removeProperty("--d-select-held-list-height");
      element.classList.remove("--holding-list");
    }
  }

  /** Keeps the panel at a height while skeleton rows fill it. */
  #hold(height: number): void {
    this.#element!.style.height = `${height}px`;
    this.#element!.classList.add("--holding");
    this.#height = height;
  }

  /** Whether the panel's style gives `height` a transition that takes any time. */
  #readEases(): boolean {
    const style = getComputedStyle(this.#element!);
    const durations = style.transitionDuration.split(",").map(parseFloat);
    return style.transitionProperty
      .split(",")
      .some(
        (property, index) =>
          ["all", "height"].includes(property.trim()) &&
          durations[index % durations.length] > 0
      );
  }

  #scheduleCheck(): void {
    this.#check = {
      frame: requestAnimationFrame(this.#checked),
      token: WAITER.beginAsync(),
    };
  }

  #endCheck(): void {
    if (this.#check) {
      cancelAnimationFrame(this.#check.frame);
      WAITER.endAsync(this.#check.token);
      this.#check = null;
    }
  }

  /**
   * Measures the height the panel settles at, in the state it eases in: with `--sizing`, and
   * with `--sizing-gutter` when the list scrolls even without its scrollbar. A scrollbar left
   * from a list squeezed into the old height narrows the rows, so long text can wrap onto
   * another line, and the panel would ease to a height it never keeps.
   */
  #measureSettled(): number {
    const element = this.#element!;
    element.style.removeProperty("height");
    element.classList.remove("--sizing-gutter");
    element.classList.add("--sizing");
    const list = element.querySelector<HTMLElement>(":scope > .d-virtual-list");
    element.classList.toggle(
      "--sizing-gutter",
      !!list && list.scrollHeight > list.clientHeight + 1
    );
    return layoutHeight(element);
  }

  /** Eases the panel from a height to the one it settles at, or lets it go if they match. */
  #easeFrom(from: number): void {
    const to = this.#measureSettled();
    this.#height = to;
    if (Math.abs(to - from) >= 1) {
      this.#ease(from, to);
    } else {
      this.#element!.classList.remove("--sizing", "--sizing-gutter");
    }
  }

  /** Eases the panel between two heights, the second measured with `#measureSettled`. */
  #ease(from: number, to: number): void {
    const element = this.#element!;
    this.#sizingTo = to;

    element.style.height = `${from}px`;
    // Commits the old height, so setting the new one transitions from it.
    void element.offsetHeight;
    element.style.height = `${to}px`;

    // Only a running height transition ends in the event that releases the panel. A style can
    // still give `height` none, as `transition: all 150ms, height 0s` does.
    if (!this.#easing()) {
      this.#release();
    }
  }

  /** Whether a height transition is running on the panel. */
  #easing(): boolean {
    return this.#element!.getAnimations().some(
      (animation) =>
        animation instanceof CSSTransition &&
        animation.transitionProperty === "height"
    );
  }

  /**
   * Turns a running ease toward the content's height now, from the height the panel has
   * reached, so a change that lands mid-ease never waits for the first ease to finish.
   */
  #retarget(): void {
    this.#sizingTo = null;
    this.#easeFrom(layoutHeight(this.#element!));
  }

  /** Lets the panel take its own height again, and eases on if the content changed meanwhile. */
  #release(): void {
    const element = this.#element;
    const to = this.#sizingTo;
    if (!element || to === null) {
      return;
    }
    this.#sizingTo = null;
    element.style.removeProperty("height");
    element.classList.remove("--sizing", "--sizing-gutter");
    // Skeleton rows that came in while it eased keep the height it eased to.
    if (this.#eases && this.#showsSkeleton() && !this.#holdsList()) {
      this.#hold(to);
      return;
    }

    // The list's sizes while it eased were skipped, and it may not resize again to report this one.
    if (this.#list?.isConnected) {
      this.#listHeight = this.#readListArea();
    }
    this.#easeFrom(to);
  }

  #cleanup(): void {
    this.#resizes?.disconnect();
    this.#resizes = null;
    this.#mutations?.disconnect();
    this.#mutations = null;
    this.#endCheck();
    const element = this.#element;
    if (element) {
      element.removeEventListener("transitionend", this.#settled);
      element.removeEventListener("transitioncancel", this.#settled);
      element.style.removeProperty("height");
      element.classList.remove(
        "--holding",
        "--holding-list",
        "--sizing",
        "--sizing-gutter"
      );
      element.style.removeProperty("--d-select-held-list-height");
    }
    this.#element = null;
    this.#list = null;
    this.#listContent = null;
    this.#waits = 0;
    this.#listHeight = null;
    this.#eases = false;
    this.#height = 0;
    this.#sizingTo = null;
  }
}
