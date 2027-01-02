import { ajax } from "discourse/lib/ajax";

export const AUTH_POPUP_CHANNEL = "discourse:auth-popup";

const POLL_INTERVAL_MS = 3000;
const MAX_WAIT_MS = 5 * 60 * 1000;

// Session polling also works when a provider's COOP policy severs the opener.
export default class AuthPopup {
  #attempt;

  focus() {
    if (this.#attempt && !this.#attempt.popup.closed) {
      this.#attempt.popup.focus?.();
      return true;
    }
    this.stop();
    return false;
  }

  open(
    url,
    {
      features,
      onSuccess,
      onTimeout,
      cancelOnReturn = false,
      closeOnTimeout = true,
    } = {}
  ) {
    if (this.focus()) {
      return true;
    }

    let popup;
    try {
      popup = window.open(url, "_blank", features);
    } catch {
      return false;
    }
    if (!popup) {
      return false;
    }

    // Keep the handle for polling/cleanup, but never let the provider navigate
    // the parent via window.opener.
    try {
      popup.opener = null;
    } catch {
      popup.close();
      return false;
    }
    const attempt = {
      popup,
      onSuccess,
      onTimeout,
      cancelOnReturn,
      inFlight: false,
    };
    this.#attempt = attempt;
    if (cancelOnReturn) {
      try {
        attempt.channel = new BroadcastChannel(AUTH_POPUP_CHANNEL);
        attempt.channel.onmessage = () => this.#poll(attempt, true);
      } catch {}
    }
    attempt.timeout = setTimeout(() => {
      this.stop({ closeWindow: closeOnTimeout });
      onTimeout?.();
    }, MAX_WAIT_MS);
    return true;
  }

  navigate(url, prepare) {
    const attempt = this.#attempt;
    const proceed = () => {
      if (!attempt || this.#attempt !== attempt) {
        return;
      }
      // Before the first navigation, closed really does mean cancelled.
      if (attempt.popup.closed) {
        this.stop();
        return;
      }
      try {
        attempt.popup.location.replace(url);
        this.startPolling();
      } catch {
        this.stop();
      }
    };
    if (prepare) {
      Promise.resolve()
        .then(prepare)
        .then(proceed, () => {
          if (this.#attempt === attempt) {
            this.stop();
          }
        });
    } else {
      proceed();
    }
  }

  startPolling() {
    const attempt = this.#attempt;
    if (!attempt || attempt.interval) {
      return;
    }
    attempt.started = true;
    attempt.onFocus = () => {
      if (document.visibilityState === "hidden" || !attempt.popup.closed) {
        return;
      }
      clearTimeout(attempt.focusTimer);
      // COOP also marks a handle closed. Only treat it as cancellation after
      // the user returns to the parent and a final session check fails.
      attempt.focusTimer = setTimeout(() => {
        attempt.cancelOnFailure = true;
        this.#poll(attempt);
      }, 1000);
    };
    if (attempt.cancelOnReturn) {
      window.addEventListener("focus", attempt.onFocus);
      document.addEventListener("visibilitychange", attempt.onFocus);
    }
    attempt.interval = setInterval(() => this.#poll(attempt), POLL_INTERVAL_MS);
  }

  stop({ closeWindow = true } = {}) {
    const attempt = this.#attempt;
    this.#attempt = null;
    if (attempt) {
      clearInterval(attempt.interval);
      clearTimeout(attempt.timeout);
      clearTimeout(attempt.focusTimer);
      attempt.channel?.close();
      window.removeEventListener("focus", attempt.onFocus);
      document.removeEventListener("visibilitychange", attempt.onFocus);
      try {
        if (closeWindow) {
          attempt.popup.close();
        }
      } catch {}
    }
  }

  async #poll(attempt, recheck = false) {
    if (this.#attempt !== attempt || !attempt.started) {
      return;
    }
    if (attempt.inFlight) {
      attempt.recheck ||= recheck;
      return;
    }
    attempt.cancelOnFailure ||=
      attempt.cancelOnReturn && attempt.popup.closed && document.hasFocus();
    attempt.inFlight = true;
    try {
      await ajax("/session/current.json");
      if (this.#attempt === attempt) {
        this.stop();
        attempt.onSuccess?.();
      }
    } catch (error) {
      if (
        this.#attempt === attempt &&
        attempt.cancelOnFailure &&
        attempt.channel &&
        (error.jqXHR?.status ?? error.status) === 404
      ) {
        // Stop ordinary polling after cancellation. A COOP-detached popup may
        // still finish later: retain callback/focus rechecks until timeout.
        clearInterval(attempt.interval);
        attempt.interval = null;
      }
    } finally {
      attempt.inFlight = false;
      if (attempt.recheck) {
        attempt.recheck = false;
        this.#poll(attempt);
      }
    }
  }
}
