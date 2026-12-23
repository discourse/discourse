import Component from "@glimmer/component";
import { trustHTML } from "@ember/template";

export default class SuggestedEditsProgress extends Component {
  get acceptedStyle() {
    return this.#widthOf(this.args.counts.accepted);
  }

  get rejectedStyle() {
    return this.#widthOf(this.args.counts.rejected);
  }

  #widthOf(count) {
    return trustHTML(`width: ${(count / this.args.counts.total) * 100}%`);
  }

  <template>
    <div aria-hidden="true" class="suggested-edits-progress">
      <span
        class="suggested-edits-progress__part --accepted"
        style={{this.acceptedStyle}}
      ></span>
      <span
        class="suggested-edits-progress__part --rejected"
        style={{this.rejectedStyle}}
      ></span>
    </div>
  </template>
}
