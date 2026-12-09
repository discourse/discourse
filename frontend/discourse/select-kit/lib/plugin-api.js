import { isNone } from "@ember/utils";
import { makeArray } from "discourse/lib/helpers";

let _appendContentCallbacks = {};

/** The plugin or theme that registered each callback, for attributing its deprecation. */
let _callbackSources = new WeakMap();

/** Callbacks registered while the new select controls were off, which only serve select-kit. */
let _legacyCallbacks = new WeakSet();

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
 * The plugins and themes that registered callbacks for any of the given identifiers while the
 * new select controls were on. Keyed by a stable string (`plugin:<name>`,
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
          if (_legacyCallbacks.has(callback)) {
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
 * @param {boolean} [newControls=false] - Whether `enable_new_select_controls` is on, so
 *   the new controls replace the targeted component and the deprecation applies.
 */
export function modifySelectKit(
  targetedIdentifier,
  source,
  newControls = false
) {
  const register = (add) => (callback) => {
    if (source) {
      _callbackSources.set(callback, source);
    }
    if (!newControls) {
      _legacyCallbacks.add(callback);
    }
    add(targetedIdentifier, callback);
    return modifySelectKit(targetedIdentifier, source, newControls);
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
  _legacyCallbacks = new WeakSet();
}
