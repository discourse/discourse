import type SheetRegistry from "discourse/float-kit/services/sheet-registry";
import type SheetStackRegistry from "discourse/float-kit/services/sheet-stack-registry";
import { resolveTracksAndPlacement } from "./config-normalizer.ts";
import type Controller from "./controller.ts";
import type Root from "./root.gts";
import type { Edge, Placement, Track } from "./types.ts";
import type View from "./view.gts";

export type Options = Omit<
  View["args"],
  "sheet" | "shouldRenderView" | "bottomColorHint"
> &
  Pick<
    Root["args"],
    | "role"
    | "activeDetent"
    | "defaultActiveDetent"
    | "onActiveDetentChange"
    | "onSafeToUnmountChange"
  > & {
    sheetRegistry?: SheetRegistry | null;
    sheetStackRegistry?: SheetStackRegistry | null;
  };
export type Handler<K extends keyof Options> = NonNullable<Options[K]>;

const OPPOSITE_TRACK_AXES: Readonly<Partial<Record<string, Track>>> =
  Object.freeze({
    "bottom:top": "vertical",
    "left:right": "horizontal",
    "right:left": "horizontal",
    "top:bottom": "vertical",
  });

export const EVENT_HANDLER_DEFAULTS = {
  onClickOutside: {
    dismiss: true,
    stopOverlayPropagation: true,
  },
  onEscapeKeyDown: {
    nativePreventDefault: true,
    dismiss: true,
    stopOverlayPropagation: true,
  },
  onPresentAutoFocus: { focus: true },
  onDismissAutoFocus: { focus: true },
};

const GEOMETRY_DEFAULTS = {
  role: undefined,
  swipe: true,
  swipeDismissal: true,
  swipeOvershoot: true,
  snapOutAcceleration: "auto",
  snapToEndDetentsAcceleration: "auto",
} as const;

const VIEW_DEFAULTS = {
  swipeTrap: undefined,
  nativeFocusScrollPrevention: true,
  inertOutside: true,
} as const;

const RUNTIME_DEFAULTS = {
  onFocusInside: null,
  enteringAnimationSettings: null,
  exitingAnimationSettings: null,
  steppingAnimationSettings: null,
  onTravelStatusChange: null,
  onTravelRangeChange: null,
  onTravel: null,
  onTravelStart: null,
  onTravelEnd: null,
  sheetStackRegistry: null,
  sheetRegistry: null,
} as const;

export const OPTION_DEFAULTS = {
  contentPlacement: "bottom",
  tracks: "bottom",
  ...GEOMETRY_DEFAULTS,
  ...VIEW_DEFAULTS,
  ...RUNTIME_DEFAULTS,
} as const;

type OptionKey = Exclude<
  keyof typeof OPTION_DEFAULTS,
  "tracks" | "contentPlacement"
>;
type HandlerKey = keyof typeof EVENT_HANDLER_DEFAULTS;

/** Omitted options survive a partial update. Only explicit undefined restores defaults. */
function updateOptions<K extends OptionKey>(
  target: Controller,
  options: Partial<Pick<Controller, OptionKey>>,
  defaults: Pick<Controller, K>
) {
  let changed = false;
  for (const key in defaults) {
    if (!Object.hasOwn(defaults, key) || !(key in options)) {
      continue;
    }
    const value = options[key] === undefined ? defaults[key] : options[key];
    if (target[key] !== value) {
      target[key] = value;
      changed = true;
    }
  }
  return changed;
}

export function updateEventHandlers(sheet: Controller, options: Options) {
  for (const key of Object.keys(EVENT_HANDLER_DEFAULTS) as HandlerKey[]) {
    if (key in options) {
      const handler = options[key];
      sheet[key] =
        typeof handler === "function"
          ? handler
          : { ...EVENT_HANDLER_DEFAULTS[key], ...handler };
    }
  }
}

/** Holds the configured track even while an animation temporarily promotes it to an axis. */
export default class SheetConfiguration {
  contentPlacement: Placement = OPTION_DEFAULTS.contentPlacement;
  tracks: Track = OPTION_DEFAULTS.tracks;
  role: Options["role"];
  swipe: boolean = OPTION_DEFAULTS.swipe;
  swipeDismissal: boolean = OPTION_DEFAULTS.swipeDismissal;
  swipeOvershoot: boolean = OPTION_DEFAULTS.swipeOvershoot;
  swipeTrap: Options["swipeTrap"];
  nativeFocusScrollPrevention: boolean =
    OPTION_DEFAULTS.nativeFocusScrollPrevention;
  inertOutside: boolean = OPTION_DEFAULTS.inertOutside;

  #controlledActiveDetent?: number;
  #defaultActiveDetent?: number;
  #openingFallback?: number;

  effectiveTrack(animationTrack?: Edge) {
    return (
      OPPOSITE_TRACK_AXES[`${this.tracks}:${animationTrack}`] ?? this.tracks
    );
  }

  update(sheet: Controller, options: Options) {
    if ("activeDetent" in options || "defaultActiveDetent" in options) {
      this.#configureActiveDetent(sheet, options);
    }

    if ("onActiveDetentChange" in options) {
      sheet.onActiveDetentChange = options.onActiveDetentChange ?? null;
    }

    if ("onSafeToUnmountChange" in options) {
      sheet.onSafeToUnmountChange = options.onSafeToUnmountChange ?? null;
    }

    let dimensionsChanged =
      "detents" in options && this.assignDetents(sheet, options.detents);
    if ("tracks" in options || "contentPlacement" in options) {
      const { tracks, contentPlacement } = resolveTracksAndPlacement(
        options,
        OPTION_DEFAULTS
      );
      dimensionsChanged ||=
        tracks !== this.tracks || contentPlacement !== this.contentPlacement;
      this.tracks = tracks;
      this.contentPlacement = contentPlacement;
    }

    const previousInert = this.inertOutside;
    const geometryChanged = updateOptions(sheet, options, GEOMETRY_DEFAULTS);
    const viewChanged = updateOptions(sheet, options, VIEW_DEFAULTS);
    updateOptions(sheet, options, RUNTIME_DEFAULTS);
    return {
      dimensionsChanged: dimensionsChanged || geometryChanged,
      viewChanged,
      inertOutsideChanged: previousInert !== this.inertOutside,
    };
  }

  assignDetents(sheet: Controller, value: Options["detents"] | null) {
    if (sheet.detentsConfig === value) {
      return false;
    }

    sheet.detentsConfig = value;
    sheet.detentMarkers.splice(sheet.detents.length);
    return true;
  }

  #configureActiveDetent(sheet: Controller, options: Options) {
    const { activeDetent, defaultActiveDetent } = options;
    if ("defaultActiveDetent" in options) {
      this.#defaultActiveDetent = Number.isInteger(defaultActiveDetent)
        ? defaultActiveDetent
        : undefined;
    }
    if ("activeDetent" in options) {
      this.#controlledActiveDetent =
        activeDetent !== undefined &&
        Number.isInteger(activeDetent) &&
        activeDetent > 0
          ? activeDetent
          : undefined;
    }

    // Only the first controlled value can become the fallback for later openings.
    this.#openingFallback ??= this.#controlledActiveDetent ?? 1;
    sheet.targetDetent =
      this.#defaultActiveDetent ??
      this.#controlledActiveDetent ??
      this.#openingFallback;

    if (
      activeDetent !== undefined &&
      sheet.session?.phase === "open" &&
      !sheet.currentSegment.includes(activeDetent) &&
      sheet.session.programmaticDetent !== activeDetent
    ) {
      sheet.stepToDetent(activeDetent);
    }
  }
}
