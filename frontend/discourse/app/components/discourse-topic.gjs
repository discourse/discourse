import Component from "@glimmer/component";
import { getOwner } from "@ember/owner";
import { schedule } from "@ember/runloop";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import helperFn from "discourse/helpers/helper-fn";
import ClickTrack from "discourse/lib/click-track";
import { bind } from "discourse/lib/decorators";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";

export default class DiscourseTopic extends Component {
  @service appEvents;
  @service scrollManager;

  setup = modifier((element) => {
    this.scrollManager.bindScrolling(this);
    window.addEventListener("resize", this.scrolled);
    element.addEventListener("click", this._trackLinkClick);
    this.appEvents.on("discourse:focus-changed", this, "gotFocus");

    return () => {
      this.scrollManager.unbindScrolling(this);
      window.removeEventListener("resize", this.scrolled);
      element.removeEventListener("click", this._trackLinkClick);
      this.appEvents.off("discourse:focus-changed", this, "gotFocus");
    };
  });

  enteredTopic = helperFn(() => {
    const { enteredAt } = this.args;
    if (enteredAt && enteredAt !== this.#lastEnteredAt) {
      this.#lastEnteredAt = enteredAt;
      schedule("afterRender", this.scrolled);
    }
  });

  #hasScrolled;
  #lastEnteredAt = this.args.enteredAt;

  gotFocus(hasFocus) {
    if (hasFocus) {
      this.scrolled();
    }
  }

  // The user has scrolled the window, or it is finished rendering and ready for processing.
  @bind
  scrolled() {
    if (this.isDestroying) {
      return;
    }

    const offset = window.pageYOffset || document.documentElement.scrollTop;
    // This runs on every scroll tick, so only report a change.
    if (this.#hasScrolled !== offset > 0) {
      this.#hasScrolled = offset > 0;
      this.args.setHasScrolled?.(this.#hasScrolled);
    }

    // Trigger a scrolled event
    this.appEvents.trigger("topic:scrolled", offset);
  }

  @bind
  _trackLinkClick(event) {
    if (event.target.closest(".cooked a, a.track-link")) {
      ClickTrack.trackClick(event, getOwner(this));
    }
  }

  <template>
    {{this.enteredTopic}}
    {{! Themes and plugins select the topic wrapper by the classic ember-view class. }}
    <div
      class={{dConcatClass
        "ember-view"
        (if @multiSelect "multi-select")
        @topic.archetype
        (if @topic.is_warning "is-warning")
        (if @topic.category.read_restricted "read_restricted")
        (if @topic.deleted "deleted-topic")
      }}
      ...attributes
      {{this.setup}}
    >
      {{yield}}
    </div>
  </template>
}
