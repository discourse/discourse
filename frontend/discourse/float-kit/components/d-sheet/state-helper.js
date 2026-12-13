import ElementsState from "./state/elements.js";
import LongRunningState from "./state/long-running.js";
import OpennessState from "./state/openness.js";
import PositionState from "./state/position.js";
import SkipState from "./state/skip.js";
import StagingState from "./state/staging.js";
import StuckState from "./state/stuck.js";
import TouchState from "./state/touch.js";
import StateMachine from "./state-machine.js";
import { EVENTS, MACHINE_NAMES } from "./state-machine-events.js";
import { GUARDS, POSITION_MACHINES, SHEET_MACHINES } from "./states.js";

export default class StateHelper {
  #positionMachine = new StateMachine(POSITION_MACHINES, { guards: GUARDS });
  #sheetMachine = new StateMachine(SHEET_MACHINES, { guards: GUARDS });
  #selectors = {
    elementsReady: this.#sheetMachine.select(MACHINE_NAMES.ELEMENTS_READY),
    longRunning: this.#sheetMachine.select(MACHINE_NAMES.LONG_RUNNING),
    openness: this.#sheetMachine.select(MACHINE_NAMES.OPENNESS),
    position: this.#positionMachine.select(MACHINE_NAMES.POSITION),
    skipOpening: this.#sheetMachine.select(MACHINE_NAMES.SKIP_OPENING),
    skipClosing: this.#sheetMachine.select(MACHINE_NAMES.SKIP_CLOSING),
    staging: this.#sheetMachine.select(MACHINE_NAMES.STAGING),
    touch: this.#sheetMachine.select(MACHINE_NAMES.SCROLL_CONTAINER_TOUCH),
    frontStuck: this.#sheetMachine.select(MACHINE_NAMES.FRONT_STUCK, {
      includeSilentUpdates: true,
    }),
    backStuck: this.#sheetMachine.select(MACHINE_NAMES.BACK_STUCK, {
      includeSilentUpdates: true,
    }),
  };

  constructor() {
    const selectors = this.#selectors;
    this.elements = new ElementsState(selectors.elementsReady);
    this.longRunning = new LongRunningState(selectors.longRunning);
    this.openness = new OpennessState(selectors.openness);
    this.position = new PositionState(selectors.position);
    this.skip = new SkipState(selectors.skipOpening, selectors.skipClosing);
    this.staging = new StagingState(selectors.staging);
    this.stuck = new StuckState(selectors.frontStuck, selectors.backStuck);
    this.touch = new TouchState(selectors.touch);
  }

  beginEnterAnimation(skipOpening = false) {
    this.staging.openPrepared();
    this.position.readyToGoFront(skipOpening);
  }

  subscribe(machineName, options) {
    return this.#selectors[machineName].subscribe(options);
  }

  cleanup() {
    this.#sheetMachine.cleanup();
    this.#positionMachine.cleanup();
  }

  sendToPosition(message, context = {}) {
    return this.#positionMachine.send(message, context);
  }

  broadcastOpen() {
    this.#sheetMachine.send({ type: EVENTS.OPEN });
  }
}
