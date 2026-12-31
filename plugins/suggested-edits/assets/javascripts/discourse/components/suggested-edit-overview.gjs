import Component from "@glimmer/component";
import { trustHTML } from "@ember/template";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";

/** Shows along the scrollbar where the changes are in the post. */
export default class SuggestedEditOverview extends Component {
  get style() {
    const { height, scrollbarWidth } = this.args.review.layout;
    return trustHTML(
      `height: ${height}px; inset-inline-end: ${scrollbarWidth}px`
    );
  }

  get ticks() {
    const { itemStates, layout } = this.args.review;
    return itemStates.map(({ index, isSelected, status }) => ({
      index,
      isSelected,
      statusClass: status && `--${status}`,
      style: trustHTML(`top: ${layout.items[index]?.tick}px`),
    }));
  }

  <template>
    {{#if @review.layout}}
      <div aria-hidden="true" class="suggested-edit-overview">
        <div class="suggested-edit-overview__track" style={{this.style}}>
          {{#each this.ticks key="index" as |tick|}}
            <span
              class={{dConcatClass
                "suggested-edit-overview__tick"
                (if tick.isSelected "is-selected")
                tick.statusClass
              }}
              style={{tick.style}}
            ></span>
          {{/each}}
        </div>
      </div>
    {{/if}}
  </template>
}
