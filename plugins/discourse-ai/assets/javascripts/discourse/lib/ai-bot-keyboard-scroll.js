import { tracked } from "@glimmer/tracking";

// While the keyboard is up, the posts scroll independently of the composer.
// Keep the stream's space in the topic so switching scroll roots preserves the
// document position, including when the user was near the end of the topic.
export default class AiBotKeyboardScroll {
  @tracked stream = null;

  #composer;
  #spacer;
  #fittedTop;
  #restoreFrame;
  #onScroll;
  #contentObserver;

  constructor(composer, onScroll) {
    this.#composer = composer;
    this.#onScroll = onScroll;
  }

  open(stream) {
    if (!stream || this.stream === stream) {
      return;
    }
    this.close(false);
    this.stream = stream;
    const rect = stream.getBoundingClientRect();
    // The final post's margin can collapse through the stream. Include that
    // space up to the following loading indicator when taking it out of flow.
    const nextTop = stream.nextElementSibling?.getBoundingClientRect().top;
    this.#spacer = document.createElement("div");
    this.#spacer.setAttribute("aria-hidden", "true");
    this.#spacer.style.height = `${Math.max(rect.height, (nextTop ?? rect.bottom) - rect.top)}px`;
    stream.before(this.#spacer);
    document.documentElement.classList.add("ai-bot-keyboard-scroll");
    stream.classList.add("ai-bot-keyboard-scroll__posts");
    this.fit();
    stream.scrollTop = stream.getBoundingClientRect().top - rect.top;
    stream.addEventListener("scroll", this.#onScroll, { passive: true });
    this.#contentObserver = new MutationObserver(this.#onScroll);
    this.#contentObserver.observe(stream, {
      childList: true,
      characterData: true,
      subtree: true,
    });
    stream.toggleAttribute("data-post-stream-scroll-root", true);
    stream.dispatchEvent(new Event("post-stream:scroll-root"));
    this.#onScroll();
  }

  fit() {
    const stream = this.stream;
    if (!stream) {
      return;
    }
    const bottom = this.#composer.getBoundingClientRect().top;
    const top = Math.max(
      0,
      Math.min(
        bottom,
        document.querySelector(".d-header")?.getBoundingClientRect().bottom ?? 0
      )
    );
    const rect = stream.getBoundingClientRect();
    const column = this.#spacer.getBoundingClientRect();
    this.#fittedTop = top;
    stream.style.setProperty(
      "--stream-top",
      `${stream.offsetTop + top - rect.top}px`
    );
    stream.style.setProperty(
      "--stream-left",
      `${stream.offsetLeft + column.left - rect.left}px`
    );
    stream.style.setProperty("--stream-width", `${column.width}px`);
    stream.style.setProperty(
      "--stream-height",
      `${Math.max(1, bottom - top)}px`
    );
  }

  close(restore) {
    cancelAnimationFrame(this.#restoreFrame);
    const stream = this.stream;
    if (!stream) {
      return;
    }
    // A streamed reply or uncloaked post can move the reading position without
    // firing a scroll event. Capture it while the stream still owns scrolling.
    const anchor = restore ? this.#readingPosition() : null;
    this.#contentObserver.disconnect();
    this.stream = null;
    stream.removeEventListener("scroll", this.#onScroll);
    stream.classList.remove("ai-bot-keyboard-scroll__posts");
    for (const property of [
      "--stream-top",
      "--stream-left",
      "--stream-width",
      "--stream-height",
    ]) {
      stream.style.removeProperty(property);
    }
    document.documentElement.classList.remove("ai-bot-keyboard-scroll");
    this.#spacer.remove();
    stream.removeAttribute("data-post-stream-scroll-root");
    stream.dispatchEvent(new Event("post-stream:scroll-root"));
    if (anchor) {
      const { id, top } = anchor;
      const restorePosition = () => {
        const post = stream.querySelector(`[data-post-number="${id}"]`);
        if (post && stream.isConnected) {
          window.scrollBy(0, post.getBoundingClientRect().top - top);
        }
      };
      // Restore before the first paint, then account for WebKit finishing
      // keyboard dismissal and the sticky composer returning to document flow.
      restorePosition();
      this.#restoreFrame = requestAnimationFrame(() => {
        this.#restoreFrame = requestAnimationFrame(restorePosition);
      });
    }
  }

  #readingPosition() {
    const rect = this.stream.getBoundingClientRect();
    const y = (rect.top + rect.bottom) / 2;
    // Compare rectangles in the same coordinate space, including when the
    // midpoint has moved outside the visual viewport during keyboard dismissal.
    let post;
    for (const element of this.stream.querySelectorAll("[data-post-number]")) {
      post = element;
      if (element.getBoundingClientRect().bottom > y) {
        break;
      }
    }
    if (post) {
      return {
        id: post.dataset.postNumber,
        // WebKit can shift the entire fixed stream as it dismisses the keyboard.
        top: this.#fittedTop + (post.getBoundingClientRect().top - rect.top),
      };
    }
  }
}
