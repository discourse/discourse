# frozen_string_literal: true

module MiniRacerSandbox
  DEFAULT_MAX_ARRAY_BUFFER_BYTES = 10 * 1024 * 1024
  DEFAULT_MAX_RESULT_BYTES = 10 * 1024 * 1024
  DEFAULT_MAX_RESULT_NODES = 100_000
  DEFAULT_MAX_RESULT_DEPTH = 20

  OFF_HEAP_GLOBALS = %w[
    ArrayBuffer
    SharedArrayBuffer
    DataView
    Int8Array
    Uint8Array
    Uint8ClampedArray
    Int16Array
    Uint16Array
    Int32Array
    Uint32Array
    Float16Array
    Float32Array
    Float64Array
    BigInt64Array
    BigUint64Array
    WebAssembly
  ].freeze

  OFF_HEAP_GLOBALS_EXCEPT_UINT8 = (OFF_HEAP_GLOBALS - %w[ArrayBuffer Uint8Array]).freeze

  SAFE_EVAL_FN = "__discourseSafeEval"
  SAFE_CALL_FN = "__discourseSafeCall"
  SANITIZE_RESULT_FN = "__discourseSanitizeResult"

  def self.harden_globals(
    context,
    keep_uint8_array: false,
    max_array_buffer_bytes: DEFAULT_MAX_ARRAY_BUFFER_BYTES
  )
    if keep_uint8_array
      context.eval(bounded_uint8_array_script(max_array_buffer_bytes))
    else
      deletes = OFF_HEAP_GLOBALS.map { |name| "delete globalThis.#{name};" }.join("\n")
      context.eval(deletes)
    end
  end

  def self.install_safe_eval(
    context,
    max_result_bytes: DEFAULT_MAX_RESULT_BYTES,
    max_result_nodes: DEFAULT_MAX_RESULT_NODES,
    max_result_depth: DEFAULT_MAX_RESULT_DEPTH
  )
    context.eval(
      safe_eval_script(
        max_result_bytes: max_result_bytes,
        max_result_nodes: max_result_nodes,
        max_result_depth: max_result_depth,
      ),
    )
  end

  def self.safe_eval(context, code)
    context.call(SAFE_EVAL_FN, code)
  rescue MiniRacer::RuntimeError => e
    if e.message.start_with?("SyntaxError:") &&
         e.backtrace&.first == "JavaScript at eval (<anonymous>)"
      raise MiniRacer::ParseError, e.message
    end
    raise
  end

  def self.safe_call(context, fn_name, *args)
    context.call(SAFE_CALL_FN, fn_name, *args)
  end

  def self.bounded_uint8_array_script(max_bytes)
    deletes = OFF_HEAP_GLOBALS_EXCEPT_UINT8.map { |name| "delete globalThis.#{name};" }.join("\n")
    <<~JS
      (function() {
        "use strict";
        const MAX_BYTES = #{Integer(max_bytes)};
        let allocatedBytes = 0;

        const OrigArrayBuffer = globalThis.ArrayBuffer;
        const OrigUint8Array = globalThis.Uint8Array;
        const OrigTypedArrayCtor = Object.getPrototypeOf(OrigUint8Array);
        const OrigReflectApply = Reflect.apply;
        const OrigReflectConstruct = Reflect.construct;
        const OrigReflectGet = Reflect.get;
        const OrigNumber = Number;
        const OrigIsFinite = Number.isFinite;
        const OrigIsNaN = Number.isNaN;
        const OrigMaxSafeInteger = Number.MAX_SAFE_INTEGER;
        const OrigMathTrunc = Math.trunc;
        const OrigMathMax = Math.max;
        const OrigMathMin = Math.min;
        const OrigRangeError = RangeError;
        const OrigTypeError = TypeError;
        const OrigIsView = OrigArrayBuffer.isView;
        const OrigSymbolSpecies = Symbol.species;
        const OrigSymbolIterator = Symbol.iterator;
        const OrigDefineProperty = Object.defineProperty;
        const OrigArrayBufferProto = OrigArrayBuffer.prototype;
        const OrigUint8ArrayProto = OrigUint8Array.prototype;
        const OrigTypedArrayProto = Object.getPrototypeOf(OrigUint8ArrayProto);
        const origAbResize = OrigArrayBufferProto.resize;
        const origAbTransfer = OrigArrayBufferProto.transfer;
        const origAbTransferFixed = OrigArrayBufferProto.transferToFixedLength;
        const origTaSet = OrigTypedArrayProto.set;
        const origTaToReversed = OrigTypedArrayProto.toReversed;
        const origTaToSorted = OrigTypedArrayProto.toSorted;
        const origTaWith = OrigTypedArrayProto.with;
        const origByteLengthGetter = Object.getOwnPropertyDescriptor(
          OrigArrayBufferProto,
          "byteLength"
        ).get;
        const origMaxByteLengthDesc = Object.getOwnPropertyDescriptor(
          OrigArrayBufferProto,
          "maxByteLength"
        );
        const origMaxByteLengthGetter = origMaxByteLengthDesc
          ? origMaxByteLengthDesc.get
          : origByteLengthGetter;
        const origTaByteLengthGetter = Object.getOwnPropertyDescriptor(
          OrigTypedArrayProto,
          "byteLength"
        ).get;

        function reserve(bytes) {
          const n = OrigNumber(bytes);
          if (!OrigIsFinite(n) || n < 0 || n > MAX_BYTES || allocatedBytes + n > MAX_BYTES) {
            throw new OrigRangeError("ArrayBuffer allocation exceeds memory limit");
          }
          allocatedBytes += n;
        }

        function toIndex(val) {
          if (val === undefined) {
            return 0;
          }
          const n = OrigNumber(val);
          if (OrigIsNaN(n) || n === 0) {
            return 0;
          }
          const intVal = OrigMathTrunc(n);
          if (!OrigIsFinite(intVal) || intVal < 0 || intVal > OrigMaxSafeInteger) {
            throw new OrigRangeError("ArrayBuffer allocation exceeds memory limit");
          }
          return intVal;
        }

        function toIntOrDefault(val, fallback) {
          if (val === undefined) {
            return fallback;
          }
          const n = OrigNumber(val);
          if (OrigIsNaN(n)) {
            return 0;
          }
          if (!OrigIsFinite(n)) {
            return n < 0 ? -Infinity : Infinity;
          }
          return OrigMathTrunc(n);
        }

        function isRealArrayBuffer(val) {
          try {
            OrigReflectApply(origByteLengthGetter, val, []);
            return true;
          } catch {
            return false;
          }
        }

        function defineIndex(arr, idx, val) {
          OrigDefineProperty(arr, idx, {
            value: val,
            enumerable: true,
            writable: true,
            configurable: true,
          });
        }

        function materializeBoundedList(src, mapFn, thisArg) {
          const limit = MAX_BYTES - allocatedBytes;
          const items = [];
          const iterMethod = src[OrigSymbolIterator];
          if (typeof iterMethod === "function") {
            const iter = OrigReflectApply(iterMethod, src, []);
            while (true) {
              const step = OrigReflectApply(iter.next, iter, []);
              if (step.done) {
                break;
              }
              if (items.length >= limit) {
                throw new OrigRangeError("ArrayBuffer allocation exceeds memory limit");
              }
              defineIndex(items, items.length, step.value);
            }
            if (mapFn) {
              for (let i = 0; i < items.length; i++) {
                defineIndex(items, i, OrigReflectApply(mapFn, thisArg, [items[i], i]));
              }
            }
            return items;
          }

          const len = toIndex(src.length);
          if (len > limit) {
            throw new OrigRangeError("ArrayBuffer allocation exceeds memory limit");
          }
          for (let i = 0; i < len; i++) {
            const v = src[i];
            defineIndex(items, i, mapFn ? OrigReflectApply(mapFn, thisArg, [v, i]) : v);
          }
          return items;
        }

        function allocateUint8FromItems(items, newTarget) {
          const len = items.length;
          reserve(len);
          const out = OrigReflectConstruct(OrigUint8Array, [len], newTarget);
          for (let i = 0; i < len; i++) {
            out[i] = items[i];
          }
          return out;
        }

        const GuardedArrayBuffer = new Proxy(OrigArrayBuffer, {
          construct(target, args, newTarget) {
            const len = args.length > 0 ? toIndex(args[0]) : 0;
            let safeArgs;
            let required = len;
            if (args[1] !== undefined && args[1] !== null && typeof args[1] === "object") {
              const rawMax = args[1].maxByteLength;
              if (rawMax !== undefined) {
                const maxLen = toIndex(rawMax);
                required = OrigMathMax(len, maxLen);
                safeArgs = [len, { maxByteLength: maxLen }];
              } else {
                safeArgs = [len];
              }
            } else {
              safeArgs = [len];
            }
            reserve(required);
            const resolvedNewTarget = newTarget === GuardedArrayBuffer ? target : newTarget;
            return OrigReflectConstruct(target, safeArgs, resolvedNewTarget);
          },
          get(target, prop, receiver) {
            if (prop === OrigSymbolSpecies) {
              return GuardedArrayBuffer;
            }
            return OrigReflectGet(target, prop, receiver);
          },
        });

        const GuardedUint8Array = new Proxy(OrigUint8Array, {
          construct(target, args, newTarget) {
            const resolvedNewTarget = newTarget === GuardedUint8Array ? target : newTarget;
            if (args.length === 0) {
              return OrigReflectConstruct(target, [], resolvedNewTarget);
            }

            const first = args[0];
            if (first === null || typeof first !== "object") {
              const len = toIndex(first);
              reserve(len);
              return OrigReflectConstruct(target, [len], resolvedNewTarget);
            }

            if (isRealArrayBuffer(first)) {
              const hasOffset = args.length > 1 && args[1] !== undefined;
              const hasLength = args.length > 2 && args[2] !== undefined;
              let safeArgs;
              if (hasLength) {
                safeArgs = [first, hasOffset ? toIndex(args[1]) : 0, toIndex(args[2])];
              } else if (hasOffset) {
                safeArgs = [first, toIndex(args[1])];
              } else {
                safeArgs = [first];
              }
              return OrigReflectConstruct(target, safeArgs, resolvedNewTarget);
            }

            if (OrigIsView(first)) {
              const len = OrigReflectApply(origTaByteLengthGetter, first, []);
              reserve(len);
              const out = OrigReflectConstruct(target, [len], resolvedNewTarget);
              OrigReflectApply(origTaSet, out, [first]);
              return out;
            }

            const items = materializeBoundedList(first);
            return allocateUint8FromItems(items, resolvedNewTarget);
          },
          get(target, prop, receiver) {
            if (prop === OrigSymbolSpecies) {
              return GuardedUint8Array;
            }
            if (prop === "from") {
              return function(src, mapFn, thisArg) {
                if (src === null || src === undefined) {
                  throw new OrigTypeError("Cannot convert undefined or null to object");
                }
                if (mapFn !== undefined && typeof mapFn !== "function") {
                  throw new OrigTypeError("mapFn is not a function");
                }
                const items = materializeBoundedList(src, mapFn, thisArg);
                return allocateUint8FromItems(items, OrigUint8Array);
              };
            }
            if (prop === "of") {
              return function(...items) {
                return allocateUint8FromItems(items, OrigUint8Array);
              };
            }
            return OrigReflectGet(target, prop, receiver);
          },
        });

        OrigDefineProperty(OrigArrayBuffer, OrigSymbolSpecies, {
          get() {
            return GuardedArrayBuffer;
          },
          configurable: false,
        });

        OrigDefineProperty(OrigTypedArrayCtor, OrigSymbolSpecies, {
          get() {
            return GuardedUint8Array;
          },
          configurable: false,
        });

        OrigDefineProperty(OrigArrayBufferProto, "constructor", {
          value: GuardedArrayBuffer,
          writable: false,
          configurable: false,
        });

        OrigDefineProperty(OrigUint8ArrayProto, "constructor", {
          value: GuardedUint8Array,
          writable: false,
          configurable: false,
        });

        OrigDefineProperty(OrigArrayBufferProto, "slice", {
          value: function(begin, end) {
            const len = OrigReflectApply(origByteLengthGetter, this, []);
            const start = toIntOrDefault(begin, 0);
            const stop = toIntOrDefault(end, len);
            const normStart =
              start < 0 ? OrigMathMax(len + start, 0) : OrigMathMin(start, len);
            const normStop = stop < 0 ? OrigMathMax(len + stop, 0) : OrigMathMin(stop, len);
            const sliceLen = OrigMathMax(normStop - normStart, 0);
            reserve(sliceLen);
            const out = OrigReflectConstruct(OrigArrayBuffer, [sliceLen], OrigArrayBuffer);
            if (sliceLen > 0) {
              const dst = OrigReflectConstruct(OrigUint8Array, [out], OrigUint8Array);
              const src = OrigReflectConstruct(
                OrigUint8Array,
                [this, normStart, sliceLen],
                OrigUint8Array
              );
              OrigReflectApply(origTaSet, dst, [src]);
            }
            return out;
          },
          writable: false,
          configurable: false,
        });

        if (origAbResize) {
          OrigDefineProperty(OrigArrayBufferProto, "resize", {
            value: function(newLength) {
              const alreadyReserved = OrigReflectApply(origMaxByteLengthGetter, this, []);
              const next = toIndex(newLength);
              if (next > alreadyReserved) {
                reserve(next - alreadyReserved);
              }
              return OrigReflectApply(origAbResize, this, [next]);
            },
            writable: false,
            configurable: false,
          });
        }

        if (origAbTransfer) {
          OrigDefineProperty(OrigArrayBufferProto, "transfer", {
            value: function(newLength) {
              const cur = OrigReflectApply(origByteLengthGetter, this, []);
              const alreadyReserved = OrigReflectApply(origMaxByteLengthGetter, this, []);
              const next = newLength === undefined ? cur : toIndex(newLength);
              if (next > alreadyReserved) {
                reserve(next - alreadyReserved);
              }
              return OrigReflectApply(origAbTransfer, this, [next]);
            },
            writable: false,
            configurable: false,
          });
        }

        if (origAbTransferFixed) {
          OrigDefineProperty(OrigArrayBufferProto, "transferToFixedLength", {
            value: function(newLength) {
              const cur = OrigReflectApply(origByteLengthGetter, this, []);
              const alreadyReserved = OrigReflectApply(origMaxByteLengthGetter, this, []);
              const next = newLength === undefined ? cur : toIndex(newLength);
              if (next > alreadyReserved) {
                reserve(next - alreadyReserved);
              }
              return OrigReflectApply(origAbTransferFixed, this, [next]);
            },
            writable: false,
            configurable: false,
          });
        }

        OrigDefineProperty(OrigTypedArrayProto, "slice", {
          value: function(begin, end) {
            const len = OrigReflectApply(origTaByteLengthGetter, this, []);
            const start = toIntOrDefault(begin, 0);
            const stop = toIntOrDefault(end, len);
            const normStart =
              start < 0 ? OrigMathMax(len + start, 0) : OrigMathMin(start, len);
            const normStop = stop < 0 ? OrigMathMax(len + stop, 0) : OrigMathMin(stop, len);
            const sliceLen = OrigMathMax(normStop - normStart, 0);
            reserve(sliceLen);
            const out = OrigReflectConstruct(OrigUint8Array, [sliceLen], OrigUint8Array);
            for (let i = 0; i < sliceLen; i++) {
              out[i] = this[normStart + i];
            }
            return out;
          },
          writable: false,
          configurable: false,
        });

        OrigDefineProperty(OrigTypedArrayProto, "map", {
          value: function(fn, thisArg) {
            if (typeof fn !== "function") {
              throw new OrigTypeError("callback is not a function");
            }
            const len = OrigReflectApply(origTaByteLengthGetter, this, []);
            reserve(len);
            const out = OrigReflectConstruct(OrigUint8Array, [len], OrigUint8Array);
            for (let i = 0; i < len; i++) {
              out[i] = OrigReflectApply(fn, thisArg, [this[i], i, this]);
            }
            return out;
          },
          writable: false,
          configurable: false,
        });

        OrigDefineProperty(OrigTypedArrayProto, "filter", {
          value: function(fn, thisArg) {
            if (typeof fn !== "function") {
              throw new OrigTypeError("callback is not a function");
            }
            const len = OrigReflectApply(origTaByteLengthGetter, this, []);
            const limit = MAX_BYTES - allocatedBytes;
            const kept = [];
            for (let i = 0; i < len; i++) {
              const v = this[i];
              if (OrigReflectApply(fn, thisArg, [v, i, this])) {
                if (kept.length >= limit) {
                  throw new OrigRangeError("ArrayBuffer allocation exceeds memory limit");
                }
                defineIndex(kept, kept.length, v);
              }
            }
            return allocateUint8FromItems(kept, OrigUint8Array);
          },
          writable: false,
          configurable: false,
        });

        if (origTaToReversed) {
          OrigDefineProperty(OrigTypedArrayProto, "toReversed", {
            value: function() {
              reserve(OrigReflectApply(origTaByteLengthGetter, this, []));
              return OrigReflectApply(origTaToReversed, this, []);
            },
            writable: false,
            configurable: false,
          });
        }

        if (origTaToSorted) {
          OrigDefineProperty(OrigTypedArrayProto, "toSorted", {
            value: function(compareFn) {
              reserve(OrigReflectApply(origTaByteLengthGetter, this, []));
              return OrigReflectApply(origTaToSorted, this, [compareFn]);
            },
            writable: false,
            configurable: false,
          });
        }

        if (origTaWith) {
          OrigDefineProperty(OrigTypedArrayProto, "with", {
            value: function(index, value) {
              reserve(OrigReflectApply(origTaByteLengthGetter, this, []));
              return OrigReflectApply(origTaWith, this, [index, value]);
            },
            writable: false,
            configurable: false,
          });
        }

        OrigDefineProperty(globalThis, "ArrayBuffer", {
          value: GuardedArrayBuffer,
          writable: false,
          configurable: false,
        });

        OrigDefineProperty(globalThis, "Uint8Array", {
          value: GuardedUint8Array,
          writable: false,
          configurable: false,
        });

        #{deletes}
      })();
    JS
  end
  private_class_method :bounded_uint8_array_script

  def self.safe_eval_script(max_result_bytes:, max_result_nodes:, max_result_depth:)
    <<~JS
      (function() {
        "use strict";
        const MAX_BYTES = #{Integer(max_result_bytes)};
        const MAX_NODES = #{Integer(max_result_nodes)};
        const MAX_DEPTH = #{Integer(max_result_depth)};

        const origEval = globalThis.eval;
        const origReflectApply = Reflect.apply;
        const origIsFinite = Number.isFinite;
        const origMathTrunc = Math.trunc;
        const origIsArray = Array.isArray;
        const origKeys = Object.keys;
        const origGetPrototypeOf = Object.getPrototypeOf;
        const origDate = Date;
        const origDateGetTime = Date.prototype.getTime;
        const origBigIntToString = BigInt.prototype.toString;
        const origRangeError = RangeError;
        const origDefineProperty = Object.defineProperty;
        const origIsView = globalThis.ArrayBuffer ? globalThis.ArrayBuffer.isView : null;
        const origAbProto = globalThis.ArrayBuffer ? globalThis.ArrayBuffer.prototype : null;
        const origAbByteLengthGetter = origAbProto
          ? Object.getOwnPropertyDescriptor(origAbProto, "byteLength").get
          : null;
        const origUint8Array = globalThis.Uint8Array || null;
        const origUint8Proto = origUint8Array ? origUint8Array.prototype : null;
        const origTypedArrayProto = origUint8Proto ? origGetPrototypeOf(origUint8Proto) : null;
        const origTaByteLengthGetter = origTypedArrayProto
          ? Object.getOwnPropertyDescriptor(origTypedArrayProto, "byteLength").get
          : null;
        const origTaBufferGetter = origTypedArrayProto
          ? Object.getOwnPropertyDescriptor(origTypedArrayProto, "buffer").get
          : null;

        function sanitizeResult(root) {
          let nodes = 0;
          let bytes = 0;

          function clone(value, depth) {
            nodes += 1;
            if (nodes > MAX_NODES) {
              throw new origRangeError("JavaScript result exceeds maximum allowed node count");
            }

            if (value === null || value === undefined) {
              return value;
            }

            const t = typeof value;
            if (t === "boolean" || t === "number" || t === "function") {
              return value;
            }

            if (t === "bigint") {
              const s = origReflectApply(origBigIntToString, value, []);
              bytes += s.length;
              if (bytes > MAX_BYTES) {
                throw new origRangeError("JavaScript result exceeds maximum allowed size");
              }
              return value;
            }

            if (t === "string") {
              bytes += value.length * 2;
              if (bytes > MAX_BYTES) {
                throw new origRangeError("JavaScript result exceeds maximum allowed size");
              }
              return value;
            }

            if (t === "symbol") {
              return undefined;
            }

            try {
              const timestamp = origReflectApply(origDateGetTime, value, []);
              return new origDate(timestamp);
            } catch {}

            if (
              origIsView &&
              origTaByteLengthGetter &&
              origTaBufferGetter &&
              origAbByteLengthGetter &&
              origIsView(value) &&
              origGetPrototypeOf(value) === origUint8Proto
            ) {
              const len = origReflectApply(origTaByteLengthGetter, value, []);
              const buf = origReflectApply(origTaBufferGetter, value, []);
              const bufLen = origReflectApply(origAbByteLengthGetter, buf, []);
              bytes += bufLen > len ? bufLen : len;
              if (bytes > MAX_BYTES) {
                throw new origRangeError("JavaScript result exceeds maximum allowed size");
              }
              return value;
            }

            if (depth >= MAX_DEPTH) {
              throw new origRangeError("JavaScript result exceeds maximum nesting depth");
            }

            if (origIsArray(value)) {
              const len = value.length;
              if (
                typeof len !== "number" ||
                !origIsFinite(len) ||
                len < 0 ||
                origMathTrunc(len) !== len ||
                len > MAX_NODES
              ) {
                throw new origRangeError("JavaScript result exceeds maximum allowed node count");
              }
              const out = [];
              out.length = len;
              for (let i = 0; i < len; i++) {
                if (i in value) {
                  origDefineProperty(out, i, {
                    value: clone(value[i], depth + 1),
                    enumerable: true,
                    writable: true,
                    configurable: true,
                  });
                }
              }
              return out;
            }

            const keys = origKeys(value);
            const out = {};
            for (let i = 0; i < keys.length; i++) {
              const k = keys[i];
              bytes += k.length * 2;
              if (bytes > MAX_BYTES) {
                throw new origRangeError("JavaScript result exceeds maximum allowed size");
              }
              origDefineProperty(out, k, {
                value: clone(value[k], depth + 1),
                enumerable: true,
                writable: true,
                configurable: true,
              });
            }
            return out;
          }

          return clone(root, 0);
        }

        origDefineProperty(globalThis, "#{SANITIZE_RESULT_FN}", {
          value: sanitizeResult,
          writable: false,
          enumerable: false,
          configurable: false,
        });

        origDefineProperty(globalThis, "#{SAFE_EVAL_FN}", {
          value: function(code) {
            return sanitizeResult(origEval(code));
          },
          writable: false,
          enumerable: false,
          configurable: false,
        });

        origDefineProperty(globalThis, "#{SAFE_CALL_FN}", {
          value: function(fnName) {
            const args = [];
            for (let i = 1; i < arguments.length; i++) {
              origDefineProperty(args, i - 1, {
                value: arguments[i],
                enumerable: true,
                writable: true,
                configurable: true,
              });
            }
            return sanitizeResult(origReflectApply(globalThis[fnName], globalThis, args));
          },
          writable: false,
          enumerable: false,
          configurable: false,
        });
      })();
    JS
  end
  private_class_method :safe_eval_script
end
