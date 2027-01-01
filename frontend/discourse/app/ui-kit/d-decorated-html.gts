import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { untrack } from "@glimmer/validator";
import { trackedArray } from "@ember/reactive/collections";
import { cancel, next } from "@ember/runloop";
import { isTrustedHTML, type TrustedHTML, trustHTML } from "@ember/template";
import type { ComponentLike } from "@glint/template";
import helperFn from "discourse/helpers/helper-fn";
import {
  isProduction,
  isRailsTesting,
  isTesting,
} from "discourse/lib/environment";
import { manuallyTrack } from "discourse/lib/tracked-tools";

const detachedDocument = document.implementation.createHTMLDocument("detached");

/** Default decorator type used when no specific type is provided */
export const NON_STREAM_HTML_DECORATOR: unique symbol = Symbol("non-stream");

/** The type a decorator is registered under, such as `NON_STREAM_HTML_DECORATOR`. */
export type HtmlDecoratorType = symbol | string;

/**
 * A function that decorates an element. It can return a cleanup function, which
 * `applyHtmlDecorators` collects.
 */
export type HtmlDecorator = (
  element: HTMLElement,
  helper: DecorateHtmlHelper | typeof NULL_HELPER
) => unknown;

/** A component that `helper.renderGlimmer` queued to render into an element. */
interface RenderGlimmerInfo {
  element: Element;
  component: ComponentLike<{ Args: { data: unknown } }>;
  data: unknown;
  append: boolean;
}

/** Helper object for contexts without a post/model. Use with `applyHtmlDecorators`. */
export const NULL_HELPER = Object.freeze({
  getModel: () => null,
  get model() {
    return null;
  },
  get context() {
    return null;
  },
});

/** Storage for HTML decorators organized by type */
let htmlDecorators: Record<HtmlDecoratorType, HtmlDecorator[]> = {};

/**
 * Gets or initializes an array of HTML decorators for a specific type
 *
 * @param type - The decorator type to get decorators for. If not provided,
 *               defaults to NON_STREAM_HTML_DECORATOR
 * @returns An array of decorator functions for the specified type
 * @example
 * const decorators = getHtmlDecoratorsForType(myDecoratorType);
 * // Returns existing decorators array or initializes a new one
 */
function getHtmlDecoratorsForType(type?: HtmlDecoratorType) {
  return (htmlDecorators[type ?? NON_STREAM_HTML_DECORATOR] ||= []);
}

/**
 * Registers a new HTML decorator function for a specific type of decoration.
 *
 * @param decorator - The decorator function to register. It receives two parameters:
 *                    1. element: HTMLElement to be decorated
 *                    2. options: Object containing decoration options
 *                    The decorator can optionally return a cleanup function.
 * @param type - The type of decorator to register.
 *               When not provided, defaults to NON_STREAM_HTML_DECORATOR (non-stream).
 * @example
 * ```js
 * registerHtmlDecorator((element, options) => {
 *   element.classList.add('decorated');
 *   return () => element.classList.remove('decorated'); // Cleanup function
 * });
 * ```
 */
export function registerHtmlDecorator(
  decorator: HtmlDecorator,
  type?: HtmlDecoratorType
) {
  getHtmlDecoratorsForType(type).push(decorator);
}

/**
 * Applies registered HTML decorators to a DOM element and returns their cleanup functions.
 *
 * @param element - The DOM element to apply decorators to
 * @param helper - Helper object passed to each decorator. Use NULL_HELPER for contexts without a model.
 * @param type - The type of decorators to apply. Defaults to NON_STREAM_HTML_DECORATOR.
 * @returns Array of cleanup functions from decorators that returned them.
 */
export function applyHtmlDecorators(
  element: HTMLElement,
  helper: DecorateHtmlHelper | typeof NULL_HELPER,
  type?: HtmlDecoratorType
) {
  return getHtmlDecoratorsForType(type)
    .map((decorator) => {
      return decorator(element, helper);
    })
    .filter((fn): fn is () => void => typeof fn === "function");
}

/**
 * Clears all registered HTML decorators
 *
 * USE ONLY FOR TESTING PURPOSES
 */
export function resetHtmlDecorators() {
  if (isTesting() || isRailsTesting()) {
    htmlDecorators = {};
  }
}

/** The named arguments of the `decoratedContent` helper. */
interface DecoratedContentArgs {
  decorateArgs?: Record<string, unknown>;
}

interface DDecoratedHtmlSignature {
  Args: {
    /** The HTML content to render. It must be wrapped with `trustHTML`. */
    html?: TrustedHTML | null;

    /**
     * A custom decorator function. When provided, you're responsible for calling
     * `applyHtmlDecorators` if needed.
     */
    decorate?: (
      element: HTMLElement,
      helper: DecorateHtmlHelper,
      decorateArgs: Record<string, unknown> | undefined
    ) => void;

    /** Additional arguments passed to the decorate function. Changing them re-renders. */
    decorateArgs?: Record<string, unknown>;

    /** A model object, such as a post, passed to decorators as `helper.model`. */
    model?: unknown;

    /** A context object passed to decorators as `helper.context`. */
    context?: unknown;

    /** A CSS class name for the wrapper div. */
    className?: string;

    /** The id attribute of the wrapper div. */
    id?: string;

    /** Whether to defer replacing the content until a pointer activation finishes. */
    preservePointerTarget?: boolean;
  };
}

/**
 * Reactively renders cooked HTML with decorations applied.
 *
 * When no custom `@decorate` function is provided, registered HTML decorators
 * (via `api.decorateCookedElement`) are automatically applied. This handles
 * common cases like hashtag icons, mentions, and other cooked content decorations.
 */
export default class DDecoratedHtml extends Component<DDecoratedHtmlSignature> {
  renderGlimmerInfos = trackedArray<RenderGlimmerInfo>();
  decoratedContent = helperFn(({ decorateArgs }: DecoratedContentArgs) => {
    // Releasing a deferred render must consume the latest arguments.
    manuallyTrack(this._pointerRevision);
    if (this.#pressedElement) {
      this.#renderDeferred = true;
      return this.#pressedElement;
    }
    const cookedDiv = this.elementToDecorate;

    this.#cookedDivListeners?.abort();
    this.#cookedDivListeners = undefined;
    this.#runDecoratorCleanups();
    if (this.args.preservePointerTarget) {
      this.#cookedDivListeners = new AbortController();
      cookedDiv.addEventListener(
        "pointerdown",
        (event) => this.#holdElement(event, cookedDiv),
        { capture: true, signal: this.#cookedDivListeners.signal }
      );
    }

    // Helper cleanup must wait for replacement, not a deferred recomputation.
    this.#htmlHelper?.teardown();
    const helper = new DecorateHtmlHelper({
      renderGlimmerInfos: this.renderGlimmerInfos,
      model: this.args.model,
      context: this.args.context,
    });
    this.#htmlHelper = helper;

    const decorateFn = this.args.decorate;

    // force parameters explicitly declared in `decorateArgs` to be tracked despite the
    // use of `untrack` below
    decorateArgs && Object.values(decorateArgs);

    try {
      untrack(() => {
        if (decorateFn) {
          // Custom decorator provided - it's responsible for calling applyHtmlDecorators if needed
          decorateFn(cookedDiv, helper, decorateArgs);
        } else {
          // No custom decorator - automatically apply registered HTML decorators
          this.#decoratorCleanups.push(
            ...applyHtmlDecorators(cookedDiv, helper)
          );
        }
      });
    } catch (e) {
      if (isRailsTesting() || isTesting()) {
        throw e;
      } else {
        // in case one of the decorators throws an error we want to surface it to the console but prevent
        // the application from crashing

        // eslint-disable-next-line no-console
        console.error(e);
      }
    }

    document.adoptNode(cookedDiv);

    return cookedDiv;
  });
  #htmlHelper: DecorateHtmlHelper | undefined;
  #cookedDivListeners: AbortController | undefined;
  #decoratorCleanups: (() => void)[] = [];
  #renderDeferred = false;
  #pressedElement: HTMLDivElement | undefined;
  #pointerListeners: AbortController | undefined;
  #pointerReleaseTimer: ReturnType<typeof next> | undefined;
  #releasePointer = () => {
    cancel(this.#pointerReleaseTimer);
    this.#pointerReleaseTimer = undefined;
    this.#pointerListeners?.abort();
    this.#pointerListeners = undefined;
    this.#pressedElement = undefined;
    if (this.#renderDeferred && !this.isDestroying) {
      this.#renderDeferred = false;
      this._pointerRevision++;
    }
  };
  @tracked _pointerRevision = 0;

  willDestroy() {
    super.willDestroy();
    this.#releasePointer();
    this.#cookedDivListeners?.abort();
    this.#cookedDivListeners = undefined;
    this.#runDecoratorCleanups();
    this.#htmlHelper?.teardown();
    this.#htmlHelper = undefined;
  }

  get elementToDecorate() {
    const cooked = this.args.html || trustHTML("");
    if (!isTrustedHTML(cooked)) {
      throw "@html must be an htmlSafe string";
    }
    const cookedDiv = detachedDocument.createElement("div");
    cookedDiv.innerHTML = cooked.toString();

    if (this.args.id) {
      cookedDiv.id = this.args.id;
    }

    if (this.args.className) {
      cookedDiv.className = this.args.className;
    }
    return cookedDiv;
  }

  /**
   * Checks if a given HTML element belongs to the current document.
   * In development mode, it warns if the element is not in the document.
   *
   * This is used to ensure components added using `renderGlimmer` are only rendered in the same document, preventing
   * rendering errors that otherwise would crash the application.
   *
   * @param info - Object containing element information, including the DOM element to check
   * @returns True if element belongs to current document, false otherwise
   */
  isElementInDocument(info: RenderGlimmerInfo) {
    const result = info.element.ownerDocument === document;

    if (!isProduction() && !result) {
      // eslint-disable-next-line no-console
      console.warn(
        "The `renderGlimmer` definition below was unable to render the decorated HTML because the target element is not in the " +
          "current document. This likely occurred because the element was removed by another decorator.\n",
        info
      );
    }

    return result;
  }

  #runDecoratorCleanups() {
    for (const cleanup of this.#decoratorCleanups.splice(0)) {
      try {
        cleanup();
      } catch (e) {
        if (isRailsTesting() || isTesting()) {
          throw e;
        } else {
          // eslint-disable-next-line no-console
          console.error(e);
        }
      }
    }
  }

  #holdElement(event: PointerEvent, element: HTMLDivElement) {
    if (event.button !== 0 || event.isPrimary === false) {
      return;
    }
    this.#releasePointer();
    this.#pressedElement = element;
    this.#pointerListeners = new AbortController();
    const options = { capture: true, signal: this.#pointerListeners.signal };
    const afterClick = (releaseEvent: PointerEvent) => {
      if (releaseEvent.pointerId !== event.pointerId) {
        return;
      }
      // Replacing the pressed target before click would discard its activation.
      cancel(this.#pointerReleaseTimer);
      this.#pointerReleaseTimer = next(this.#releasePointer);
    };
    document.addEventListener("pointerup", afterClick, options);
    document.addEventListener("pointercancel", afterClick, options);
    window.addEventListener(
      "blur",
      (blurEvent) => {
        if (blurEvent.target === window) {
          this.#releasePointer();
        }
      },
      options
    );
    document.addEventListener(
      "pointermove",
      (moveEvent) => {
        if (
          moveEvent.pointerId === event.pointerId &&
          moveEvent.buttons === 0
        ) {
          this.#releasePointer();
        }
      },
      options
    );
  }

  <template>
    {{~this.decoratedContent decorateArgs=@decorateArgs~}}

    {{~#each this.renderGlimmerInfos as |info|~}}
      {{~#if (this.isElementInDocument info)~}}
        {{~#if info.append}}
          {{~#in-element info.element insertBefore=null~}}
            <info.component @data={{info.data}} />
          {{~/in-element~}}
        {{~else}}
          {{~#in-element info.element~}}
            <info.component @data={{info.data}} />
          {{~/in-element~}}
        {{~/if}}
      {{~/if~}}
    {{~/each~}}
  </template>
}

class DecorateHtmlHelper {
  #renderGlimmerInfos: RenderGlimmerInfo[];
  #model: unknown;
  #context: unknown;

  constructor({
    renderGlimmerInfos,
    model,
    context,
  }: {
    renderGlimmerInfos: RenderGlimmerInfo[];
    model: unknown;
    context: unknown;
  }) {
    this.#renderGlimmerInfos = renderGlimmerInfos;
    this.#model = model;
    this.#context = context;
  }

  get model() {
    return this.#model;
  }

  get context() {
    return this.#context;
  }

  /**
   * Renders a Glimmer component into a specified target HTML element with provided data.
   * Handles deprecation warnings if invalid parameters are passed.
   *
   * @param targetElement - The HTML element where the Glimmer component should be rendered. Must be a valid DOM element.
   * @param component - The Glimmer component object to render. Should not have a name of "factory" to avoid deprecation warnings. Pass a module-level reference and send per-call values through `data`: the rendering engine keeps every distinct component it renders for the lifetime of the app, so a `<template>` created inside a decorator callback is never released, nor is anything its closure captures.
   * @param data - The data to be passed to the Glimmer component as `@data`.
   * @param opts - Additional options for rendering. Supports an `append` boolean property that defaults to `true` to determine if the content should be appended to the target element.
   */
  renderGlimmer<T>(
    targetElement: Element,
    component: ComponentLike<{ Args: { data: T } }>,
    data?: T,
    opts: { append?: boolean } = {}
  ) {
    if (!(targetElement instanceof Element)) {
      throw new Error(
        "Invalid `targetElement` passed to `helper.renderGlimmer`. `targetElement` must be a valid HTML element."
      );
    }

    if ((component as { name?: string }).name === "factory") {
      throw new Error(
        "Invalid `component` passed to `helper.renderGlimmer`. `component` must be a valid Glimmer component. If using a template compiled via ember-cli-htmlbars, replace it with the `<template>...</template>` syntax."
      );
    }

    const info: RenderGlimmerInfo = {
      element: targetElement,
      component: component as RenderGlimmerInfo["component"],
      data,
      append: opts.append ?? true,
    };
    this.#renderGlimmerInfos.push(info);
  }

  getModel() {
    return this.model;
  }

  teardown() {
    this.#renderGlimmerInfos.length = 0;
  }
}
