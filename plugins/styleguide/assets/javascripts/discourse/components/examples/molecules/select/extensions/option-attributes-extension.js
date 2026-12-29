import { i18n } from "discourse-i18n";

/**
 * Flags rare birds with a class and a title, the way a plugin would from an initializer. An
 * `optionAttributes` step can't change what an option is or does.
 *
 * @param {object} api - the plugin API.
 */
export default function flagRareBirds(api) {
  api.registerValueTransformer("d-select-extensions", ({ value: selects }) => {
    selects.forIdentifier("sg-ext-attributes", (spec) =>
      spec.optionAttributes((attributes, { record }) => {
        if (record.count < 50) {
          attributes.classes.push("select-examples__rare");
          attributes.title = i18n(
            "styleguide.sections.select.extensions.attributes_rare"
          );
        }
      })
    );
  });
}
