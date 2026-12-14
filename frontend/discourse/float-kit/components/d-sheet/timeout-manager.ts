import { cancel } from "@ember/runloop";
import discourseLater from "discourse/lib/later";

type Task = "pendingFlush" | "scrollEnd" | "scrollPaint" | "stuckPosition";

/** Each named timer or animation frame replaces the previous one. */
export default class TimeoutManager {
  tasks = new Map<Task, () => void>();

  schedule(key: Task, callback: () => void, delay: number) {
    this.#schedule(key, callback, discourseLater, cancel, delay);
  }

  scheduleNative(key: Task, callback: () => void, delay: number) {
    this.#schedule(key, callback, setTimeout, clearTimeout, delay);
  }

  scheduleAnimationFrame(key: Task, callback: () => void) {
    this.#schedule(key, callback, requestAnimationFrame, cancelAnimationFrame);
  }

  clear(key: Task) {
    this.tasks.get(key)?.();
    this.tasks.delete(key);
  }

  cleanup() {
    for (const cancelTask of this.tasks.values()) {
      cancelTask();
    }
    this.tasks.clear();
  }

  #schedule<Handle>(
    key: Task,
    callback: () => void,
    scheduleTask: (callback: () => void, delay: number) => Handle,
    cancelTask: (handle: Handle) => void,
    delay?: number
  ) {
    this.clear(key);
    const task = scheduleTask(() => {
      this.tasks.delete(key);
      callback();
    }, delay!);
    this.tasks.set(key, () => cancelTask(task));
  }
}
