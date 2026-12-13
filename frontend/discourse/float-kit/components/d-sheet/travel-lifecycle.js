const NEVER_CANCELLED = () => false;

export default class TravelLifecycle {
  #cancellationCallbacks = new Set();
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

  onCancel(callback) {
    if (this.cancelled) {
      callback();
      return () => {};
    }

    this.#cancellationCallbacks.add(callback);
    return () => this.#cancellationCallbacks.delete(callback);
  }

  requestFrame(callback) {
    if (this.cancelled) {
      return;
    }

    let frame;
    const stopWatchingCancellation = this.onCancel(() =>
      cancelAnimationFrame(frame)
    );
    frame = requestAnimationFrame((timestamp) => {
      stopWatchingCancellation();
      if (!this.cancelled) {
        callback(timestamp);
      }
    });

    return frame;
  }

  waitForAnimation(animation, onFinish) {
    return new Promise((resolve) => {
      let settled = false;
      let stopWatchingCancellation;

      const settle = (finished) => {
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
