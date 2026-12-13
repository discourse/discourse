import { EVENTS } from "../state-machine-events.js";

export default class StagingState {
  #machine;

  constructor(machine) {
    this.#machine = machine;
  }

  get isNone() {
    return this.current === "none";
  }

  get isOpening() {
    return this.current === "opening";
  }

  get isOpen() {
    return this.current === "open";
  }

  get isStepping() {
    return this.current === "stepping";
  }

  get isClosing() {
    return this.current === "closing";
  }

  get isGoingDown() {
    return this.current === "going-down";
  }

  get isGoingUp() {
    return this.current === "going-up";
  }

  get isAnimating() {
    return !this.isNone;
  }

  get current() {
    return this.#machine.current;
  }

  matches(state) {
    return this.#machine.matches(state);
  }

  openPrepared() {
    this.#machine.send(EVENTS.OPEN_PREPARED);
  }

  actuallyClose(skipClosing = false) {
    this.#machine.send(EVENTS.ACTUALLY_CLOSE, { skipClosing });
  }

  actuallyStep(detent, behavior) {
    this.#machine.send({ type: EVENTS.ACTUALLY_STEP, detent, behavior });
  }

  advance() {
    this.#machine.send(EVENTS.NEXT);
  }

  goDown() {
    this.#machine.send(EVENTS.GO_DOWN);
  }

  goUp() {
    this.#machine.send(EVENTS.GO_UP);
  }
}
