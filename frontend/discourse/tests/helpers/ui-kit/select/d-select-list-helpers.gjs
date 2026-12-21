import {
  fillIn,
  find,
  findAll,
  getRootElement,
  render,
} from "@ember/test-helpers";
import DSelectList from "discourse/ui-kit/select/d-select-list";

export const FRUIT = [
  { id: 1, name: "Apple" },
  { id: 2, name: "Banana" },
  { id: 3, name: "Cherry" },
  { id: 4, name: "Date" },
];

/** An async source over a fixed list that records each query it receives. */
export function fruitLoader(calls = []) {
  return async (filter) => {
    calls.push(filter);
    const query = (filter ?? "").toLowerCase();
    return FRUIT.filter((item) => item.name.toLowerCase().includes(query));
  };
}

/**
 * A source that answers at once until `hold()`, then waits for `release()`. A held request keeps
 * a test waiter open, so while one is pending the test must not await a settling helper.
 */
export function gatedLoader() {
  const pending = [];
  let holding = false;
  const answer = (filter) =>
    FRUIT.filter((item) =>
      item.name.toLowerCase().includes((filter ?? "").toLowerCase())
    );
  const load = async (filter) => {
    if (!holding) {
      return answer(filter);
    }
    return new Promise((resolve) =>
      pending.push(() => resolve(answer(filter)))
    );
  };
  return {
    load,
    hold: () => (holding = true),
    release: () => {
      holding = false;
      pending.splice(0).forEach((fn) => fn());
    },
  };
}

/** Moves focus without waiting for settledness, for use while a request is held open. */
export function moveFocusNow(to) {
  const from = document.activeElement;
  from?.dispatchEvent(new FocusEvent("blur", { relatedTarget: to }));
  from?.dispatchEvent(
    new FocusEvent("focusout", { bubbles: true, relatedTarget: to })
  );
  to.focus();
  to.dispatchEvent(new FocusEvent("focus", { relatedTarget: from }));
  to.dispatchEvent(
    new FocusEvent("focusin", { bubbles: true, relatedTarget: from })
  );
}

/** Runs a helper and returns the event a window listener saw after every handler ran. */
export async function dispatched(eventType, trigger) {
  let seen;
  const record = (event) => (seen = event);
  window.addEventListener(eventType, record);
  try {
    await trigger();
  } finally {
    window.removeEventListener(eventType, record);
  }
  return seen;
}

export function root(selector = ".d-select.--list") {
  return find(selector);
}

export function input(scope = ".d-select.--list") {
  return find(`${scope} input.d-select__filter`);
}

export function listbox(scope = ".d-select.--list") {
  return find(`${scope} [role="listbox"]`);
}

export function rows(scope = ".d-select.--list") {
  return findAll(`${scope} [role="option"]`);
}

export function rowNames(scope) {
  return rows(scope).map((row) => row.textContent.trim());
}

export function activeRow(scope = ".d-select.--list") {
  return find(`${scope} [role="option"].--active`);
}

export function chips(scope = ".d-select.--list") {
  return findAll(`${scope} .d-select__chips .d-select__chip`);
}

export function chipButtons(scope = ".d-select.--list") {
  return findAll(`${scope} .d-select__chips .d-select__chip-remove`);
}

export async function type(text, scope) {
  await fillIn(input(scope), text);
}

/**
 * Renders a DSelectList named "Fruit" whose value lives in `held`. `opts` carries the source
 * and whatever else a test varies.
 */
export async function renderList(held, opts = {}) {
  const setHeld = (next) => (held.value = next);
  await render(
    <template>
      <DSelectList
        @hideSelected={{opts.hideSelected}}
        @kind={{opts.kind}}
        @load={{opts.load}}
        @maximum={{opts.maximum}}
        @multiple={{opts.multiple}}
        @onChange={{setHeld}}
        @options={{opts.options}}
        @resolveValue={{opts.resolveValue}}
        @searchIcon={{opts.searchIcon}}
        @texts={{hash ariaLabel="Fruit"}}
        @value={{held.value}}
      />
    </template>
  );
}

/**
 * Records every distinct "query|pending|skeleton" state the header renders. Polling cannot see
 * the pending-only state, because test timers shorten the skeleton delay to a single tick.
 */
export function recordHeaderFrames() {
  const frames = [];
  const record = () => {
    const parts = ["query", "pending", "skeleton"].map((key) =>
      find(`.test-${key}`)?.textContent.trim()
    );
    const frame = parts.join("|");
    if (parts.every((part) => part !== undefined) && frames.at(-1) !== frame) {
      frames.push(frame);
    }
  };
  const observer = new MutationObserver(record);
  observer.observe(getRootElement(), {
    characterData: true,
    childList: true,
    subtree: true,
  });
  return {
    stop() {
      observer.disconnect();
      return frames;
    },
  };
}
