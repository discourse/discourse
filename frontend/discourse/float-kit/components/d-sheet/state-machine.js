import { tracked } from "@glimmer/tracking";
import { cancel, schedule } from "@ember/runloop";
import { manuallyTrack } from "discourse/lib/tracked-tools";
import StateMachineDefinition, {
  changedStates,
} from "./state-machine-definition.js";

const TIMING = Object.freeze({
  AFTER_PAINT: "after-paint",
  BEFORE_PAINT: "before-paint",
  IMMEDIATE: "immediate",
});

const TYPE = Object.freeze({
  ENTER: "enter",
  EXIT: "exit",
  TRANSITION: "transition",
});

function asArray(value) {
  return Array.isArray(value) ? value : [value];
}

function includesAny(values, candidates) {
  return candidates.some((candidate) => values.includes(candidate));
}

function createRevisions() {
  return { all: tracked(0), reactive: tracked(0) };
}

class StateMachineSelector {
  #includeSilentUpdates;
  #machine;
  #machinePath;

  constructor(machine, machinePath, { includeSilentUpdates = false } = {}) {
    this.#machine = machine;
    this.#machinePath = machinePath;
    this.#includeSilentUpdates = includeSilentUpdates;
  }

  get current() {
    return this.#machine.stateValue(
      this.#machinePath,
      this.#includeSilentUpdates
    );
  }

  get lastProcessedMessage() {
    return this.#machine.lastProcessedMessage;
  }

  matches(state) {
    return this.#machine.matches(
      this.#resolveStatePath(state),
      this.#includeSilentUpdates,
      this.#machinePath
    );
  }

  toStrings() {
    return this.#machine.scopedStatePaths(
      this.#machinePath,
      this.#includeSilentUpdates
    );
  }

  send(message, context = {}) {
    return this.#machine.send(message, {
      machine: this.#machinePath,
      ...context,
    });
  }

  sendUnscoped(message, context = {}) {
    return this.#machine.send(message, context);
  }

  subscribe(options) {
    return this.#machine.subscribe({
      ...options,
      state: asArray(options.state).map((state) =>
        this.#resolveStatePath(state)
      ),
    });
  }

  #resolveStatePath(state) {
    return this.#machine.resolveStatePath(this.#machinePath, state);
  }
}

export default class StateMachine {
  lastProcessedMessage = null;
  #activeStatePaths;
  #definition;
  #actions = { enter: [], exit: [], transition: [], timed: [] };
  #isDestroyed = false;
  #isProcessingQueue = false;
  #messageQueue = [];
  #publishedStatePaths;
  #revisions = createRevisions();
  #revisionsByMachine = new Map();

  constructor(machineDefinitions, { guards = {} } = {}) {
    this.#definition = new StateMachineDefinition(machineDefinitions, guards);
    this.#activeStatePaths = this.#definition.initialStatePaths();
    this.#publishedStatePaths = [...this.#activeStatePaths];
  }

  select(machinePath, options) {
    if (!this.#definition.hasMachine(machinePath)) {
      throw new Error(`Unknown state machine '${machinePath}'`);
    }

    return new StateMachineSelector(this, machinePath, options);
  }

  send(message, context = {}) {
    if (this.#isDestroyed) {
      return false;
    }

    this.#messageQueue.push(this.#normalizeMessage(message, context));

    if (this.#isProcessingQueue) {
      return true;
    }

    return this.#processQueue();
  }

  subscribe({
    timing = TIMING.IMMEDIATE,
    state,
    transition = null,
    callback,
    guard = true,
    type = TYPE.ENTER,
  }) {
    if (this.#isDestroyed) {
      return () => {};
    }

    if (!Object.values(TIMING).includes(timing)) {
      throw new Error(`Unknown state effect timing '${timing}'`);
    }

    if (!Object.values(TYPE).includes(type)) {
      throw new Error(`Unknown state effect type '${type}'`);
    }

    if (type === TYPE.TRANSITION && timing !== TIMING.IMMEDIATE) {
      throw new Error("Transition effects must use immediate timing");
    }

    const subscription = {
      callback,
      guard,
      cancelPending: null,
      state: asArray(state),
      timing,
      transition: transition === null ? null : asArray(transition),
      type,
    };

    const group = timing === TIMING.IMMEDIATE ? type : "timed";
    this.#actions[group].push(subscription);

    return () => {
      this.#cancelPending(subscription);
      this.#actions[group] = this.#actions[group].filter(
        (action) => action !== subscription
      );
    };
  }

  matches(statePath, includeSilentUpdates = false, machinePath = null) {
    this.#consumeRevision(includeSilentUpdates, machinePath);
    return this.#definition.matches(this.#activeStatePaths, statePath);
  }

  stateValue(machinePath, includeSilentUpdates = false) {
    this.#consumeRevision(includeSilentUpdates, machinePath);
    return this.#definition.stateValue(this.#activeStatePaths, machinePath);
  }

  scopedStatePaths(machinePath, includeSilentUpdates = false) {
    this.#consumeRevision(includeSilentUpdates, machinePath);
    return this.#definition.scopedStatePaths(
      this.#activeStatePaths,
      machinePath
    );
  }

  toStrings(includeSilentUpdates = false) {
    this.#consumeRevision(includeSilentUpdates);
    return [...this.#activeStatePaths];
  }

  resolveStatePath(machinePath, state) {
    return this.#definition.resolveStatePath(machinePath, state);
  }

  cleanup() {
    if (this.#isDestroyed) {
      return;
    }

    this.#isDestroyed = true;

    for (const subscription of this.#actions.timed) {
      this.#cancelPending(subscription);
    }
    for (const group of Object.keys(this.#actions)) {
      this.#actions[group] = [];
    }
    this.#messageQueue = [];
    this.#revisionsByMachine.clear();
  }

  #normalizeMessage(message, context) {
    const normalizedMessage =
      typeof message === "string"
        ? { ...context, type: message }
        : { ...context, ...message };

    if (typeof normalizedMessage.type !== "string") {
      throw new Error("State machine messages require a string type");
    }

    return normalizedMessage;
  }

  #processQueue() {
    let anyStateChanged = false;
    let reactiveStateChanged = false;
    const previousActiveStatePaths = this.#activeStatePaths;
    this.#isProcessingQueue = true;

    try {
      while (this.#messageQueue.length > 0) {
        const message = this.#messageQueue.shift();
        const result = this.#definition.transition(
          this.#activeStatePaths,
          message
        );

        if (result) {
          anyStateChanged = true;
          reactiveStateChanged ||= result.reactive;
          this.#activeStatePaths = result.nextStatePaths;
          this.#dispatchImmediateActions(result, message);
        }

        this.lastProcessedMessage = message;
      }
    } finally {
      this.#messageQueue.length = 0;
      this.#isProcessingQueue = false;

      if (anyStateChanged) {
        this.#revisions.all.value++;
        this.#incrementMachineRevisions(
          previousActiveStatePaths,
          this.#activeStatePaths,
          "all"
        );
      }

      if (reactiveStateChanged) {
        this.#revisions.reactive.value++;
        this.#incrementMachineRevisions(
          this.#publishedStatePaths,
          this.#activeStatePaths,
          "reactive"
        );
        this.#publishTimedSubscriptions();
      }
    }

    return anyStateChanged;
  }

  #dispatchImmediateActions(result, message) {
    this.#runActions(TYPE.EXIT, result, message);
    this.#runActions(TYPE.TRANSITION, result, message);
    this.#runActions(TYPE.ENTER, result, message);
  }

  #runActions(type, result, message) {
    const changedStatePaths =
      type === TYPE.ENTER ? result.enteredStatePaths : result.exitedStatePaths;
    for (const subscription of this.#actions[type]) {
      if (
        !includesAny(changedStatePaths, subscription.state) ||
        !this.#matchesTransition(subscription, message) ||
        !this.#guardPasses(subscription, result.previousStatePaths, message)
      ) {
        continue;
      }

      subscription.callback(message);
    }
  }

  #publishTimedSubscriptions() {
    const previous = this.#publishedStatePaths;
    const { enteredStatePaths, exitedStatePaths } = changedStates(
      previous,
      this.#activeStatePaths
    );
    this.#publishedStatePaths = [...this.#activeStatePaths];

    for (const subscription of this.#actions.timed) {
      const onExit = subscription.type === TYPE.EXIT;
      const applies = onExit ? exitedStatePaths : enteredStatePaths;
      const opposite = onExit ? enteredStatePaths : exitedStatePaths;

      if (includesAny(opposite, subscription.state)) {
        this.#cancelPending(subscription);
      }

      if (
        includesAny(applies, subscription.state) &&
        this.#matchesTransition(subscription, this.lastProcessedMessage)
      ) {
        this.#scheduleAction(subscription, previous);
      }
    }
  }

  #cancelPending(subscription) {
    subscription.cancelPending?.();
    subscription.cancelPending = null;
  }

  #scheduleAction(subscription, previous) {
    this.#cancelPending(subscription);

    const run = () => {
      subscription.cancelPending = null;
      const message = this.lastProcessedMessage;
      if (
        this.#timedStateStillApplies(subscription) &&
        this.#guardPasses(subscription, previous, message)
      ) {
        subscription.callback(message);
      }
    };

    const task = schedule("afterRender", () => {
      if (subscription.timing === TIMING.AFTER_PAINT) {
        const frame = requestAnimationFrame(run);
        subscription.cancelPending = () => cancelAnimationFrame(frame);
      } else {
        run();
      }
    });
    subscription.cancelPending = () => cancel(task);
  }

  #timedStateStillApplies(subscription) {
    const matches = subscription.state.some((statePath) =>
      this.#definition.matches(this.#activeStatePaths, statePath)
    );

    return subscription.type === TYPE.EXIT ? !matches : matches;
  }

  #guardPasses(subscription, previousStatePaths, message) {
    return typeof subscription.guard === "function"
      ? subscription.guard(previousStatePaths, message)
      : subscription.guard;
  }

  #matchesTransition(subscription, message) {
    return (
      !subscription.transition || subscription.transition.includes(message.type)
    );
  }

  #consumeRevision(includeSilentUpdates, machinePath = null) {
    const revisions = machinePath
      ? this.#machineRevisions(machinePath)
      : this.#revisions;
    const revision = includeSilentUpdates ? revisions.all : revisions.reactive;
    manuallyTrack(revision.value);
  }

  #incrementMachineRevisions(previousStatePaths, nextStatePaths, type) {
    for (const [machinePath, revisions] of this.#revisionsByMachine) {
      const previousSelection = this.#definition.scopedStatePaths(
        previousStatePaths,
        machinePath
      );
      const nextSelection = this.#definition.scopedStatePaths(
        nextStatePaths,
        machinePath
      );

      if (
        previousSelection.length !== nextSelection.length ||
        previousSelection.some(
          (statePath, index) => statePath !== nextSelection[index]
        )
      ) {
        revisions[type].value++;
      }
    }
  }

  #machineRevisions(machinePath) {
    let revisions = this.#revisionsByMachine.get(machinePath);
    if (!revisions) {
      revisions = createRevisions();
      this.#revisionsByMachine.set(machinePath, revisions);
    }

    return revisions;
  }
}
