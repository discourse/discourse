import { i18n } from "discourse-i18n";

/**
 * The readable parts of a held value: names for records, the value itself otherwise.
 *
 * @param {unknown} value - a single value, a list of them, or `null`.
 * @returns {string[]}
 */
function readable(value) {
  const values = Array.isArray(value) ? value : [value];
  return values
    .filter((item) => item != null && item !== "")
    .map((item) =>
      typeof item === "object"
        ? String(item.name ?? item.title ?? item.username ?? item.id)
        : String(item)
    );
}

/**
 * Two controls side by side: a select-kit component and the component that replaces it, each
 * with its held value underneath.
 *
 * @param {string} legacyName - the select-kit component's name, which labels its column.
 * @param {string} name - the replacement's name, which labels its column.
 * @param {unknown} legacyValue - the select-kit side's held value.
 * @param {unknown} value - the replacement's held value.
 */
const StyleguideSelectPair = <template>
  <div class="styleguide-select-pair">
    <div class="styleguide-select-pair__side" data-side="legacy">
      <div class="styleguide-select-pair__label">{{@legacyName}}</div>
      {{yield to="legacy"}}
      <div class="styleguide-select-pair__value">
        {{i18n "styleguide.sections.select_comparison.value"}}
        {{#each (readable @legacyValue) as |item|}}
          <code>{{item}}</code>
        {{else}}
          <span>{{i18n "styleguide.sections.select_comparison.empty"}}</span>
        {{/each}}
      </div>
    </div>
    <div class="styleguide-select-pair__side" data-side="current">
      <div class="styleguide-select-pair__label --current">{{@name}}</div>
      {{yield to="current"}}
      <div class="styleguide-select-pair__value">
        {{i18n "styleguide.sections.select_comparison.value"}}
        {{#each (readable @value) as |item|}}
          <code>{{item}}</code>
        {{else}}
          <span>{{i18n "styleguide.sections.select_comparison.empty"}}</span>
        {{/each}}
      </div>
    </div>
  </div>
</template>;

export default StyleguideSelectPair;
