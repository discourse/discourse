import { schedule, scheduleOnce } from "@ember/runloop";
import Service, { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import domFromString from "discourse/lib/dom-from-string";
import getURL from "discourse/lib/get-url";
import { decorateHashtags } from "discourse/lib/hashtag-decorator";
import { i18n } from "discourse-i18n";
import { scrollListToBottom } from "discourse/plugins/chat/discourse/lib/scroll-helpers";

const MARKER = "[data-internal-chat-link]";
const BATCH_SIZE = 20;

export default class ChatMessageOneboxes extends Service {
  @service chat;
  @service currentUser;
  @service site;
  @service siteSettings;

  #pending = new Map();
  #seen = new WeakSet();
  #outgoingPreviews = new WeakMap();

  decorate(element, message) {
    if (
      !this.currentUser?.can_chat ||
      !this.siteSettings.chat_enabled ||
      (!this.siteSettings.login_required &&
        this.chat.anonymousPublicChatEnabled)
    ) {
      return;
    }

    let previews = this.#outgoingPreviews.get(message);
    if (previews && message.processed) {
      // The final cook can arrive in multiple decorated fragments.
      schedule("afterRender", () => this.#outgoingPreviews.delete(message));
    }

    for (const target of element.querySelectorAll(
      `${MARKER}, a[href*="/chat/c/"]`
    )) {
      if (
        this.#seen.has(target) ||
        target.closest(".chat-transcript, aside.onebox")
      ) {
        continue;
      }

      const mode = target.dataset.internalChatLink;
      const anchor = mode === "block" ? target.querySelector("a") : target;
      if (!anchor?.matches("a[href]")) {
        continue;
      }

      const href = anchor.getAttribute("href");
      let destination;
      try {
        destination = new URL(href, window.location.href);
      } catch {
        continue;
      }

      if (
        !mode &&
        (anchor.closest(MARKER) ||
          ![href, destination.href].includes(anchor.textContent.trim()))
      ) {
        continue;
      }

      const url = this.#messageUrl(destination);
      if (!url) {
        continue;
      }

      const paragraph = anchor.parentElement;
      const legacyBlock =
        !mode &&
        paragraph?.tagName === "P" &&
        paragraph.parentElement === element &&
        paragraph.children.length === 1 &&
        paragraph.textContent.trim() === anchor.textContent.trim();

      this.#seen.add(target);
      if (!previews && message?.processed === false) {
        previews = new Map();
        this.#outgoingPreviews.set(message, previews);
      }

      const placement = {
        element: legacyBlock ? paragraph : target,
        block: mode === "block" || legacyBlock,
        legacyBlock,
        previews,
      };
      const preview = previews?.get(url);
      if (preview && (!placement.block || preview.html)) {
        this.#render(placement, preview);
      } else {
        this.#enqueue(url, placement);
      }
    }
  }

  #messageUrl(url) {
    const prefix = getURL("/chat/c/");
    if (
      url.origin !== window.location.origin ||
      !url.pathname.startsWith(prefix)
    ) {
      return;
    }

    const match = url.pathname
      .slice(prefix.length)
      .match(/^[^/]+\/(\d+(?:\/t\/\d+)?\/\d+)\/?$/);
    if (match) {
      return `${prefix}-/${match[1]}`;
    }
  }

  #enqueue(url, target) {
    if (!this.#pending.has(url)) {
      this.#pending.set(url, { targets: [], requested: false });
    }
    this.#pending.get(url).targets.push(target);
    scheduleOnce("afterRender", this, this.#flush);
  }

  #flush() {
    const links = [];
    for (const [url, entry] of this.#pending) {
      if (entry.requested) {
        continue;
      }
      entry.targets = entry.targets.filter(
        ({ element }) => element.isConnected
      );
      if (!entry.targets.length) {
        this.#pending.delete(url);
        continue;
      }
      entry.requested = true;
      links.push({ url, block: entry.targets.some(({ block }) => block) });
    }

    for (let index = 0; index < links.length; index += BATCH_SIZE) {
      this.#load(links.slice(index, index + BATCH_SIZE));
    }
  }

  async #load(links) {
    let oneboxes = [];
    try {
      ({ oneboxes } = await ajax("/chat/api/message-oneboxes", {
        type: "POST",
        contentType: "application/json",
        data: JSON.stringify({ links }),
      }));
    } catch {
      // Keep the original links if the preview request fails.
    }

    const byUrl = new Map(oneboxes.map((preview) => [preview.url, preview]));
    const renders = [];
    for (const { url, block } of links) {
      const { targets } = this.#pending.get(url);
      this.#pending.delete(url);
      const preview = byUrl.get(url);
      if (!preview) {
        continue;
      }

      for (const target of targets) {
        if (preview.html || !target.previews?.has(url)) {
          target.previews?.set(url, preview);
        }
        if (!target.element.isConnected) {
          continue;
        }
        if (target.block && !block) {
          this.#enqueue(url, target);
        } else {
          renders.push({ target, preview });
        }
      }
    }

    const scrollers = new Set(
      renders.map(({ target }) =>
        target.element.closest(".chat-messages-scroller")
      )
    );
    const atBottom = [...scrollers].filter(
      (scroller) => scroller && Math.abs(scroller.scrollTop) <= 1
    );
    for (const { target, preview } of renders) {
      this.#render(target, preview);
    }
    for (const scroller of atBottom) {
      scrollListToBottom(scroller);
    }
  }

  #render({ element, block, legacyBlock }, preview) {
    if (!block) {
      element.textContent = preview.title;
      element.classList.add("inline-onebox");
      return;
    }

    if (!preview.html) {
      return;
    }

    const [quote] = domFromString(preview.html);
    decorateHashtags(quote, this.site);
    const date = quote.querySelector(".chat-transcript-datetime a");
    const timestamp = moment(quote.dataset.datetime);
    const timezone = this.currentUser.user_option?.timezone;
    date.textContent = (timezone ? timestamp.tz(timezone) : timestamp).format(
      i18n("dates.long_no_year")
    );
    if (legacyBlock) {
      element.replaceWith(quote);
    } else {
      element.replaceChildren(quote);
    }
  }
}
