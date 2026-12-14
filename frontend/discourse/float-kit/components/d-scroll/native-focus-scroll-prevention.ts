import { modifier } from "ember-modifier";
import { isCloneElement } from "discourse/float-kit/lib/utils";
import { isKeyboardVisible } from "discourse/lib/utilities";
import { capabilities } from "discourse/services/capabilities";
import {
  findClosestFocusPreventionContainer,
  isColorOrSelect,
  isInsidePreventionContainer,
  isNearViewportBottom,
  isPasswordRelatedInput,
} from "./focus-scroll-utils.ts";
import isTextInput from "./is-text-input.ts";

interface FocusJob {
  clone: HTMLElement;
  timeout: ReturnType<typeof setTimeout>;
}

const pendingFocusJobs = new Map<HTMLElement, FocusJob>();
const preventers = new Set<HTMLElement>();
let removeListeners: (() => void) | null | undefined;

function cancelPendingFocusJob(focusPreventionContainer: HTMLElement) {
  const job = pendingFocusJobs.get(focusPreventionContainer);

  if (!job) {
    return;
  }

  clearTimeout(job.timeout);
  job.clone.remove();
  pendingFocusJobs.delete(focusPreventionContainer);
}

function schedulePendingFocusJob(
  focusPreventionContainer: HTMLElement,
  relatedTarget: HTMLElement,
  clone: HTMLElement
) {
  cancelPendingFocusJob(focusPreventionContainer);

  const job = {
    clone,
    timeout: setTimeout(() => {
      if (pendingFocusJobs.get(focusPreventionContainer) !== job) {
        return;
      }

      pendingFocusJobs.delete(focusPreventionContainer);

      try {
        if (
          relatedTarget.isConnected &&
          findClosestFocusPreventionContainer(relatedTarget) ===
            focusPreventionContainer &&
          isInsidePreventionContainer(relatedTarget)
        ) {
          relatedTarget.focus({ preventScroll: true });
        }
      } finally {
        clone.remove();
      }
    }, 32),
  };

  pendingFocusJobs.set(focusPreventionContainer, job);
}

function setupGlobalListeners() {
  const handleTouchStart = (event: TouchEvent) => {
    const target = event.target as Element | null;
    if (isInsidePreventionContainer(target)) {
      const focusPreventionContainer =
        findClosestFocusPreventionContainer(target);
      focusPreventionContainer?.focus({ preventScroll: true });
      document.removeEventListener("touchstart", handleTouchStart, {
        capture: true,
      });
    }
  };

  function listenForTouchStart() {
    document.addEventListener("touchstart", handleTouchStart, {
      capture: true,
      passive: false,
    });
  }

  const handleBlur = (event: FocusEvent) => {
    const { target, relatedTarget } = event as FocusEvent & {
      target: Element;
      relatedTarget: Element | null;
    };

    if (!relatedTarget) {
      listenForTouchStart();
      return;
    }

    if (!isInsidePreventionContainer(relatedTarget)) {
      return;
    }

    const focusPreventionContainer =
      findClosestFocusPreventionContainer(relatedTarget);

    if (isColorOrSelect(relatedTarget)) {
      listenForTouchStart();
    } else if (!isTextInput(relatedTarget)) {
      return;
    }

    if (isCloneElement(target)) {
      return;
    }

    if (
      !isPasswordRelatedInput(relatedTarget) &&
      isTextInput(target) &&
      isNearViewportBottom(target)
    ) {
      const clone = target.cloneNode(false) as HTMLElement;
      clone.removeAttribute("id");
      clone.setAttribute("data-d-scroll-clone", "true");
      clone.style.setProperty("position", "fixed");
      clone.style.setProperty("left", "0");
      clone.style.setProperty("top", "0");
      clone.style.setProperty("transform", "translateY(-3000px) scale(0)");
      document.documentElement.appendChild(clone);
      clone.focus({ preventScroll: true });
      schedulePendingFocusJob(focusPreventionContainer!, relatedTarget, clone);
    } else {
      relatedTarget.focus({ preventScroll: true });
    }
  };

  const handleTouchEnd = (event: TouchEvent) => {
    const target = event.target as Element | null;
    if (
      target === document.activeElement &&
      isTextInput(target) &&
      !isKeyboardVisible() &&
      isInsidePreventionContainer(target)
    ) {
      const focusPreventionContainer =
        findClosestFocusPreventionContainer(target);
      focusPreventionContainer?.focus({ preventScroll: true });
    }
  };

  const handleFocusIn = (event: FocusEvent) => {
    const target = event.target as
      | ((HTMLInputElement | HTMLTextAreaElement) & {
          dScrollFocusedBefore?: boolean;
        })
      | null;
    if (
      target &&
      "setSelectionRange" in target &&
      (["password", "search", "tel", "text", "url"].includes(target.type) ||
        target instanceof HTMLTextAreaElement) &&
      target.dScrollFocusedBefore !== true
    ) {
      const length = target.value?.length ?? 0;
      target.setSelectionRange?.(length, length);
      target.dScrollFocusedBefore = true;
    }
  };

  document.addEventListener("blur", handleBlur, {
    capture: true,
    passive: false,
  });
  document.addEventListener("touchstart", handleTouchStart, {
    capture: true,
    passive: true,
  });
  document.addEventListener("touchend", handleTouchEnd, {
    capture: true,
    passive: true,
  });
  document.addEventListener("focusin", handleFocusIn);

  return () => {
    document.removeEventListener("blur", handleBlur, { capture: true });
    document.removeEventListener("touchstart", handleTouchStart, {
      capture: true,
    });
    document.removeEventListener("touchend", handleTouchEnd, { capture: true });
    document.removeEventListener("focusin", handleFocusIn);
    for (const container of pendingFocusJobs.keys()) {
      cancelPendingFocusJob(container);
    }
  };
}

export default modifier(
  (
    focusPreventionContainer: HTMLElement,
    [enabled]: [boolean | null | undefined]
  ) => {
    if (!enabled) {
      return;
    }

    focusPreventionContainer.setAttribute(
      "data-d-scroll-focus-prevention",
      "true"
    );
    if (capabilities.isWebKit && capabilities.isAppleMobile) {
      removeListeners ??= setupGlobalListeners();
    }
    preventers.add(focusPreventionContainer);

    return () => {
      focusPreventionContainer.removeAttribute(
        "data-d-scroll-focus-prevention"
      );
      cancelPendingFocusJob(focusPreventionContainer);
      preventers.delete(focusPreventionContainer);
      if (!preventers.size) {
        removeListeners?.();
        removeListeners = null;
      }
    };
  }
);
