import Component from "@glimmer/component";
import { action } from "@ember/object";
import { schedule } from "@ember/runloop";
import { service } from "@ember/service";
import bodyClass from "discourse/helpers/body-class";
import LockOn from "discourse/lib/lock-on";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";
import {
  collapseStream,
  expandStream,
  getState,
  inDocSimpleMode,
} from "../lib/simple-mode.js";

export default class DocSimpleModeToggle extends Component {
  @service siteSettings;

  #lockOn = null;

  willDestroy() {
    super.willDestroy(...arguments);
    this.#lockOn?.clearLock();
  }

  get post() {
    return this.args.outletArgs.post;
  }

  get topic() {
    return this.post?.topic;
  }

  get postStream() {
    return this.topic?.postStream;
  }

  get isSimpleMode() {
    return inDocSimpleMode(this.siteSettings, this.topic?.category);
  }

  get isFirstPost() {
    return this.post?.post_number === 1;
  }

  get commentsVisible() {
    return getState(this.postStream)?.expanded ?? false;
  }

  // While collapsed we surface the count of hidden replies (which includes
  // live MessageBus arrivals). While expanded we fall back to the topic's
  // reply count (only used to decide whether to render the toggle at all).
  get replyCount() {
    if (this.commentsVisible) {
      return this.topic?.replyCount || 0;
    }
    return getState(this.postStream)?.hiddenCount ?? 0;
  }

  get hasReplies() {
    if (this.commentsVisible) {
      return (this.topic?.replyCount || 0) > 0;
    }
    return this.replyCount > 0;
  }

  get toggleLabel() {
    if (this.commentsVisible) {
      return i18n("documentation.simple_mode.hide_comments");
    }
    return i18n("documentation.simple_mode.show_comments", {
      count: this.replyCount,
    });
  }

  @action
  async toggleComments() {
    if (!this.postStream) {
      return;
    }
    this.#lockOn?.clearLock();
    if (this.commentsVisible) {
      collapseStream(this.postStream);
    } else {
      expandStream(this.postStream);
      if (this.postStream.posts.length <= 1) {
        await this.postStream.appendMore?.();
      }
      if (!this.commentsVisible) {
        return;
      }
      const firstReply = this.postStream.posts.find((p) => p.post_number > 1);
      if (firstReply) {
        schedule("afterRender", () => {
          if (this.isDestroying) {
            return;
          }
          this.#lockOn = new LockOn(".doc-simple-mode-toggle", {
            finished: () => {
              this.#lockOn = null;
            },
          });
          this.#lockOn.lock();
        });
      }
    }
  }

  <template>
    {{#if (and this.isSimpleMode this.isFirstPost)}}
      {{bodyClass
        "doc-simple-mode"
        (unless this.commentsVisible "doc-simple-mode--collapsed")
      }}
      {{#if this.hasReplies}}
        <div class="doc-simple-mode-toggle">
          <DButton
            class="btn-default doc-simple-mode-toggle__button"
            @action={{this.toggleComments}}
            @translatedLabel={{this.toggleLabel}}
          />
        </div>
      {{/if}}
    {{/if}}
  </template>
}
