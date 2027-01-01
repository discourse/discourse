import { tracked } from "@glimmer/tracking";
import { cancel, schedule } from "@ember/runloop";
import type Controller from "./controller.ts";
import SheetGestures from "./gestures.ts";

type Phase = "mounting" | "opening" | "open" | "closing";
type Step = "up" | "down" | number;
type Move = { readonly target: number };

/** One opening of a sheet. The controller can outlive several sessions. */
export default class SheetSession {
  readonly gestures: SheetGestures;
  readonly skipOpening: boolean;
  activeDetent = 0;
  programmaticDetent: number | null = null;

  #phase = tracked<Phase>("mounting");
  #step = tracked<Move | null>(null);
  #pendingStep: Step | null = null;
  #waitingForElements = false;
  #cancelFrame?: () => void;
  #sheet: Controller;

  constructor(sheet: Controller) {
    this.#sheet = sheet;
    this.gestures = new SheetGestures(sheet);
    this.skipOpening = sheet.animationTravel.shouldSkip("entering");
  }

  get phase() {
    return this.#phase.value;
  }

  get isOpening() {
    return this.phase === "mounting" || this.phase === "opening";
  }

  get isStepping() {
    return this.#step.value !== null;
  }

  get #isCurrent() {
    return !this.#sheet.isDestroying && this.#sheet.session === this;
  }

  /** Allow the outlets to register and the initial layout to paint before travel. */
  mount() {
    const sheet = this.#sheet;
    sheet.ensurePresented();
    if (!this.skipOpening) {
      sheet.updateTravelStatus("entering");
    }
    this.#afterRender(() => {
      if (!this.skipOpening) {
        sheet.handleOpeningTravelStart();
      }
      this.#nextFrame(() => this.#nextFrame(() => this.#beginOpening()));
    });
  }

  elementsRegistered() {
    if (this.#waitingForElements && this.#sheet.elementsReady) {
      this.#waitingForElements = false;
      this.#afterRender(() => this.#beginOpening());
    }
  }

  finishOpening() {
    this.#cancelFrame?.();
    this.#phase.value = "open";
    this.#afterPaint(() =>
      this.#sheet.observerManager.setupIntersectionObserver()
    );
    this.gestures.afterPaint();
  }

  /** Coalesce requests during native scroll. Once reserved, the destination is fixed. */
  step(request: Step) {
    if (this.phase !== "open" || this.isStepping) {
      return;
    }
    if (!this.gestures.isReadyToStep) {
      this.#pendingStep = request;
      return;
    }

    const { detentManager } = this.#sheet;
    const target =
      typeof request === "number"
        ? request
        : detentManager.calculateStep(request);
    if (!detentManager.isValidDetent(target)) {
      return;
    }

    const move = { target };
    this.#step.value = move;
    this.#afterPaint(() => {
      if (!detentManager.isValidDetent(move.target)) {
        this.#finishStep(move);
        return;
      }
      this.#sheet.updateTravelStatus("stepping");
      if (this.#step.value === move) {
        this.#travelTo(move.target, () => this.#finishStep(move));
      }
    });
  }

  flushPendingStep() {
    const request = this.#pendingStep;
    this.#pendingStep = null;
    if (request !== null) {
      this.step(request);
    }
  }

  close(swipedOut = false) {
    if (!this.#isCurrent || this.phase !== "open") {
      return;
    }
    const sheet = this.#sheet;
    this.#phase.value = "closing";
    this.#step.value = null;
    this.#pendingStep = null;
    this.programmaticDetent = null;
    this.#cancelFrame?.();
    sheet.animationTravel.cancelActiveTravel();
    sheet.observerManager.cleanupIntersectionObserver();
    sheet.beginDismissal();
    if (!this.#isCurrent) {
      return;
    }

    this.gestures.dispose();

    if (swipedOut) {
      sheet.finishClosing();
    } else if (sheet.animationTravel.shouldSkip("exiting")) {
      this.#beginClosing();
    } else {
      this.#afterPaint(() => this.#beginClosing());
    }
  }

  dispose() {
    this.#cancelFrame?.();
    this.gestures.dispose();
  }

  #beginOpening() {
    const sheet = this.#sheet;
    sheet.calculateDimensionsIfReady();
    // Even an instant opening needs the mounted content's detent positions.
    if (!sheet.elementsReady && (sheet.content || !this.skipOpening)) {
      this.#waitingForElements = true;
      return;
    }
    this.#phase.value = "opening";
    const destination = sheet.prepareOpeningTravel();
    this.#travelTo(destination, () => sheet.finishOpening());
  }

  #beginClosing() {
    this.#sheet.prepareClosingTravel();
    this.#travelTo(0, () => this.#sheet.finishClosing());
  }

  #travelTo(detent: number, onFinish: () => void) {
    if (!this.#isCurrent) {
      return;
    }

    const phase = this.phase;
    this.programmaticDetent = detent;
    this.#sheet.onActiveDetentChange?.(detent);
    if (!this.#isCurrent || this.phase !== phase) {
      return;
    }

    this.#sheet.animationTravel.animateToDetent(detent, {
      runOnTravelStart: !this.isOpening || this.skipOpening,
      onFinish: () => {
        if (this.#isCurrent && this.phase === phase) {
          onFinish();
        }
      },
    });
  }

  #finishStep(move: Move) {
    if (!this.#isCurrent || this.#step.value !== move) {
      return;
    }
    this.#step.value = null;
    this.#sheet.updateTravelStatus("idleInside");
    this.#sheet.notifySettled();
  }

  #afterRender(callback: () => void) {
    if (!this.#isCurrent) {
      return;
    }
    const task = schedule("afterRender", this, this.#runScheduled, callback);
    this.#cancelFrame = () => cancel(task);
  }

  #nextFrame(callback: () => void) {
    if (!this.#isCurrent) {
      return;
    }
    const frame = requestAnimationFrame(() => this.#runScheduled(callback));
    this.#cancelFrame = () => cancelAnimationFrame(frame);
  }

  #runScheduled(callback: () => void) {
    this.#cancelFrame = undefined;
    if (this.#isCurrent) {
      callback();
    }
  }

  #afterPaint(callback: () => void) {
    this.#afterRender(() => this.#nextFrame(callback));
  }
}
