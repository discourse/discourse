import { scheduleOnce } from "@ember/runloop";
import Service, { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import domFromString from "discourse/lib/dom-from-string";
import getURL from "discourse/lib/get-url";
import { decorateHashtags } from "discourse/lib/hashtag-decorator";
import { i18n } from "discourse-i18n";
import { scrollListToBottom } from "discourse/plugins/chat/discourse/lib/scroll-helpers";
import { decorateSpoilers } from "discourse/plugins/spoiler-alert/lib/apply-spoiler" with {
  discourseImport: "optional",
};

const MARKER = "[data-internal-chat-link]";
const BATCH_SIZE = 20;

export default class ChatMessageOneboxes extends Service {
  @service chat;
  @service currentUser;
  @service site;
  @service siteSettings;

  #pendingPostPreviews = new Map();
  #pendingChatPreviews = new Map();
  #seen = new WeakSet();

  decorate(element, { includeMedia = false } = {}) {
    if (
      !this.currentUser?.can_chat ||
      !this.siteSettings.chat_enabled ||
      this.chat.anonymousPublicChatEnabled
    ) {
      return;
    }

    const pending = includeMedia
      ? this.#pendingChatPreviews
      : this.#pendingPostPreviews;
    for (const target of element.querySelectorAll(MARKER)) {
      if (
        this.#seen.has(target) ||
        target.closest(".chat-transcript, aside.onebox")
      ) {
        continue;
      }

      const block = target.dataset.internalChatLink === "block";
      const anchor = block ? target.querySelector("a") : target;
      if (!anchor?.matches("a[href]")) {
        continue;
      }

      let destination;
      try {
        destination = new URL(
          anchor.getAttribute("href"),
          window.location.href
        );
      } catch {
        continue;
      }

      const url = this.#messageUrl(destination);
      if (!url) {
        continue;
      }

      this.#seen.add(target);
      this.#enqueue(pending, url, { element: target, block });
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

  #enqueue(pending, url, target) {
    if (!pending.has(url)) {
      pending.set(url, { targets: [], requested: false });
    }
    pending.get(url).targets.push(target);
    scheduleOnce("afterRender", this, this.#flush);
  }

  #flush() {
    this.#flushPreviews(this.#pendingPostPreviews, false);
    this.#flushPreviews(this.#pendingChatPreviews, true);
  }

  #flushPreviews(pending, includeMedia) {
    const links = [];
    for (const [url, entry] of pending) {
      if (entry.requested) {
        continue;
      }
      entry.targets = entry.targets.filter(
        ({ element }) => element.isConnected
      );
      if (!entry.targets.length) {
        pending.delete(url);
        continue;
      }
      entry.requested = true;
      links.push({ url, block: entry.targets.some(({ block }) => block) });
    }

    for (let index = 0; index < links.length; index += BATCH_SIZE) {
      this.#load(pending, links.slice(index, index + BATCH_SIZE), includeMedia);
    }
  }

  async #load(pending, links, includeMedia) {
    const query = new URLSearchParams({ include_media: includeMedia });
    for (const { url, block } of links) {
      query.append("links[][url]", url);
      query.append("links[][block]", block);
    }

    let oneboxes = [];
    try {
      ({ oneboxes } = await ajax("/chat/api/message-oneboxes", {
        data: query.toString(),
      }));
    } catch {
      // Keep the original links if the preview request fails.
    }

    const byUrl = new Map(oneboxes.map((preview) => [preview.url, preview]));
    const renders = [];
    for (const { url, block } of links) {
      const { targets } = pending.get(url);
      pending.delete(url);
      const preview = byUrl.get(url);
      if (!preview) {
        continue;
      }

      for (const target of targets) {
        if (!target.element.isConnected) {
          continue;
        }
        if (target.block && !block) {
          this.#enqueue(pending, url, target);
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

  #render({ element, block }, preview) {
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
    if (this.siteSettings.spoiler_enabled) {
      decorateSpoilers?.(quote);
    }
    const date = quote.querySelector(".chat-transcript-datetime a");
    const timestamp = moment(quote.dataset.datetime);
    const timezone = this.currentUser.user_option?.timezone;
    date.textContent = (timezone ? timestamp.tz(timezone) : timestamp).format(
      i18n("dates.long_no_year")
    );
    element.replaceChildren(quote);
  }
}
