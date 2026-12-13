import { EVENTS } from "../state-machine-events.js";

export default class OpennessState {
  #machine;

  constructor(machine) {
    this.#machine = machine;
  }

  get isOpen() {
    return this.#machine.current === "open";
  }

  get isClosing() {
    return this.#machine.current === "closing";
  }

  get isOpening() {
    return (
      this.#machine.current === "opening" ||
      this.#machine.matches("closed.status:preparing-opening") ||
      this.#machine.matches("closed.status:preparing-open")
    );
  }

  get isClosed() {
    return this.#machine.current === "closed";
  }

  get isClosedPending() {
    return this.#machine.matches("closed.status:pending");
  }

  get isClosedSafeToUnmount() {
    return this.#machine.matches("closed.status:safe-to-unmount");
  }

  get isClosedFlushing() {
    return (
      this.#machine.matches("closed.status:flushing-to-preparing-open") ||
      this.#machine.matches("closed.status:flushing-to-preparing-opening")
    );
  }

  get isScrollOngoing() {
    return this.#machine.matches("open.scroll:ongoing");
  }

  get isScrollEnded() {
    return this.#machine.matches("open.scroll:ended");
  }

  get areScrollEndedAfterPaintEffectsRun() {
    return (
      this.isScrollEnded &&
      this.#machine.matches("open.scroll:ended.afterPaintEffectsRun:true")
    );
  }

  get isSwipeOngoing() {
    return this.#machine.matches("open.swipe:ongoing");
  }

  get isMoveOngoing() {
    return this.#machine.matches("open.move:ongoing");
  }

  get current() {
    return this.#machine.current;
  }

  scrollStart() {
    if (!this.isScrollOngoing) {
      this.#sendOpenEvent("scroll", EVENTS.SCROLL_START);
    }
  }

  scrollEnd() {
    if (this.isScrollOngoing) {
      this.#sendOpenEvent("scroll", EVENTS.SCROLL_END);
    }
  }

  markScrollEndedAfterPaintEffectsRun() {
    this.#machine.send({
      machine: "openness:open.scroll:ended.afterPaintEffectsRun",
      type: EVENTS.OCCURRED,
    });
  }

  swipeStart() {
    this.#sendOpenEvent("swipe", EVENTS.SWIPE_START);
  }

  swipeEnd() {
    this.#sendOpenEvent("swipe", EVENTS.SWIPE_END);
  }

  swipeReset() {
    this.#sendOpenEvent("swipe", EVENTS.SWIPE_RESET);
  }

  completeAnimation() {
    this.#machine.send(EVENTS.NEXT);
  }

  moveStart() {
    this.#sendOpenEvent("move", EVENTS.MOVE_START);
  }

  moveEnd() {
    this.#sendOpenEvent("move", EVENTS.MOVE_END);
  }

  readyToOpen(skipOpening) {
    this.#machine.send({ type: EVENTS.READY_TO_OPEN, skipOpening });
  }

  advanceClosedStatus() {
    this.#machine.send({
      machine: "openness:closed.status",
      type: "",
    });
  }

  send(messageOrType, context) {
    this.#machine.sendUnscoped(messageOrType, context);
  }

  #sendOpenEvent(region, type) {
    this.#machine.send(type, { machine: `openness:open.${region}` });
  }
}
