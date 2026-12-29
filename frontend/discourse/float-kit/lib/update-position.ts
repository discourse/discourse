import {
  arrow,
  autoPlacement,
  type AutoUpdateOptions,
  type Boundary,
  computePosition,
  type ComputePositionReturn,
  flip,
  hide,
  inline,
  limitShift,
  type MiddlewareState,
  offset,
  type Padding,
  type Placement,
  platform,
  shift,
  size,
  type Strategy,
} from "@floating-ui/dom";
import {
  FLOAT_UI_PLACEMENTS,
  type FloatKitTrigger,
  type FloatUiPlacement,
  VISIBILITY_OPTIMIZERS,
  type VisibilityOptimizer,
} from "discourse/float-kit/lib/constants";
import domFromString from "discourse/lib/dom-from-string";
import { isTesting } from "discourse/lib/environment";
import { iconHTML } from "discourse/lib/icon-library";
import { headerOffset } from "discourse/lib/offset-calculator";

/**
 * The positioning-related subset of a float's options that `updatePosition` reads.
 * Menu/tooltip instances pass their full options bag here; every field is optional
 * because programmatic callers supply only the ones they need and the rest fall back
 * to floating-ui defaults. `placement` additionally accepts the sentinel `"center"`,
 * which centers the float over its trigger instead of anchoring to an edge.
 */
export interface PositioningOptions {
  placement?: FloatUiPlacement | "center";
  /** Keep the first resolved placement for this rendered float, disabling subsequent flips. */
  preservePlacement?: boolean;
  strategy?: Strategy;
  autoUpdate?: boolean | AutoUpdateOptions;
  offset?: number;
  inline?: boolean | null;
  arrow?: boolean;
  hide?: boolean;
  padding?: Padding;
  boundary?: Boundary;
  visibilityOptimizer?: VisibilityOptimizer;
  shiftBeforeVisibilityOptimizer?: boolean;
  allowedPlacements?: readonly FloatUiPlacement[];
  fallbackPlacements?: readonly FloatUiPlacement[];
  limitShift?: Parameters<typeof limitShift>[0];
  crossAxisShift?: boolean;
  matchTriggerWidth?: boolean;
  matchTriggerMinWidth?: boolean;
  constrainHeightToViewport?: boolean;
  minHeight?: number;
  computePosition?: (
    content: HTMLElement,
    result: ComputePositionReturn & { arrowElement?: HTMLElement }
  ) => void;

  /**
   * Called each time a position has been applied — so once per call, and once per `autoUpdate`
   * reposition. See `TooltipOptions.onPositioned`.
   */
  onPositioned?: ((content: HTMLElement) => void) | null;
}

interface DetectOverflowOptions {
  padding: Padding;
  boundary?: Boundary;
}

/** The state floating-ui hands to a `size` middleware's `apply` callback. */
type SizeApplyState = MiddlewareState & {
  availableWidth: number;
  availableHeight: number;
};

const preservedPlacements = new WeakMap<HTMLElement, Placement>();

/**
 * How far a trigger's measured width may drift, in pixels, before a float matching it is resized.
 * It sits well above the measuring noise and below the smallest layout step browsers use (1/64px
 * or 1/60px).
 */
const MATCHED_WIDTH_TOLERANCE = 0.01;

const centerOffset = offset(({ rects }) => {
  return -rects.reference.height / 2 - rects.floating.height / 2;
});

export async function updatePosition(
  trigger: FloatKitTrigger,
  content: HTMLElement,
  options: PositioningOptions
): Promise<void> {
  const preservedPlacement = options.preservePlacement
    ? preservedPlacements.get(content)
    : undefined;
  if (preservedPlacement) {
    options = {
      ...options,
      placement: preservedPlacement,
      visibilityOptimizer: VISIBILITY_OPTIMIZERS.NONE,
    };
  } else if (!options.preservePlacement) {
    preservedPlacements.delete(content);
  }
  const padding = getPadding(options);
  const detectOverflowOptions = buildDetectOverflowOptions(options, padding);
  const centered = isCenteredPlacement(options);

  const { middleware, arrowElement } = buildMiddleware(
    options,
    content,
    detectOverflowOptions
  );

  content.dataset.strategy = options.strategy || "absolute";

  // The positioning pass resolves off a promise, after the float's content has rendered and
  // measured itself. Content that sizes itself from the float, such as a windowed list, would
  // otherwise measure at the float's own width and correct itself a frame later.
  matchTriggerSize(content.style, options, triggerWidth(trigger, content));

  const result = await computePosition(trigger, content, {
    // `options.placement` may be the `"center"` sentinel, but that path is handled
    // by `centered` above, so anything reaching floating-ui is a real placement.
    placement: (centered ? "bottom" : options.placement) as Placement,
    strategy: options.strategy || "absolute",
    middleware,
  });

  if (
    options.preservePlacement &&
    !centered &&
    !preservedPlacements.has(content)
  ) {
    preservedPlacements.set(content, result.placement);
  }

  if (options.computePosition) {
    options.computePosition(content, {
      ...result,
      arrowElement,
    });
  } else {
    applyComputedPosition(content, result, arrowElement);
  }

  // After the position is applied, so a consumer that renders from its own size measures a
  // float that already has one.
  options.onPositioned?.(content);
}

function buildMiddleware(
  options: PositioningOptions,
  content: HTMLElement,
  detectOverflowOptions: DetectOverflowOptions
) {
  const middleware = [];
  const centered = isCenteredPlacement(options);

  if (centered) {
    middleware.push(centerOffset);
  } else {
    middleware.push(offset(options.offset ?? 10));

    if (options.inline) {
      middleware.push(inline());
    }

    const shiftMiddleware = buildShiftMiddleware(
      options,
      detectOverflowOptions
    );
    const visibilityOptimizer = buildVisibilityOptimizerMiddleware(
      options,
      detectOverflowOptions
    );

    if (!visibilityOptimizer) {
      middleware.push(shiftMiddleware);
    } else if (options.shiftBeforeVisibilityOptimizer) {
      middleware.push(shiftMiddleware, visibilityOptimizer);
    } else {
      middleware.push(visibilityOptimizer, shiftMiddleware);
    }
  }

  let arrowElement: HTMLElement | undefined;
  if (options.arrow) {
    arrowElement = ensureArrowElement(content);
    middleware.push(arrow({ element: arrowElement }));
  }

  if (options.hide) {
    middleware.push(hide({ padding: detectOverflowOptions.padding }));
  }

  const matchSize = buildMatchSizeMiddleware(options);
  if (matchSize) {
    middleware.push(matchSize);
  }

  const constrainHeight = buildConstrainHeightMiddleware(
    options,
    detectOverflowOptions
  );
  if (constrainHeight) {
    middleware.push(constrainHeight);
  }

  return { middleware, arrowElement };
}

function applyComputedPosition(
  content: HTMLElement,
  result: ComputePositionReturn,
  arrowElement: HTMLElement | undefined
) {
  const { x, y, placement, middlewareData } = result;

  content.dataset.placement = placement;

  Object.assign(content.style, {
    left: `${x}px`,
    top: `${y}px`,
    visibility: middlewareData.hide?.referenceHidden ? "hidden" : "visible",
  });

  if (middlewareData.arrow && arrowElement) {
    const arrowX = middlewareData.arrow.x;
    const arrowY = middlewareData.arrow.y;

    Object.assign(arrowElement.style, {
      left: arrowX != null ? `${arrowX}px` : "",
      top: arrowY != null ? `${arrowY}px` : "",
    });
  }
}

function getPadding(options: PositioningOptions): Padding {
  return (
    options.padding ?? {
      top: headerOffset(),
      left: 10,
      right: 10,
      bottom: 10,
    }
  );
}

/**
 * The total horizontal clearance a float keeps from the viewport edges: the left and right
 * {@link getPadding} sides added together. `shift` can only move a float, never shrink it, so a
 * float wider than what is left over overflows the document instead of being fitted on screen.
 */
export function horizontalViewportInset(options: PositioningOptions): number {
  const padding = getPadding(options);

  return typeof padding === "number"
    ? padding * 2
    : (padding.left ?? 0) + (padding.right ?? 0);
}

function buildDetectOverflowOptions(
  options: PositioningOptions,
  padding: Padding
): DetectOverflowOptions {
  return {
    padding: isTesting() ? 0 : padding,
    boundary: options.boundary,
  };
}

function isCenteredPlacement(options: PositioningOptions): boolean {
  return options.placement === "center";
}

function ensureArrowElement(content: HTMLElement): HTMLElement {
  let arrowElement = content.querySelector<HTMLElement>(".arrow");
  if (!arrowElement) {
    arrowElement = domFromString(
      iconHTML("tippy-rounded-arrow", { class: "arrow" })
    )[0] as HTMLElement;
    content.appendChild(arrowElement);
  }
  return arrowElement;
}

function buildVisibilityOptimizerMiddleware(
  options: PositioningOptions,
  detectOverflowOptions: DetectOverflowOptions
) {
  const visibilityOptimizer =
    options.visibilityOptimizer ?? VISIBILITY_OPTIMIZERS.FLIP;

  if (visibilityOptimizer === VISIBILITY_OPTIMIZERS.NONE) {
    return null;
  }

  if (visibilityOptimizer === VISIBILITY_OPTIMIZERS.AUTO_PLACEMENT) {
    return autoPlacement({
      allowedPlacements: (options.allowedPlacements ??
        FLOAT_UI_PLACEMENTS) as Placement[],
      ...detectOverflowOptions,
    });
  }

  return flip({
    fallbackPlacements: (options.fallbackPlacements ??
      FLOAT_UI_PLACEMENTS) as Placement[],
    ...detectOverflowOptions,
  });
}

function buildShiftMiddleware(
  options: PositioningOptions,
  detectOverflowOptions: DetectOverflowOptions
) {
  let limiter: ReturnType<typeof limitShift> | undefined;
  if (options.limitShift) {
    limiter = limitShift(options.limitShift);
  }

  const crossAxis = options.crossAxisShift ?? true;

  return shift({
    padding: detectOverflowOptions.padding,
    limiter,
    crossAxis,
  });
}

function buildMatchSizeMiddleware(options: PositioningOptions) {
  if (options.matchTriggerWidth || options.matchTriggerMinWidth) {
    return size({
      apply({ rects, elements }: SizeApplyState) {
        matchTriggerSize(
          elements.floating.style,
          options,
          rects.reference.width
        );
      },
    });
  }

  return null;
}

/** Applies the trigger's width to a float, as its `matchTriggerWidth` options ask. */
function matchTriggerSize(
  style: CSSStyleDeclaration,
  options: PositioningOptions,
  width: number
) {
  if (options.matchTriggerWidth) {
    matchWidth(style, "width", width);
  }

  if (options.matchTriggerMinWidth) {
    matchWidth(style, "minWidth", width);
  }
}

/**
 * The trigger's width as the positioning pass reads it: its rendered width, divided by the scale
 * of the float's offset parent. Reading it the same way keeps the pass from writing a slightly
 * different width afterwards.
 */
function triggerWidth(trigger: FloatKitTrigger, content: HTMLElement): number {
  // floating-ui's DOM platform answers these synchronously. Its types allow promises because
  // other platforms may need them.
  const offsetParent = platform.getOffsetParent(content) as Element | Window;
  const scale =
    offsetParent instanceof HTMLElement
      ? (platform.getScale(offsetParent) as { x: number }).x
      : 1;
  return trigger.getBoundingClientRect().width / scale;
}

/**
 * Sets a float's width to its trigger's, unless it is already that many pixels, within
 * {@link MATCHED_WIDTH_TOLERANCE}. A trigger measured through a transform comes back slightly off,
 * by a different amount each time the transform changes, as it does while a modal animates in.
 * Writing that noise can round the float's layout width differently each time. The float then
 * resizes while its resize observer is delivering, and the browser reports a resize loop.
 */
function matchWidth(
  style: CSSStyleDeclaration,
  property: "width" | "minWidth",
  width: number
) {
  const current = style[property];
  if (
    current.endsWith("px") &&
    Math.abs(parseFloat(current) - width) < MATCHED_WIDTH_TOLERANCE
  ) {
    return;
  }

  style[property] = `${width}px`;
}

function buildConstrainHeightMiddleware(
  options: PositioningOptions,
  detectOverflowOptions: DetectOverflowOptions
) {
  if (!options.constrainHeightToViewport) {
    return null;
  }

  return size({
    apply({ availableHeight, elements }: SizeApplyState) {
      const inner = elements.floating.querySelector<HTMLElement>(
        ".fk-d-menu__inner-content"
      );

      const hideElement =
        options.minHeight && availableHeight < options.minHeight;

      // The cap leaves exactly the room the flip measured. A float that fits its side but is
      // cut anyway changes size while it is positioned, which raises a ResizeObserver loop.
      if (inner) {
        const around =
          elements.floating.offsetHeight -
          inner.offsetHeight +
          verticalBoxExtra(inner);
        inner.style.display = hideElement ? "none" : "";
        Object.assign(inner.style, {
          maxHeight: `${Math.max(50, availableHeight - around)}px`,
        });
      } else {
        const max = availableHeight - verticalBoxExtra(elements.floating);
        elements.floating.style.display = hideElement ? "none" : "";
        Object.assign(elements.floating.style, {
          maxHeight: `${Math.max(50, max)}px`,
          overflow: "auto",
        });
      }
    },
    ...detectOverflowOptions,
  });
}

/**
 * The padding and border that a `max-height` on the element leaves out: none under
 * `box-sizing: border-box`.
 *
 * @param element - The element the cap is set on.
 * @returns The vertical padding and border, in pixels.
 */
function verticalBoxExtra(element: HTMLElement): number {
  const style = getComputedStyle(element);
  if (style.boxSizing === "border-box") {
    return 0;
  }
  return (
    parseFloat(style.paddingTop) +
    parseFloat(style.paddingBottom) +
    parseFloat(style.borderTopWidth) +
    parseFloat(style.borderBottomWidth)
  );
}
