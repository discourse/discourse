import { registerDestructor } from "@ember/destroyable";
import { cancel, later } from "@ember/runloop";
import { ajax } from "discourse/lib/ajax";

const JITTER_MS = 3_000;

/**
 * Shared broadcasts only signal changes to viewer-specific data. Refetches are
 * serialized and jittered to avoid a burst of requests from every viewer.
 */
export default class ViewerScopedRefetch {
  #version = 0;
  #wanted = false;
  #timer = null;
  #destroyed = false;
  #inFlight = null;
  #apply;
  #jitterMs;
  #target;
  #url;

  constructor({ target, url, apply, jitterMs = JITTER_MS }) {
    this.#target = target;
    this.#url = url;
    this.#apply = apply;
    this.#jitterMs = jitterMs;
    registerDestructor(target, () => {
      this.#destroyed = true;
      this.invalidate();
    });
  }

  refetchSoon() {
    if (this.#destroyed) {
      return;
    }

    this.#version++;
    this.#wanted = true;
    this.#schedule();
  }

  invalidate() {
    this.#version++;
    this.#wanted = false;
    cancel(this.#timer);
    this.#timer = null;
  }

  #schedule() {
    if (this.#inFlight || this.#timer) {
      return;
    }

    const wait = Math.floor(Math.random() * this.#jitterMs);
    this.#timer = later(
      this.#target,
      () => {
        this.#timer = null;
        if (this.#wanted) {
          this.#run();
        }
      },
      wait
    );
  }

  #run() {
    const startedAtVersion = this.#version;

    this.#inFlight = ajax(this.#url)
      .then((payload) => {
        // A newer signal has already settled this viewer's state, so an older
        // response must not resurrect what it removed.
        if (startedAtVersion === this.#version) {
          this.#apply(payload);
        }
      })
      .catch(() => {
        // ignore; the next page load re-reads the per-viewer :site value
      })
      .finally(() => {
        this.#inFlight = null;
        if (this.#wanted && startedAtVersion !== this.#version) {
          this.#schedule();
        }
      });
  }
}
