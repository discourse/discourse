import { i18n } from "discourse-i18n";

/**
 * Rewords one select and changes its caret, the way a theme would from an initializer. A
 * `config` step returns overrides; the call site sets no texts of its own.
 *
 * @param {object} api - the plugin API.
 */
export default function rewordSummitPicker(api) {
  api.registerValueTransformer("d-select-extensions", ({ value: selects }) => {
    selects.forIdentifier("sg-ext-texts", (spec) =>
      spec.config(() => ({
        caretIcon: "angles-down",
        texts: {
          placeholder: i18n(
            "styleguide.sections.select.extensions.texts_placeholder"
          ),
          noResults: i18n(
            "styleguide.sections.select.extensions.texts_no_results"
          ),
        },
      }))
    );
  });
}
