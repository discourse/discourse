import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { on } from "@ember/modifier";
import { get } from "@ember/object";
import { schedule } from "@ember/runloop";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import { load } from "pretty-text/oneboxer";
import { lookupCache } from "pretty-text/oneboxer-cache";
import PluginOutlet from "discourse/components/plugin-outlet";
import helperFn from "discourse/helpers/helper-fn";
import lazyHash from "discourse/helpers/lazy-hash";
import { ajax } from "discourse/lib/ajax";
import discourseDebounce from "discourse/lib/debounce";
import putCursorAtEnd from "discourse/lib/put-cursor-at-end";
import DPopupInputTip from "discourse/ui-kit/d-popup-input-tip";
import DTextField from "discourse/ui-kit/d-text-field";
import { i18n } from "discourse-i18n";

export default class ComposerTitle extends Component {
  @service siteSettings;

  @tracked isTitleFocused = false;

  onFocus = () => (this.isTitleFocused = true);
  onBlur = () => (this.isTitleFocused = false);

  setupInput = modifier((input) => {
    this.#input = input;

    if (this.#focusTitle) {
      schedule("afterRender", () => putCursorAtEnd(input));
    }

    return () => (this.#input = null);
  });

  titleChanged = helperFn(() => {
    if (this.args.composer.titleLength === 0) {
      this.#autoPosted = false;
      return;
    }
    if (this.#autoPosted || !this.watchForLink) {
      return;
    }

    discourseDebounce(this, this.#checkForUrl, 500);
  });

  clearFeaturedLink = helperFn(() => {
    const { reply } = this.args.composer;
    if (reply === this.#lastReply) {
      return;
    }
    this.#lastReply = reply;

    if (this.watchForLink && this.#bodyIsDefault()) {
      schedule("afterRender", () =>
        this.args.composer.set("featuredLink", null)
      );
    }
  });

  #autoPosted = false;
  #focusTitle = this.args.focusTarget === "title";
  #input = null;
  #lastReply = this.args.composer.reply;

  get watchForLink() {
    return this.args.composer.canEditTopicFeaturedLink;
  }

  get disabled() {
    const { composer } = this.args;
    // `loading` is a plain field written with `set()`.
    return get(composer, "loading") || composer.disableTitleInput;
  }

  get validation() {
    if (this.isTitleFocused) {
      return;
    }

    const { composer } = this.args;
    const { titleLength } = composer;
    let reason;
    if (titleLength < 1) {
      reason = i18n("composer.error.title_missing");
    } else if (composer.missingTitleCharacters > 0) {
      reason = i18n("composer.error.title_too_short", {
        count: composer.minimumTitleLength,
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
    const { title, titleLength } = this.args.composer;
    return (
      titleLength > 0 &&
      /^(https?:)?\/\/[\w\.\-]+/i.test(title) &&
      !/\s/.test(title)
    );
  }

  get titleAriaLabel() {
    const { composer } = this.args;
    return composer.categoryTitlePlaceholder || i18n(composer.titlePlaceholder);
  }

  #changeTitle(val) {
    if (val && val.length > 0) {
      this.args.composer.set("title", val.trim());
    }
  }

  #bodyIsDefault() {
    const { composer } = this.args;
    const reply = composer.reply || "";
    return (
      reply.length === 0 || reply === (composer.category?.topic_template || "")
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
    const { title } = composer;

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
      categoryId: composer.category?.id,
      topicId: composer.topic?.id,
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
          const v = lookupCache(composer.title);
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
      const { title } = composer;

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
    <div class="title-input" ...attributes>
      <DTextField
        @aria-label={{this.titleAriaLabel}}
        @autocomplete="off"
        @disabled={{this.disabled}}
        @id="reply-title"
        @maxLength={{this.titleMaxLength}}
        @placeholder={{@composer.categoryTitlePlaceholder}}
        @placeholderKey={{@composer.titlePlaceholder}}
        @value={{@composer.title}}
        {{this.setupInput}}
        {{on "focus" this.onFocus}}
        {{on "blur" this.onBlur}}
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
