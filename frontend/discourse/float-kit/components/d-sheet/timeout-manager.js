import { cancel } from "@ember/runloop";
import discourseLater from "discourse/lib/later";

export default class TimeoutManager {
  tasks = new Map();

  schedule(key, callback, delay) {
    this.#schedule(key, callback, discourseLater, cancel, delay);
  }

  scheduleNative(key, callback, delay) {
    this.#schedule(key, callback, setTimeout, clearTimeout, delay);
  }

  scheduleAnimationFrame(key, callback) {
    this.#schedule(key, callback, requestAnimationFrame, cancelAnimationFrame);
  }

  clear(key) {
    this.tasks.get(key)?.();
    this.tasks.delete(key);
  }

  cleanup() {
    for (const cancelTask of this.tasks.values()) {
      cancelTask();
    }
    this.tasks.clear();
  }

  #schedule(key, callback, scheduleTask, cancelTask, delay) {
    this.clear(key);
    const task = scheduleTask(() => {
      this.tasks.delete(key);
      callback();
    }, delay);
    this.tasks.set(key, () => cancelTask(task));
  }
}
