const NEVER_CANCELLED = () => false;

/** Cancels outstanding animation frames and settles their completion promises. */
export default class TravelLifecycle {
  #cancellationCallbacks = new Set<() => void>();
  #cancelled = false;
  #isTravelCancelled;

  constructor(isTravelCancelled = NEVER_CANCELLED) {
    this.#isTravelCancelled = isTravelCancelled;
  }

  get cancelled() {
    return this.#cancelled || this.#isTravelCancelled();
  }

  cancel() {
    if (this.#cancelled) {
      return;
    }

    this.#cancelled = true;

    for (const callback of [...this.#cancellationCallbacks]) {
      callback();
    }
    this.#cancellationCallbacks.clear();
  }

  onCancel(callback: () => void): () => void {
    if (this.cancelled) {
      callback();
      return () => {};
    }

    this.#cancellationCallbacks.add(callback);
    return () => this.#cancellationCallbacks.delete(callback);
  }

  requestFrame(callback: FrameRequestCallback) {
    if (this.cancelled) {
      return;
    }

    let frame: number | undefined = undefined;
    const stopWatchingCancellation = this.onCancel(() =>
      cancelAnimationFrame(frame!)
    );
    frame = requestAnimationFrame((timestamp) => {
      stopWatchingCancellation();
      if (!this.cancelled) {
        callback(timestamp);
      }
    });

    return frame;
  }

  waitForAnimation(animation: Animation, onFinish?: () => void) {
    return new Promise<void>((resolve) => {
      let settled = false;
      let stopWatchingCancellation: (() => void) | undefined = undefined;

      const settle = (finished: boolean) => {
        if (settled) {
          return;
        }

        settled = true;
        if (finished) {
          onFinish?.();
        }
        animation.removeEventListener("finish", handleFinish);
        animation.removeEventListener("cancel", handleCancel);
        stopWatchingCancellation?.();
        resolve();
      };
      const handleFinish = () => settle(true);
      const handleCancel = () => settle(false);

      animation.addEventListener("finish", handleFinish);
      animation.addEventListener("cancel", handleCancel);
      stopWatchingCancellation = this.onCancel(() => {
        handleCancel();
        animation.cancel();
      });
    });
  }
}
