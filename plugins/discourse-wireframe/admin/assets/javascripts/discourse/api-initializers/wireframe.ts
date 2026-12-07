import { registerDestructor } from "@ember/destroyable";
import type Owner from "@ember/owner";
import curryComponent from "ember-curry-component";
import { apiInitializer } from "discourse/lib/api";
import {
  DEBUG_CALLBACK,
  type DebugGhostBlockData,
  type DebugGhostContext,
  type DebugGhostData,
  debugHooks,
} from "discourse/lib/blocks/-internals/debug-hooks";
import { getBlockMetadata } from "discourse/lib/blocks/-internals/decorator";
import {
  FAILURE_TYPE,
  type OptionalMissingMarker,
} from "discourse/lib/blocks/-internals/patterns";
import type {
  BlockClass,
  BlockComponent,
  BlockEntry,
  ChildBlockResult,
} from "discourse/lib/blocks/-internals/types";
import { getOwnerWithFallback } from "discourse/lib/get-owner";
import type { PluginApi } from "discourse/lib/plugin-api";
import { i18n } from "discourse-i18n";
// Absolute addon path because `wf-ghost-block` lives in the universal
// bundle (rendered on live pages when a block fails to resolve), while
// this api-initializer is admin-only. Cross-bundle imports must use
// the absolute `discourse/plugins/<plugin>/discourse/...` form.
import WFGhostBlock from "discourse/plugins/discourse-wireframe/discourse/components/blocks/wf-ghost-block";
import BlockChrome from "discourse/plugins/discourse-wireframe/discourse/components/editor/chrome/block-chrome";
import EntryPill from "discourse/plugins/discourse-wireframe/discourse/components/editor/chrome/entry-pill";
import OutletBoundary from "discourse/plugins/discourse-wireframe/discourse/components/editor/chrome/outlet-boundary";
import DraftPreviewBanner from "../components/editor/chrome/draft-preview-banner.gts";
import EditorShell from "../components/editor/shell.gts";
import { isInRenderedStack, previewDesign } from "../lib/design-preview.ts";
import { isEditorOutlet } from "../lib/editor-outlets.ts";
import { attachEditorShortcuts } from "../lib/editor-shortcuts.ts";
import WireframeDraftPreviewService, {
  PREVIEW_PARAM,
} from "../services/wireframe-draft-preview.ts";
import type WireframeDraftsService from "../services/wireframe-drafts.ts";
import type WireframeLayoutQueryService from "../services/wireframe-layout-query.ts";
import type WireframeLiveLayoutService from "../services/wireframe-live-layout.ts";
import type WireframeSimulationService from "../services/wireframe-simulation.ts";
import type WireframeWorkspaceService from "../services/wireframe-workspace.ts";

/**
 * The workspace session as the block-chrome installer reaches it: alongside the
 * edit-mode flag it reads the layout-query service off the same session
 * instance to identify outlet-root ghosts.
 */
type ChromeEditor = WireframeWorkspaceService & {
  /** Read-only layout service exposed by the workspace session. */
  wireframeLayoutQuery: WireframeLayoutQueryService;
};

/**
 * The extra hierarchy field the block pipeline layers onto the debug context:
 * `rootOutletName` is the registry-level outlet the layout indexes by, distinct
 * from the display `outletName`.
 */
interface WireframeDebugContext extends DebugGhostContext {
  /** Registry-level outlet containing the debugged block. */
  rootOutletName?: string;
}

/**
 * The BLOCK_DEBUG payload plus the fields the render pipeline and any
 * pre-registered callback layer on top before this callback runs.
 */
interface BlockChromeData extends DebugGhostBlockData {
  /** Render-ready block component supplied by the pipeline. */
  Component?: BlockComponent | null;
  /** Whether the block's visibility conditions passed. */
  conditionsPassed?: boolean;
  /** Whether a prior callback already rendered a ghost. */
  isGhost?: boolean;
}

/**
 * Resolves a block reference (string name or class) to a block class, an
 * optional-missing marker, or null when unresolved. Matches the real contract
 * of `tryResolveBlock()`, the only implementation the pipeline ever passes in.
 */
type ResolveBlockFn = (
  blockRef: string | BlockClass
) => BlockClass | OptionalMissingMarker | null;

/**
 * Wires the Phase 1 read-only wireframe:
 *
 *   1. Mounts the floating EntryPill into `after-main-outlet` so permitted
 *      users see an "Edit page" affordance.
 *   2. Mounts the EditorShell (toolbar plus left and right panels) into
 *      `after-main-outlet`. The shell only renders when `isActive` flips on.
 *   3. Installs `BLOCK_DEBUG` and `OUTLET_INFO_COMPONENT` callbacks that
 *      wrap rendered blocks and outlets with the editor's chrome.
 *
 * Phase 1 limitation: dev-tools registers the same debug callbacks lazily
 * (`enableDevTools()`). If a user enables dev-tools after this plugin has
 * already initialised, dev-tools overwrites our callbacks and the editor
 * chrome stops responding until dev-tools is disabled. A proper composition
 * pattern between the two consumers ships in a later phase.
 */
export default apiInitializer((api: PluginApi): void => {
  api.renderInOutlet("after-main-outlet", EntryPill);
  api.renderInOutlet("after-main-outlet", EditorShell);
  api.renderInOutlet("after-main-outlet", DraftPreviewBanner);

  // TODO(devxp-typescript-pending): remove this cast once core's PluginApi
  // exposes a registry-aware generic type for `container.lookup`.
  const editor = api.container.lookup(
    "service:wireframe-workspace"
  ) as ChromeEditor;
  installBlockChrome(editor);
  installGhostChildrenCreator();
  installOutletBoundary(editor);
  installGhostBlocksWhileEditing(editor);
  installEditPresentationWhileEditing(editor);
  // TODO(devxp-typescript-pending): remove this cast once core's PluginApi
  // exposes a registry-aware generic type for `container.lookup`.
  installSimulationContext(
    api.container.lookup(
      "service:wireframe-simulation"
    ) as WireframeSimulationService
  );
  // Instantiate these services at boot so their constructors run before any
  // user interaction: block-reveal/in-place-text/inspector-args subscribe to the
  // selection seam before the first selection change, image-upload installs its
  // window/document file-drag + paste listeners before the first drag/paste, and
  // drop-dispatch hands the overlay its drop dispatcher before the first drop.
  api.container.lookup("service:wireframe-block-reveal");
  api.container.lookup("service:wireframe-inplace-text");
  api.container.lookup("service:wireframe-inspector-args");
  api.container.lookup("service:wireframe-image-upload");
  api.container.lookup("service:wireframe-drop-dispatch");
  installVeThemeAutoEnter(api, editor);
  installDraftPreview(api, editor);
  // The editor stays open across SPA navigation, so re-discover the new page's
  // outlets after each transition. `rediscoverOutlets` self-gates on
  // `editor.wireframeEditMode.active`, so this is a no-op while the editor is closed.
  api.onPageChange((): void => editor.rediscoverOutlets());
  // The shortcut listener self-gates on `editor.wireframeEditMode.active`, so we install it
  // once rather than attach/detach on editor enter. Tie its removal to the
  // editor service's teardown: in production that's app shutdown, but in tests
  // — where the initializer boots once per owner — it stops a document
  // `keydown` listener leaking per test. A leaked handler bound to a destroyed
  // editor still fires on later keystrokes and throws when it resolves a
  // service on its dead owner.
  registerDestructor(editor, attachEditorShortcuts(editor));
});

/**
 * Wires the simulation service's slot into the condition evaluator's
 * per-block context via the `EVAL_CONTEXT` debug hook.
 *
 * The callback reads the service's `@tracked` slot on every invocation, so
 * flipping the persona / viewport in the toolbar marks the preprocessor's
 * tracked getter dirty and triggers a re-evaluation across the page.
 * Returning `null` (when no simulation is active) means the evaluator falls
 * back to its real-service reads — no overhead when sim mode is off.
 *
 * Coexists with any pre-existing EVAL_CONTEXT callback by merging the
 * upstream payload with the simulation. Simulation wins on collisions
 * (the user explicitly enabled sim mode).
 *
 * @param simulation - Service that supplies the active simulation context.
 */
function installSimulationContext(
  simulation: WireframeSimulationService
): void {
  const previous = debugHooks.getCallback(DEBUG_CALLBACK.EVAL_CONTEXT);
  debugHooks.setCallback(DEBUG_CALLBACK.EVAL_CONTEXT, () => {
    const upstream = recordOrNull(previous?.());
    if (!simulation.isSimulating) {
      return upstream;
    }
    return {
      ...(upstream ?? {}),
      simulation: simulation.value,
    };
  });
}

/**
 * While the editor is active, force the block-rendering pipeline's
 * `showGhosts` flag on so structurally invalid entries (typos in block
 * names, conditions hiding a block) render as labelled placeholders the
 * author can act on instead of disappearing silently. The dev-tools'
 * existing GHOST_BLOCKS callback is preserved via the save-and-OR
 * pattern, so toggling dev-tools off doesn't kill ghost rendering for
 * editor users, and toggling the editor off doesn't kill it for dev-
 * tools users.
 *
 * @param editor - Workspace whose edit-mode state controls ghost rendering.
 */
function installGhostBlocksWhileEditing(
  editor: WireframeWorkspaceService
): void {
  const previous = debugHooks.getCallback(DEBUG_CALLBACK.GHOST_BLOCKS);
  debugHooks.setCallback(DEBUG_CALLBACK.GHOST_BLOCKS, () => {
    if (editor.wireframeEditMode.active) {
      return true;
    }
    return previous ? previous() : false;
  });
}

/**
 * While the editor is active, force the block pipeline's "edit presentation"
 * flag on so paged / collapsing containers (carousel, tabs, accordion) reveal
 * all of their content at once for direct editing instead of showing one part
 * at a time. Preserves any pre-existing callback via the same save-and-OR
 * pattern as the ghost-blocks installer.
 *
 * @param editor - Workspace whose edit-mode state controls presentation.
 */
function installEditPresentationWhileEditing(
  editor: WireframeWorkspaceService
): void {
  const previous = debugHooks.getCallback(DEBUG_CALLBACK.EDIT_PRESENTATION);
  debugHooks.setCallback(DEBUG_CALLBACK.EDIT_PRESENTATION, () => {
    if (editor.wireframeEditMode.active) {
      return true;
    }
    return previous ? previous() : false;
  });
}

/**
 * Reads the `wf_theme` query parameter from the current URL and, when
 * present, auto-enters the editor bound to that theme id, so a link with
 * `?wf_theme=<id>` lands with the editor already open against the right
 * theme.
 *
 * Hooks into `api.onPageChange` so navigation between routes (with the
 * param preserved) keeps the editor active. We rerun the read on every
 * page change because the SPA's URL changes don't reload the bundle.
 *
 * @param api - Plugin API used to observe page changes.
 * @param editor - Workspace to enter for the requested theme.
 */
function installVeThemeAutoEnter(
  api: PluginApi,
  editor: WireframeWorkspaceService
): void {
  // Entry runs both on boot and on the first page change, so both calls share
  // one preview load rather than the second entering before it lands.
  const previews = new Map<number, Promise<string | null>>();
  const tryEnter = async (url: string) => {
    const themeId = readVeThemeParam(url);
    if (themeId == null) {
      return;
    }
    if (
      editor.wireframeEditMode.active &&
      editor.wireframePublishTarget.activeThemeId === themeId
    ) {
      return;
    }
    // A design opened from the designs list may not be one the theme uses, so
    // its layouts aren't on the page yet.
    if (!isInRenderedStack(themeId)) {
      if (!previews.has(themeId)) {
        // TODO(devxp-typescript-pending): remove these casts once core's
        // PluginApi exposes a registry-aware generic type for `container.lookup`.
        previews.set(
          themeId,
          previewDesign(api, themeId, {
            drafts: api.container.lookup(
              "service:wireframe-drafts"
            ) as WireframeDraftsService,
            liveLayout: api.container.lookup(
              "service:wireframe-live-layout"
            ) as WireframeLiveLayoutService,
            publishTarget: editor.wireframePublishTarget,
          })
        );
      }
      await previews.get(themeId);
      if (
        editor.wireframeEditMode.active &&
        editor.wireframePublishTarget.activeThemeId === themeId
      ) {
        return;
      }
    }
    editor.enter({ themeId });
  };
  // Fire once on initial mount in case the page loaded with the param.
  tryEnter(window.location.href);
  api.onPageChange(tryEnter);
}

/**
 * Shows an unpublished layout on the live site for an admin who opens a link
 * with `?wf_preview=<id>`, without entering the editor. Layouts the theme
 * already uses render as usual, so there's nothing to preview for them.
 *
 * @param api - Plugin API used to publish the layouts.
 * @param editor - Workspace whose publish target records the layout.
 */
function installDraftPreview(
  api: PluginApi,
  editor: WireframeWorkspaceService
): void {
  const currentUser = api.getCurrentUser();
  if (!currentUser?.admin) {
    return;
  }
  const raw = new URL(window.location.href).searchParams.get(PREVIEW_PARAM);
  const designId = raw == null ? NaN : parseInt(raw, 10);
  if (!Number.isInteger(designId) || designId === 0) {
    return;
  }
  if (isInRenderedStack(designId)) {
    return;
  }
  const preview = api.container.lookup(
    "service:wireframe-draft-preview"
  ) as WireframeDraftPreviewService;
  previewDesign(api, designId, {
    drafts: api.container.lookup(
      "service:wireframe-drafts"
    ) as WireframeDraftsService,
    liveLayout: api.container.lookup(
      "service:wireframe-live-layout"
    ) as WireframeLiveLayoutService,
    publishTarget: editor.wireframePublishTarget,
  }).then((name) => {
    if (name != null) {
      preview.designId = designId;
      preview.designName = name;
    }
  });
}

/**
 * Reads a theme identifier from a wireframe URL.
 *
 * @param url - Absolute or origin-relative URL to inspect.
 * @returns The non-zero theme identifier, or `null` when absent or invalid.
 */
function readVeThemeParam(url: string): number | null {
  try {
    const parsed = new URL(url, window.location.origin);
    const raw = parsed.searchParams.get("wf_theme");
    if (raw == null) {
      return null;
    }
    const parsedInt = parseInt(raw, 10);
    // Any non-zero integer is a valid theme id — core "system" themes
    // (Foundation, Horizon) have negative ids, so don't reject those.
    return Number.isInteger(parsedInt) && parsedInt !== 0 ? parsedInt : null;
  } catch {
    return null;
  }
}

/**
 * Wires `GHOST_CHILDREN_CREATOR` so a container that fails with
 * `NO_VISIBLE_CHILDREN` doesn't render as an empty placeholder — its
 * child entries are recursively turned into ghost components (each
 * routed back through the `BLOCK_DEBUG` hook, so each child gets its
 * own chrome + `WFGhostBlock`). This is what lets authors see and
 * edit nested failing entries (e.g. four broken merged-cell rows
 * inside a failing layout container).
 *
 * Mirrors core's dev-tools `createGhostChildren` (in
 * `static/dev-tools/block-debug/patch.js`) but extends it to handle
 * unresolved (`UNKNOWN_BLOCK`) children — dev-tools' version skips
 * those, which is the exact case authors hit when a saved layout
 * references a renamed / removed block.
 */
function installGhostChildrenCreator(): void {
  debugHooks.setCallback(
    DEBUG_CALLBACK.GHOST_CHILDREN_CREATOR,
    /**
     * Recursively turns unresolved or invisible child entries into ghosts.
     *
     * @param childEntries - Child entries to render as ghosts.
     * @param containerPath - Debug outlet path of the containing block.
     * @param resolveBlockFn - Resolver supplied by the block pipeline.
     * @param depth - Current recursion depth.
     * @returns Renderable ghost results for the child entries.
     */
    function wfCreateGhostChildren(
      childEntries: BlockEntry[],
      _owner: Owner,
      containerPath: string,
      _outletArgs: Record<string, unknown> | undefined,
      _isLoggingEnabled: boolean,
      resolveBlockFn: ResolveBlockFn,
      depth: number = 0
    ): ChildBlockResult[] {
      // Defense-in-depth — `validateLayout` enforces a much tighter
      // bound at registration time, but if something slips past we'd
      // rather render an empty ghost than infinite-loop.
      if (depth >= 20) {
        return [];
      }

      const blockDebug = debugHooks.getCallback(DEBUG_CALLBACK.BLOCK_DEBUG);
      if (!blockDebug) {
        return [];
      }

      const result: ChildBlockResult[] = [];
      for (const childEntry of childEntries) {
        const resolvedBlock = resolveBlockFn(childEntry.block);

        // Unresolved branch — typo'd / removed block reference.
        // Dev-tools skips these; the editor renders them as
        // selectable `UNKNOWN_BLOCK` ghosts so authors can fix them.
        if (!resolvedBlock) {
          const blockName =
            typeof childEntry.block === "string"
              ? childEntry.block
              : "(unknown)";
          // Mint the same composite key the outline walker uses
          // (`${name}:${__stableKey}`) so canvas ↔ outline selection
          // syncs for ghost children too.
          const blockKey = `${blockName}:${childEntry.__stableKey ?? "no-key"}`;
          // Recurse into the unknown block's children even though the
          // block itself is unresolved. The children are often still
          // valid (e.g. a `wf:button-link` inside a removed `wf:layout`
          // container) — surfacing them keeps the author's work
          // editable, so they can drag the salvageable pieces out
          // before deleting the broken parent.
          let nestedGhostChildren: ChildBlockResult[] | null = null;
          if (childEntry.children?.length) {
            nestedGhostChildren = wfCreateGhostChildren(
              childEntry.children,
              _owner,
              `${containerPath}/${blockName}`,
              _outletArgs,
              _isLoggingEnabled,
              resolveBlockFn,
              depth + 1
            );
          }
          const ghostData = debugGhostData(
            blockDebug(
              {
                name: blockName,
                id: childEntry.id,
                key: blockKey,
                Component: null,
                args: childEntry.args,
                containerArgs: childEntry.containerArgs,
                conditions: childEntry.conditions,
                conditionsPassed: false,
                failureType: FAILURE_TYPE.UNKNOWN_BLOCK,
                failureReason: `Block "${blockName}" is not registered.`,
                children: nestedGhostChildren,
              },
              { outletName: containerPath }
            )
          );
          if (ghostData?.Component) {
            result.push(asGhostChild(ghostData, blockKey));
          }
          continue;
        }

        // Resolved branch — block class exists; the entry is invisible
        // because of its own failed conditions or because its own
        // children all failed. Recurse into nested containers when
        // they're the `NO_VISIBLE_CHILDREN` case so the whole
        // sub-tree surfaces.
        const meta = getBlockMetadata(resolvedBlock);
        const blockName =
          meta?.blockName ??
          (typeof childEntry.block === "string"
            ? childEntry.block
            : "(unknown)");
        const isChildContainer = meta?.isContainer ?? false;

        // A child of an unknown / failing parent has no `__failureType`
        // marker (the framework never preprocesses inside an unrendered
        // parent). Treat those as "orphaned but salvageable" — render
        // them as ghosts with a CONDITION_FAILED failure (neutral
        // styling, not error-red) and a custom reason that nudges
        // the author to drag them elsewhere to recover the work.
        const failureType =
          childEntry.__failureType ?? FAILURE_TYPE.CONDITION_FAILED;
        const failureReason =
          childEntry.__failureReason ??
          (childEntry.__failureType
            ? undefined
            : "Parent block isn't rendering. Drag this elsewhere to recover the work, or remove it.");

        // Recurse into children whenever the entry has them — for
        // NO_VISIBLE_CHILDREN containers (the obvious case) AND for
        // salvageable orphans whose original parent is unknown, so
        // their grandchildren stay reachable too.
        let nestedGhostChildren: ChildBlockResult[] | null = null;
        if (isChildContainer && childEntry.children?.length) {
          nestedGhostChildren = wfCreateGhostChildren(
            childEntry.children,
            _owner,
            `${containerPath}/${blockName}`,
            _outletArgs,
            _isLoggingEnabled,
            resolveBlockFn,
            depth + 1
          );
        }

        const blockKey = `${blockName}:${childEntry.__stableKey ?? "no-key"}`;
        const ghostData = debugGhostData(
          blockDebug(
            {
              name: blockName,
              id: childEntry.id,
              key: blockKey,
              Component: null,
              args: childEntry.args,
              containerArgs: childEntry.containerArgs,
              conditions: childEntry.conditions,
              conditionsPassed: false,
              failureType,
              failureReason,
              children: nestedGhostChildren,
            },
            { outletName: containerPath }
          )
        );
        if (ghostData?.Component) {
          result.push(asGhostChild(ghostData, blockKey));
        }
      }
      return result;
    }
  );
}

/**
 * The registry-level outlet owning a debugged block. A payload without
 * `rootOutletName` carries only the display hierarchy, whose first segment is
 * the outlet name.
 *
 * @param context - Hierarchy context supplied with the BLOCK_DEBUG payload.
 * @returns The outlet name, or `undefined` when the context carries neither.
 */
function rootOutletOf(context?: WireframeDebugContext): string | undefined {
  return context?.rootOutletName ?? context?.outletName?.split("/")[0];
}

/**
 * Narrows a generic debug-hook result to a mergeable context record.
 *
 * @param value - Result returned by an existing debug callback.
 * @returns The object result, or `null` for another callback shape.
 */
function recordOrNull(value: unknown): Record<string, unknown> | null {
  return isRecord(value) ? value : null;
}

/**
 * Checks whether a value is a non-array object record.
 *
 * @param value - Value to check.
 * @returns Whether the value is mergeable object data.
 */
function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

/**
 * Keys callback-produced ghost data as a renderable child.
 *
 * @param ghostData - Ghost data returned by the BLOCK_DEBUG callback.
 * @param key - Composite key the outline walker mints for the same entry.
 * @returns The ghost as a child the render pipeline can consume.
 */
function asGhostChild(
  ghostData: DebugGhostData,
  key: string
): ChildBlockResult {
  // A ghost already stands in for its failed entry, so ghosting it again
  // returns the same child.
  const ghostChild: ChildBlockResult = {
    ...ghostData,
    Component: ghostData.Component,
    key,
    asGhost: () => ghostChild,
  };

  return ghostChild;
}

/**
 * Narrows a generic BLOCK_DEBUG result to ghost component data.
 *
 * @param value - Result returned by the BLOCK_DEBUG callback.
 * @returns Ghost data when the callback supplied a component.
 */
function debugGhostData(value: unknown): DebugGhostData | undefined {
  return isDebugGhostData(value) ? value : undefined;
}

/**
 * Checks whether a debug-hook result contains renderable ghost data.
 *
 * @param value - Result returned by the BLOCK_DEBUG callback.
 * @returns Whether the result supplies a component.
 */
function isDebugGhostData(value: unknown): value is DebugGhostData {
  if (typeof value !== "object" || value === null) {
    return false;
  }
  const Component = Reflect.get(value, "Component");
  return (
    typeof Component === "function" ||
    (typeof Component === "object" && Component !== null)
  );
}

/**
 * Wires `OUTLET_INFO_COMPONENT` so each `<BlockOutlet>` renders our boundary
 * chrome while the editor is active. Falls through to whatever was previously
 * registered (e.g. dev-tools' info component) when the editor is inactive,
 * so nothing breaks for other consumers.
 *
 * @param editor - Workspace whose edit-mode state selects the boundary.
 */
function installOutletBoundary(editor: WireframeWorkspaceService): void {
  const previous = debugHooks.getCallback(DEBUG_CALLBACK.OUTLET_INFO_COMPONENT);
  debugHooks.setCallback(DEBUG_CALLBACK.OUTLET_INFO_COMPONENT, (): unknown => {
    if (editor.wireframeEditMode.active) {
      return OutletBoundary;
    }
    return previous ? previous() : null;
  });
}

/**
 * Wires `BLOCK_DEBUG` to wrap every rendered block with `BlockChrome`. When
 * the editor is inactive the chrome adds no DOM, so we install the wrapper
 * unconditionally and let `BlockChrome` decide at render time whether to
 * paint chrome.
 *
 * The save-and-fall-through pattern (see `previous` below) lets us coexist
 * with any pre-registered callback (e.g. dev-tools' overlay): we run their
 * callback first and wrap whatever component they produced.
 *
 * @param editor - Workspace and layout-query services used by the chrome.
 */
function installBlockChrome(editor: ChromeEditor): void {
  const previous = debugHooks.getCallback(DEBUG_CALLBACK.BLOCK_DEBUG);
  let fallbackKeyCounter = 0;

  debugHooks.setCallback(
    DEBUG_CALLBACK.BLOCK_DEBUG,
    (blockData: BlockChromeData, context?: WireframeDebugContext) => {
      // TODO(devxp-typescript-pending): remove this cast once core types the
      // BLOCK_DEBUG callback key with its `BlockChromeData | undefined`
      // return contract instead of the registry-wide `unknown` return.
      const upstream = (previous ? previous(blockData, context) : blockData) as
        | BlockChromeData
        | undefined;
      // Blocks outside the outlets the editor exposes render exactly as they
      // do live: no chrome, and a ghost (null `Component`) stays hidden.
      if (!isEditorOutlet(rootOutletOf(context))) {
        return upstream;
      }
      // A ghost call is signalled by EITHER an upstream `isGhost: true`
      // (set by dev-tools when both plugins coexist) OR a `failureType`
      // on the raw `blockData` (set by core's `createDebugGhost` /
      // `handleUnknownBlock` regardless of whether dev-tools is loaded).
      // The latter is what lets us paint ghosts in editor-only sessions —
      // without it, `Component: null` would bail out at the wrap guard
      // below and the failing entry would disappear from the canvas.
      const isGhost = !!upstream?.isGhost || !!blockData.failureType;

      const owner = getOwnerWithFallback(editor);

      // Use the layout's stable per-entry key when available (exposed via the
      // BLOCK_DEBUG payload, formatted as `${name}:${__stableKey}`). The
      // outline walker mints the same key, so canvas ↔ outline selection
      // compares apples to apples. The fallback handles ghost-render code
      // paths in `dev-tools` that don't propagate the key.
      const blockKey =
        blockData.key ?? `${blockData.name}@${++fallbackKeyCounter}`;

      // The outlet's implicit root layout IS the outlet — when it fails because
      // every block inside is hidden / invalid, the ghost should read as the
      // outlet (its name, an outlet-appropriate hint) rather than a generic
      // "container". Nested / real layout ghosts are untouched (they aren't the
      // recorded outlet root).
      const isOutletRootGhost =
        isGhost &&
        blockData.failureType === FAILURE_TYPE.NO_VISIBLE_CHILDREN &&
        editor.wireframeLayoutQuery.isOutletRoot(blockKey);
      const ghostName = isOutletRootGhost
        ? (context?.rootOutletName ?? context?.outletName)
        : blockData.name;
      const ghostReason = isOutletRootGhost
        ? i18n("wireframe.canvas.ghost.outlet_no_visible_children")
        : blockData.failureReason;

      // Pick the inner component the chrome will wrap:
      //   - real blocks: the curried block component the upstream / blockData
      //     payload already supplies.
      //   - ghost blocks: `WFGhostBlock` curried with the entry's failure
      //     metadata. We curry up-front because `BlockChrome` invokes its
      //     `<@WrappedComponent />` with no args, so anything the ghost
      //     component needs (block name, failureType, reason) has to be
      //     baked into the component itself.
      const wrapped = isGhost
        ? curryComponent(
            WFGhostBlock,
            {
              blockName: ghostName,
              blockId: blockData.id,
              failureType: blockData.failureType,
              failureReason: ghostReason,
              // When the parent ghost's children were resolved via
              // `GHOST_CHILDREN_CREATOR` (see `installGhostChildrenCreator`
              // below) they arrive as an array of `{Component, key}` ghost
              // descriptors. Forward them so `WFGhostBlock` can render
              // them inside its own silhouette — that's how nested
              // failing entries (e.g. unknown merged-cell rows inside a
              // failing layout) surface as separately editable rows.
              ghostChildren: blockData.children ?? null,
            },
            owner
          )
        : (upstream?.Component ?? blockData.Component);
      if (!wrapped) {
        return upstream;
      }

      return {
        ...upstream,
        // Don't propagate `isGhost: true` upstream — the chrome wraps both
        // real blocks and ghost-as-WFGhostBlock identically. Returning
        // `isGhost: true` would make any further BLOCK_DEBUG consumer
        // (e.g. dev-tools) short-circuit the wrap.
        isGhost: false,
        Component: curryComponent(
          BlockChrome,
          {
            blockName: blockData.name,
            blockId: blockData.id,
            blockKey,
            blockArgs: blockData.args,
            containerArgs: blockData.containerArgs,
            conditions: blockData.conditions,
            // Surfaces the live child count so container chrome can render a
            // visible "Drag a block here" hint when the container is empty —
            // otherwise empty containers collapse to zero height and authors
            // can't see (or aim at) the inside-drop target.
            childCount: blockData.children?.length ?? 0,
            outletArgs: context?.outletArgs,
            // `context.outletName` is the displayHierarchy (a path like
            // `"homepage-blocks/section-1(#hero)"`) — useful for showing
            // the block's location in dev tools, but NOT what the layout
            // registry indexes by. For move operations we need the
            // registry-level outlet (`rootOutletName`); fall back to
            // `outletName` so top-level blocks still work if a stack has
            // an older block-outlet that doesn't supply the new field.
            outletName: context?.rootOutletName ?? context?.outletName,
            displayHierarchy: context?.outletName,
            WrappedComponent: wrapped,
            // Ghost-specific args read by `WFGhostBlock` and by the chrome
            // (to suppress drop zones / resize handle / overlay).
            isGhost,
            // `isError` reserves the danger-tone treatment for genuine
            // authoring mistakes (an UNKNOWN_BLOCK ghost). Condition-failed
            // and no-visible-children ghosts stay neutral — those aren't
            // errors so much as expected outcomes of the layout's gating.
            isError: blockData.failureType === FAILURE_TYPE.UNKNOWN_BLOCK,
            failureType: blockData.failureType,
            failureReason: blockData.failureReason,
          },
          owner
        ),
      };
    }
  );
}
