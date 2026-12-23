import { i18n } from "discourse-i18n";

/** The sort order this site uses when a reader hasn't picked one. */
export const SITE_DEFAULT = "latest";

/**
 * Marks the site's default sort order with a star and a description, the way a plugin would
 * from an initializer. A `content` step changes what each option shows, not the call site.
 *
 * @param {object} api - the plugin API.
 */
export default function markSiteDefault(api) {
  api.registerValueTransformer("d-select-extensions", ({ value: selects }) => {
    selects.forIdentifier("sg-held-mark", (spec) =>
      spec.content((options) =>
        options.map((option) =>
          option.record.id === SITE_DEFAULT
            ? option.with({
                icon: "star",
                description: i18n(
                  "styleguide.sections.select.content.held_mark_site_default"
                ),
              })
            : option
        )
      )
    );
  });
}
