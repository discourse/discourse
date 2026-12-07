import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { get } from "@ember/object";
import { next, schedule } from "@ember/runloop";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import { load } from "pretty-text/oneboxer";
import { lookupCache } from "pretty-text/oneboxer-cache";
import PluginOutlet from "discourse/components/plugin-outlet";
import helperFn from "discourse/helpers/helper-fn";
import lazyHash from "discourse/helpers/lazy-hash";
import { ajax } from "discourse/lib/ajax";
import discourseDebounce from "discourse/lib/debounce";
import { isTesting } from "discourse/lib/environment";
import putCursorAtEnd from "discourse/lib/put-cursor-at-end";
import DPopupInputTip from "discourse/ui-kit/d-popup-input-tip";
import DTextField from "discourse/ui-kit/d-text-field";
import { i18n } from "discourse-i18n";

export default class ComposerTitle extends Component {
  @service siteSettings;

  @tracked isTitleFocused = false;

  setupInput = modifier((element) => {
    const titleInput = element.querySelector("input");
    this.#input = titleInput;

    const onFocus = () => (this.isTitleFocused = true);
    const onBlur = () => (this.isTitleFocused = false);
    titleInput.addEventListener("focus", onFocus);
    titleInput.addEventListener("blur", onBlur);

    if (this.#focusTitle) {
      schedule("afterRender", () => putCursorAtEnd(titleInput));
    }

    return () => {
      titleInput.removeEventListener("focus", onFocus);
      titleInput.removeEventListener("blur", onBlur);
      this.#input = null;
    };
  });

  titleChanged = helperFn(() => {
    if (get(this.args.composer, "titleLength") === 0) {
      this.#autoPosted = false;
    }
    if (this.#autoPosted || !this.watchForLink) {
      return;
    }

    if (isTesting()) {
      // not ideal but we don't want to run this in current
      // runloop to avoid an error in console
      next(() => this.#checkForUrl());
    } else {
      discourseDebounce(this, this.#checkForUrl, 500);
    }
  });

  clearFeaturedLink = helperFn(() => {
    const replyLength = get(this.args.composer, "replyLength");
    if (replyLength === this.#lastReplyLength) {
      return;
    }
    this.#lastReplyLength = replyLength;

    schedule("afterRender", () => {
      if (this.watchForLink && this.#bodyIsDefault()) {
        this.args.composer.set("featuredLink", null);
      }
    });
  });

  #autoPosted = false;
  #focusTitle = this.args.focusTarget === "title";
  #input = null;
  #lastReplyLength = get(this.args.composer, "replyLength");

  get watchForLink() {
    return get(this.args.composer, "canEditTopicFeaturedLink");
  }

  get disabled() {
    const { composer } = this.args;
    return get(composer, "loading") || get(composer, "disableTitleInput");
  }

  get validation() {
    if (this.isTitleFocused) {
      return;
    }

    const { composer } = this.args;
    const titleLength = get(composer, "titleLength");
    let reason;
    if (titleLength < 1) {
      reason = i18n("composer.error.title_missing");
    } else if (get(composer, "missingTitleCharacters") > 0) {
      reason = i18n("composer.error.title_too_short", {
        count: get(composer, "minimumTitleLength"),
      });
    } else if (titleLength > this.siteSettings.max_topic_title_length) {
      reason = i18n("composer.error.title_too_long", {
        count: this.siteSettings.max_topic_title_length,
      });
    }

    if (reason) {
      return { failed: true, reason, lastShownAt: this.args.lastValidatedAt };
    }
  }

  get titleMaxLength() {
    // maxLength gets in the way of pasting long links, so don't use it if featured links are allowed.
    // Validation will display a message if titles are too long.
    return this.watchForLink ? null : this.siteSettings.max_topic_title_length;
  }

  get isAbsoluteUrl() {
    const title = get(this.args.composer, "title");
    return (
      get(this.args.composer, "titleLength") > 0 &&
      /^(https?:)?\/\/[\w\.\-]+/i.test(title) &&
      !/\s/.test(title)
    );
  }

  get titleAriaLabel() {
    const { composer } = this.args;
    return (
      get(composer, "categoryTitlePlaceholder") ||
      i18n(get(composer, "titlePlaceholder"))
    );
  }

  #changeTitle(val) {
    if (val && val.length > 0) {
      this.args.composer.set("title", val.trim());
    }
  }

  #bodyIsDefault() {
    const { composer } = this.args;
    const reply = get(composer, "reply") || "";
    return (
      reply.length === 0 ||
      reply === (get(composer, "category.topic_template") || "")
    );
  }

  #checkForUrl() {
    if (!this.#input || this.isDestroying) {
      return;
    }

    if (!this.isAbsoluteUrl) {
      return;
    }

    const { composer } = this.args;
    const title = get(composer, "title");

    // only feature links to external sites
    if (
      title.match(new RegExp("^https?:\\/\\/" + window.location.hostname, "i"))
    ) {
      return;
    }

    // Try to onebox. If success, update post body and title.
    composer.set("loading", true);

    const link = document.createElement("a");
    link.href = title;

    const loadOnebox = load({
      elem: link,
      refresh: false,
      ajax,
      synchronous: true,
      categoryId: get(composer, "category.id"),
      topicId: get(composer, "topic.id"),
    });

    const done = () => {
      composer.set("loading", false);
      schedule("afterRender", () => {
        if (this.#input) {
          putCursorAtEnd(this.#input);
        }
      });
    };

    if (loadOnebox && loadOnebox.then) {
      loadOnebox
        .then(() => {
          const v = lookupCache(get(composer, "title"));
          this.#updatePost(v ? v : link);
        })
        .finally(done);
    } else {
      this.#updatePost(loadOnebox);
      done();
    }
  }

  #updatePost(html) {
    if (html) {
      const frag = document.createRange().createContextualFragment(html);
      const { composer } = this.args;
      const title = get(composer, "title");

      this.#autoPosted = true;
      composer.set("featuredLink", title);

      composer.appendText(title, null, { block: true });

      if (frag.querySelector(".twitterstatus")) {
        composer.set("title", "");
        return;
      }

      const heading = frag.querySelector("h3, h4");

      const newTitle =
        (heading && heading.textContent) ||
        (frag.firstElementChild && frag.firstElementChild.title);

      if (newTitle) {
        this.#changeTitle(newTitle);
      } else {
        const firstTitle =
          (frag.firstChild &&
            frag.firstChild.attributes &&
            frag.firstChild.attributes.title) ||
          (frag.querySelector("[title]") &&
            frag.querySelector("[title]").attributes.title);

        if (firstTitle) {
          this.#changeTitle(firstTitle);
        }
      }
    }
  }

  <template>
    {{this.titleChanged}}
    {{this.clearFeaturedLink}}
    <div class="title-input" ...attributes {{this.setupInput}}>
      <DTextField
        @aria-label={{this.titleAriaLabel}}
        @autocomplete="off"
        @disabled={{this.disabled}}
        @id="reply-title"
        @maxLength={{this.titleMaxLength}}
        @placeholder={{@composer.categoryTitlePlaceholder}}
        @placeholderKey={{@composer.titlePlaceholder}}
        @value={{@composer.title}}
      />

      <PluginOutlet
        @connectorTagName="div"
        @name="after-composer-title-input"
        @outletArgs={{lazyHash composer=@composer}}
      />

      <DPopupInputTip @validation={{this.validation}} />
    </div>
  </template>
}
