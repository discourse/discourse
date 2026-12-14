import type Controller from "./controller.ts";

export type Edge = "top" | "right" | "bottom" | "left";
export type Track = Edge | "vertical" | "horizontal";
export type Tracks = Track | readonly Edge[];
export type Placement = Edge | "center";

/** Options shared by the card, stack and bottom sheet presets. */
export interface PresentationArgs {
  /** Stable target for triggers outside this component. */
  componentId?: string;
  /** Initial visibility when the caller does not control presentation. */
  defaultPresented?: boolean;
  /** Visibility controlled by the caller together with onPresentedChange. */
  presented?: boolean;
  /** Request a change in controlled visibility. */
  onPresentedChange?: (presented: boolean) => void;
  /** Called after the closing view unmounts. */
  onClosed?: () => void;
}

/** Values passed to each animated outlet property. */
export interface AnimationFrame {
  progress: number;
  tween: (from: string | number, to: string | number) => string;
}

type AnimationProperties = Record<
  string,
  | string
  | number
  | readonly (string | number)[]
  | ((frame: AnimationFrame) => string | number)
>;

/** CSS properties applied directly or interpolated as the sheet moves. */
export type OutletAnimation =
  | AnimationProperties
  | { properties: AnimationProperties };

/** A sheet outlet can respond to its own motion and motion of sheets above it. */
export interface OutletArgs {
  /** Controller yielded by the sheet root. */
  sheet: Controller;
  /** Animation driven by this sheet. */
  travelAnimation?: OutletAnimation;
  /** Animation driven by sheets above this one. */
  stackingAnimation?: OutletAnimation;
}
