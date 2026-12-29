import { capabilities } from "discourse/services/capabilities";
import type Controller from "./controller.ts";

export const BROWSER_SUPPORTS_REQUIRED_FEATURES = (() => {
  const supportsScrollSnap =
    typeof CSS !== "undefined" && CSS.supports("scroll-snap-align: start");

  const supportsIntersectionObserver =
    typeof window !== "undefined" &&
    "IntersectionObserver" in window &&
    "IntersectionObserverEntry" in window &&
    "intersectionRatio" in window.IntersectionObserverEntry.prototype;

  return supportsScrollSnap && supportsIntersectionObserver;
})();

function hasAncestorTrap(sheet: Controller): boolean {
  const ancestor = sheet.sheetRegistry?.findContainingSheet(
    sheet.rootElement,
    sheet
  );
  const resolved = ancestor?.resolvedSwipeTrap;
  return resolved === "vertical" || resolved === "both";
}

export function resolveSwipeTrap(sheet: Controller) {
  const trap = sheet.swipeTrap;
  const { x, y } =
    typeof trap === "boolean" ? { x: trap, y: trap } : (trap ?? {});
  const horizontal = sheet.isHorizontalTrack;
  const appleModalTrap =
    capabilities.isAppleMobile && sheet.inertOutside && !hasAncestorTrap(sheet);

  const trapHorizontal = x ?? horizontal;
  const trapVertical =
    appleModalTrap ||
    (horizontal ? y : !capabilities.isAndroidChromiumBrowser && (y ?? true));

  if (trapHorizontal) {
    return trapVertical ? "both" : "horizontal";
  }

  return trapVertical ? "vertical" : "none";
}

function preventsDismissal(sheet: Controller) {
  return sheet.role === "alertdialog" || !sheet.swipeDismissal;
}

export function edgeAlignedNoOvershoot(sheet: Controller) {
  return (
    !sheet.swipeOvershoot &&
    (!sheet.isCenteredTrack || preventsDismissal(sheet))
  );
}

/** A sheet that blocks swipe dismissal can still allow travel between detents. */
export function resolveSwipeMode(sheet: Controller, supported: boolean) {
  if (!sheet.swipe || !supported) {
    return sheet.isClosed ? "enabled" : "disabled";
  }
  if (!sheet.isOpen || !preventsDismissal(sheet)) {
    return "enabled";
  }
  if (sheet.detentsConfig) {
    return "detents";
  }
  return !sheet.edgeAlignedNoOvershoot && capabilities.isWebKit
    ? "small-spacer"
    : "disabled";
}
