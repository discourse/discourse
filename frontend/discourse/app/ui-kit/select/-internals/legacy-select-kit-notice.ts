import { schedule } from "@ember/runloop";
import deprecated from "discourse/lib/deprecated";
import { pluginApiCallbackSources } from "discourse/select-kit/lib/plugin-api";

const CONTENT_DEPRECATION_ID =
  "discourse.legacy-select.modify-select-kit-content";
const ON_CHANGE_DEPRECATION_ID =
  "discourse.legacy-select.modify-select-kit-on-change";
const DEPRECATION_SINCE = "2026.12.0";

/**
 * Warns each plugin or theme whose `api.modifySelectKit` callbacks targeted the component this
 * select replaces, once per rendered select. Reported after render so a raising deprecation never
 * aborts a render.
 *
 * TODO (select-kit-replacement-cleanup): remove with select-kit.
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
