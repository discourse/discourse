import { tracked } from "@glimmer/tracking";
import { consumeTag, tagFor } from "@glimmer/validator";
import { meta } from "@ember/-internals/meta";
import { isArray } from "@ember/array";
import { registerDestructor } from "@ember/destroyable";
import {
  defineProperty,
  get,
  getProperties,
  notifyPropertyChange,
  set,
} from "@ember/object";
import { dependentKeyCompat } from "@ember/object/compat";
import ObjectProxy from "@ember/object/proxy";

const hasOwnProp = Object.prototype.hasOwnProperty;

// Keys Ember probes natively on any object; they must not fall through to
// `content`. Mirrors the exclusions in `CoreObject`'s debug-build proxy.
const EMBER_PROBES = new Set([
  "toJSON",
  "toString",
  "toStringExtension",
  "didDefineProperty",
  "willWatchProperty",
  "didUnwatchProperty",
  "didAddListener",
  "didRemoveListener",
  "isDescriptor",
  "_onLookup",
]);

function isProxiedKey(target, key, receiver) {
  return (
    typeof key === "string" &&
    !(key in target) &&
    !EMBER_PROBES.has(key) &&
    !meta(receiver).isInitializing()
  );
}

function callWillDestroy(proxy) {
  proxy.willDestroy();
}

// Routes native reads and writes of proxied keys to `unknownProperty` and
// `setUnknownProperty`, so they hit the buffer and autotrack.
const nativeAccess = {
  get(target, key, receiver) {
    if (!isProxiedKey(target, key, receiver)) {
      return Reflect.get(target, key, receiver);
    }

    // Mirrors `get()`, which would re-enter this trap in production builds.
    const value = receiver.unknownProperty(key);
    consumeTag(tagFor(receiver, key));
    if (isArray(value)) {
      consumeTag(tagFor(value, "[]"));
    }
    return value;
  },

  set(target, key, value, receiver) {
    if (isProxiedKey(target, key, receiver)) {
      // `set()` would re-enter this trap in production builds.
      receiver.setUnknownProperty(key, value);
      return true;
    }

    return Reflect.set(target, key, value, receiver);
  },
};

function isEmpty(obj) {
  for (const key in obj) {
    if (hasOwnProp.call(obj, key)) {
      return false;
    }
  }
  return true;
}

/**
 * An `ObjectProxy` which holds writes in a buffer until they are applied to the
 * underlying `content`, so edits can be discarded without touching the original.
 *
 * Proxied keys can be read and written natively (`buffered.title`,
 * `buffered.title = "…"`) as well as through `get`/`set`.
 */
export default class BufferedProxy extends ObjectProxy {
  @tracked hasBufferedChanges;

  constructor() {
    super(...arguments);

    // Ember keys meta and destructors by identity, so re-establish them on the wrapper.
    const proxy = new Proxy(this, nativeAccess);
    meta(proxy).setInitializing();
    registerDestructor(proxy, callWillDestroy);
    return proxy;
  }

  init() {
    this.initializeBuffer();
    set(this, "hasBufferedChanges", false);
    super.init(...arguments);
  }

  @dependentKeyCompat
  get hasChanges() {
    return this.hasBufferedChanges;
  }

  initializeBuffer(onlyTheseKeys) {
    if (isArray(onlyTheseKeys) && !isEmpty(onlyTheseKeys)) {
      onlyTheseKeys.forEach((key) => delete this.buffer[key]);
    } else {
      set(this, "buffer", Object.create(null));
    }
  }

  unknownProperty(key) {
    const buffer = get(this, "buffer");

    return hasOwnProp.call(buffer, key)
      ? buffer[key]
      : super.unknownProperty(key);
  }

  setUnknownProperty(key, value) {
    const m = meta(this);

    // A prototype or still-initializing object has no buffer to delegate to.
    if (m.proto === this || (m.isInitializing && m.isInitializing())) {
      defineProperty(this, key, null, value);
      return value;
    }

    const { buffer, content } = getProperties(this, ["buffer", "content"]);
    const current = content == null ? undefined : get(content, key);
    const previous = hasOwnProp.call(buffer, key) ? buffer[key] : current;

    if (previous === value) {
      return;
    }

    if (current === value) {
      delete buffer[key];
      if (isEmpty(buffer)) {
        set(this, "hasBufferedChanges", false);
      }
    } else {
      buffer[key] = value;
      set(this, "hasBufferedChanges", true);
    }

    notifyPropertyChange(this, key);

    return value;
  }

  applyBufferedChanges(onlyTheseKeys) {
    const { buffer, content } = getProperties(this, ["buffer", "content"]);

    for (const key of Object.keys(buffer)) {
      if (isArray(onlyTheseKeys) && !onlyTheseKeys.includes(key)) {
        continue;
      }

      set(content, key, buffer[key]);
    }

    this.initializeBuffer(onlyTheseKeys);

    if (isEmpty(get(this, "buffer"))) {
      set(this, "hasBufferedChanges", false);
    }
  }

  discardBufferedChanges(onlyTheseKeys) {
    const buffer = get(this, "buffer");

    this.initializeBuffer(onlyTheseKeys);

    for (const key of Object.keys(buffer)) {
      if (isArray(onlyTheseKeys) && !onlyTheseKeys.includes(key)) {
        continue;
      }

      notifyPropertyChange(this, key);
    }

    if (isEmpty(get(this, "buffer"))) {
      set(this, "hasBufferedChanges", false);
    }
  }

  applyChanges(...args) {
    return this.applyBufferedChanges(...args);
  }

  discardChanges(...args) {
    return this.discardBufferedChanges(...args);
  }

  /** Whether a single key differs from `content`, rather than the whole buffer. */
  hasChanged(key) {
    const { buffer, content } = getProperties(this, ["buffer", "content"]);

    if (typeof key !== "string" || typeof get(buffer, key) === "undefined") {
      return false;
    }

    return get(buffer, key) !== get(content, key);
  }
}
