import {
  getComponentTemplate,
  hasInternalComponentManager,
} from "@glimmer/manager";

let _connectorCache;
let _extraConnectorComponents = {};
let debugOutletCallback;

export function resetExtraComponents() {
  _extraConnectorComponents = {};
}

export function extraConnectorComponent(outletName, klass) {
  if (!hasInternalComponentManager(klass)) {
    throw new Error("klass is not an Ember component");
  }
  if (!getComponentTemplate(klass)) {
    throw new Error(
      "connector component has no associated template. Ensure the template is colocated or authored with gjs."
    );
  }
  if (outletName.includes("/")) {
    throw new Error("invalid outlet name");
  }
  _extraConnectorComponents[outletName] ??= [];
  _extraConnectorComponents[outletName].push(klass);
}

const OUTLET_REGEX =
  /^discourse(\/[^\/]+)*?\/connectors\/(?<outlet>[^\/]+)\/(?<name>[^\/\.]+)$/;

export function clearCache() {
  _connectorCache = null;
}

/**
 * Clear the cache of connectors. Should only be used in tests when
 * `requirejs.entries` is changed.
 */
export function expireConnectorCache() {
  _connectorCache = null;
}

class ConnectorInfo {
  #componentClass;

  constructor(outletName, connectorName) {
    this.outletName = outletName;
    this.connectorName = connectorName;
  }

  get componentClass() {
    return (this.#componentClass ??= this.#buildComponentClass());
  }

  get connectorClass() {
    return this.classModule ?? require(this.moduleName).default;
  }

  get humanReadableName() {
    return `${this.outletName}/${this.connectorName} (${this.moduleName})`;
  }

  #buildComponentClass() {
    const klass = this.connectorClass;

    if (klass && hasInternalComponentManager(klass)) {
      return klass;
    }

    // eslint-disable-next-line no-console
    console.error(
      `The connector ${this.humanReadableName} does not export a component, so it was not rendered.`
    );
    return false;
  }
}

function buildConnectorCache() {
  _connectorCache = {};

  for (const moduleName of Object.keys(require.entries)) {
    const match = moduleName.match(OUTLET_REGEX);

    if (match) {
      const info = new ConnectorInfo(match.groups.outlet, match.groups.name);
      info.moduleName = moduleName;

      _connectorCache[info.outletName] ??= [];
      _connectorCache[info.outletName].push(info);
    }
  }

  for (const [outletName, components] of Object.entries(
    _extraConnectorComponents
  )) {
    for (const klass of components) {
      const info = new ConnectorInfo(outletName);
      info.classModule = klass;

      _connectorCache[info.outletName] ??= [];
      _connectorCache[info.outletName].push(info);
    }
  }
}

export function connectorsExist(outletName) {
  if (!_connectorCache) {
    buildConnectorCache();
  }
  return Boolean(_connectorCache[outletName] || debugOutletCallback);
}

export function connectorsFor(outletName, outletArgs, options) {
  if (!_connectorCache) {
    buildConnectorCache();
  }
  if (debugOutletCallback && !options?.skipDebug) {
    return debugOutletCallback(outletName, _connectorCache[outletName], {
      outletArgs,
      ...options,
    });
  }
  return _connectorCache[outletName] || [];
}

export function renderedConnectorsFor(
  outletName,
  args,
  context,
  owner,
  options
) {
  return connectorsFor(outletName, args, options).filter((con) => {
    return (
      con.componentClass &&
      (!con.connectorClass?.shouldRender ||
        con.connectorClass.shouldRender(args, context, owner))
    );
  });
}

export function _setOutletDebugCallback(callback) {
  debugOutletCallback = callback;
}
