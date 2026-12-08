import { isNone } from "@ember/utils";
import { makeArray } from "discourse/lib/helpers";

let _appendContentCallbacks = {};

/** The plugin or theme that registered each callback, for attributing its deprecation. */
let _callbackSources = new WeakMap();

/** Callbacks registered for the legacy select-kit components only, which need no notice. */
let _legacyOnlyCallbacks = new WeakSet();

function appendContent(pluginApiIdentifiers, contentFunction) {
  if (isNone(_appendContentCallbacks[pluginApiIdentifiers])) {
    _appendContentCallbacks[pluginApiIdentifiers] = [];
  }

  _appendContentCallbacks[pluginApiIdentifiers].push(contentFunction);
}

let _prependContentCallbacks = {};
function prependContent(targetedIdentifier, contentFunction) {
  if (isNone(_prependContentCallbacks[targetedIdentifier])) {
    _prependContentCallbacks[targetedIdentifier] = [];
  }

  _prependContentCallbacks[targetedIdentifier].push(contentFunction);
}

let _onChangeCallbacks = {};
function onChange(pluginApiIdentifiers, mutationFunction) {
  if (isNone(_onChangeCallbacks[pluginApiIdentifiers])) {
    _onChangeCallbacks[pluginApiIdentifiers] = [];
  }

  _onChangeCallbacks[pluginApiIdentifiers].push(mutationFunction);
}

let _replaceContentCallbacks = {};
function replaceContent(pluginApiIdentifiers, contentFunction) {
  if (isNone(_replaceContentCallbacks[pluginApiIdentifiers])) {
    _replaceContentCallbacks[pluginApiIdentifiers] = [];
  }

  _replaceContentCallbacks[pluginApiIdentifiers].push(contentFunction);
}

export function applyContentPluginApiCallbacks(content, component) {
  makeArray(component.pluginApiIdentifiers).forEach((key) => {
    (_prependContentCallbacks[key] || []).forEach((c) => {
      const prependedContent = c(component, content);
      if (prependedContent) {
        content = makeArray(prependedContent).concat(content);
      }
    });
    (_appendContentCallbacks[key] || []).forEach((c) => {
      const appendedContent = c(component, content);
      if (appendedContent) {
        content = content.concat(makeArray(appendedContent));
      }
    });

    (_replaceContentCallbacks[key] || []).forEach((c) => {
      const replacementContent = c(component, content);
      if (replacementContent) {
        content = makeArray(replacementContent);
      }
    });
  });

  return content;
}

export function applyOnChangePluginApiCallbacks(value, items, component) {
  makeArray(component.pluginApiIdentifiers).forEach((key) => {
    (_onChangeCallbacks[key] || []).forEach((c) => c(component, value, items));
  });
}

function sourceKey(source) {
  if (source?.type === "plugin") {
    return `plugin:${source.name}`;
  }
  if (source?.type === "theme") {
    return `theme:${source.id}`;
  }
  return "unattributed";
}

/**
 * The plugins and themes that registered callbacks for any of the given identifiers,
 * leaving out callbacks marked `legacyOnly`. Keyed by a stable string (`plugin:<name>`,
 * `theme:<id>` or `unattributed`), for reporting each source once.
 *
 * @param {string|string[]} identifiers
 * @returns {{
 *   content: Map<string, {type: string, name?: string, id?: number}|undefined>,
 *   onChange: Map<string, {type: string, name?: string, id?: number}|undefined>
 * }}
 */
export function pluginApiCallbackSources(identifiers) {
  const collect = (tables) => {
    const sources = new Map();
    makeArray(identifiers).forEach((key) => {
      tables.forEach((table) => {
        (table[key] || []).forEach((callback) => {
          if (_legacyOnlyCallbacks.has(callback)) {
            return;
          }
          const source = _callbackSources.get(callback);
          sources.set(sourceKey(source), source);
        });
      });
    });
    return sources;
  };

  return {
    content: collect([
      _prependContentCallbacks,
      _appendContentCallbacks,
      _replaceContentCallbacks,
    ]),
    onChange: collect([_onChangeCallbacks]),
  };
}

/**
 * @param {string} targetedIdentifier
 * @param {object} [source] - The plugin or theme registering the callbacks, in the shape
 *   `deprecated()` takes as `options.source`.
 * @param {object} [options]
 * @param {boolean} [options.legacyOnly=false] - Marks callbacks meant for the legacy
 *   select-kit components only, so a new select that replaces their target reports no
 *   deprecation for them.
 */
export function modifySelectKit(
  targetedIdentifier,
  source,
  { legacyOnly = false } = {}
) {
  const register = (add) => (callback) => {
    if (source) {
      _callbackSources.set(callback, source);
    }
    if (legacyOnly) {
      _legacyOnlyCallbacks.add(callback);
    }
    add(targetedIdentifier, callback);
    return modifySelectKit(targetedIdentifier, source, { legacyOnly });
  };

  return {
    appendContent: register(appendContent),
    prependContent: register(prependContent),
    onChange: register(onChange),
    replaceContent: register(replaceContent),
  };
}

export function clearCallbacks() {
  _appendContentCallbacks = {};
  _prependContentCallbacks = {};
  _onChangeCallbacks = {};
  _replaceContentCallbacks = {};
  _callbackSources = new WeakMap();
  _legacyOnlyCallbacks = new WeakSet();
}
