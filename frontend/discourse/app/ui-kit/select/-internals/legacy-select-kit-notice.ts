import { schedule } from "@ember/runloop";
import deprecated from "discourse/lib/deprecated";
import { pluginApiCallbackSources } from "discourse/select-kit/lib/plugin-api";

const CONTENT_DEPRECATION_ID =
  "discourse.legacy-select.modify-select-kit-content";
const ON_CHANGE_DEPRECATION_ID =
  "discourse.legacy-select.modify-select-kit-on-change";
const DEPRECATION_SINCE = "2026.12.0";

/**
 * TODO (select-kit-replacement-cleanup): Reports the `api.modifySelectKit` callbacks that
 * targeted the component a new select replaces. They no longer run, so each registering plugin
 * or theme hears it once per select, with the replacement to migrate to.
 *
 * A select answers to its own kind and its `@legacyKind` names. One that replaces a select-kit
 * component also answers to the kinds every such component inherited: `select-kit`, and
 * `single-select` or `multi-select`. `@legacyKind` lists the replaced component's other
 * select-kit ancestors, such as `combo-box`.
 *
 * Reported after render, so a deprecation configured to raise never aborts a render midway.
 *
 * @param select - The select's kind, legacy kinds and whether it holds several values.
 */
export function reportLegacySelectKitCallbacks(select: {
  kind?: string | null;
  legacyKinds: readonly string[];
  multiple: boolean;
}): void {
  const inherited = select.legacyKinds.length
    ? ["select-kit", select.multiple ? "multi-select" : "single-select"]
    : [];
  const identifiers = [
    ...new Set([
      ...(select.kind ? [select.kind] : []),
      ...select.legacyKinds,
      ...inherited,
    ]),
  ];

  for (const identifier of identifiers) {
    const { content, onChange } = pluginApiCallbackSources(identifier);
    for (const [id, sources] of [
      [CONTENT_DEPRECATION_ID, content],
      [ON_CHANGE_DEPRECATION_ID, onChange],
    ] as const) {
      for (const source of sources.values()) {
        const message = `\`api.modifySelectKit("${identifier}")\` no longer applies: this select is now built on the ui-kit select engine. Migrate to \`api.registerValueTransformer("select-customizations", …)\`.`;
        schedule("afterRender", () =>
          deprecated(message, { id, since: DEPRECATION_SINCE, source })
        );
      }
    }
  }
}
