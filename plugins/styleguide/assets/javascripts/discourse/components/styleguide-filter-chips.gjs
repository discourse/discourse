/**
 * A row of toggle buttons that narrows a list of cards to one group, such as a domain or a
 * family. Exactly one chip is pressed at a time.
 *
 * @param {Array<{id: string, label: string, count?: number}>} options - the chips, in order.
 * @param {string} active - the id of the pressed chip.
 * @param {(id: string) => void} onChange - receives the id of the chip that was pressed.
 * @param {string} ariaLabel - the accessible name of the group of chips.
 */
const StyleguideFilterChips = <template>
  <div aria-label={{@ariaLabel}} class="styleguide-filter-chips" role="group">
    {{#each @options key="id" as |option|}}
      <button
        aria-pressed={{if (eq option.id @active) "true" "false"}}
        class="styleguide-filter-chips__chip"
        data-filter={{option.id}}
        type="button"
        {{on "click" (fn @onChange option.id)}}
      >
        {{option.label}}
        {{#if option.count}}
          <span class="styleguide-filter-chips__count">{{option.count}}</span>
        {{/if}}
      </button>
    {{/each}}
  </div>
</template>;

export default StyleguideFilterChips;
