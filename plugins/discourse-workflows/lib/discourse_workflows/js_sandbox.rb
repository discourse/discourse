# frozen_string_literal: true

module DiscourseWorkflows
  class JsSandbox
    EVAL_TIMEOUT_MS = 100
    MAX_INJECTED_JSON_BYTES = 5.megabytes
    MAX_MEMORY_BYTES = 50.megabytes
    MARSHAL_STACK_DEPTH = 20

    attr_reader :js_context, :log

    class BudgetExceededError < StandardError
    end

    class SandboxError < StandardError
    end

    class PayloadTooLargeError < StandardError
    end

    def initialize(
      workflow_context,
      user: nil,
      vars: nil,
      workflow_vars: nil,
      capture_logs: false,
      budget_tracker: nil
    )
      @workflow_context = workflow_context
      @user = user
      @vars = vars || DiscourseWorkflows::Variable.where(workflow_id: nil).pluck(:key, :value).to_h
      @workflow_vars = workflow_vars || {}
      @budget_tracker = budget_tracker
      @site_setting_store = SiteSettingStore.new
      @js_context = create_js_context
      setup_core_environment!
      setup_console_capture! if capture_logs
    end

    def eval(code)
      started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      MiniRacerSandbox.safe_eval(@js_context, code)
    rescue MiniRacer::ScriptTerminatedError
      raise BudgetExceededError, "JavaScript evaluation exceeded #{EVAL_TIMEOUT_MS}ms time limit"
    rescue MiniRacer::Error => e
      raise SandboxError, "Sandbox execution failed: #{e.message}"
    rescue SandboxError, PayloadTooLargeError
      raise
    rescue StandardError => e
      raise SandboxError, "Sandbox execution failed: #{e.message}"
    ensure
      finish_eval!(started_at)
    end

    def exec(code)
      started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      @js_context.eval("#{code}\n;undefined;")
      nil
    rescue MiniRacer::ScriptTerminatedError
      raise BudgetExceededError, "JavaScript evaluation exceeded #{EVAL_TIMEOUT_MS}ms time limit"
    rescue MiniRacer::Error => e
      raise SandboxError, "Sandbox execution failed: #{e.message}"
    rescue SandboxError, PayloadTooLargeError
      raise
    rescue StandardError => e
      raise SandboxError, "Sandbox execution failed: #{e.message}"
    ensure
      finish_eval!(started_at)
    end

    def rebind_code_item(item, item_index: 0)
      item_js = serialize_json_payload(item, label: "$input.item")
      self.exec("$input.item = #{item_js}; __itemIndex = #{item_index};")
    end

    def rebind_expression_item(item, item_index: 0)
      item_js = serialize_json_payload(item, label: "$input.item")
      self.exec(
        "$input.item = #{item_js}; " \
          "__data[\"__inputItem\"] = $input.item; " \
          "__data[\"$json\"] = $input.item.json; " \
          "__data[\"$itemIndex\"] = #{item_index};",
      )
    end

    def declare_json(name, value)
      value_js = serialize_json_payload(value, label: name)
      self.exec("var #{name} = #{value_js};")
    end

    def attach(name, callable)
      @js_context.attach(name, callable)
    end

    def self.serialize_json_payload(value, label:)
      payload = value.to_json

      return payload if payload.bytesize <= MAX_INJECTED_JSON_BYTES

      raise PayloadTooLargeError,
            "Sandbox payload '#{label}' exceeds #{MAX_INJECTED_JSON_BYTES} bytes"
    end

    def dispose
      @js_context&.dispose
      @js_context = nil
    end

    class SiteSettingStore
      def initialize
        @values_by_name = {}
      end

      def fetch(name)
        return @values_by_name[name] if @values_by_name.key?(name)

        sym = name.to_s.to_sym
        @values_by_name[name] = if SiteSetting.secret_settings.include?(sym) ||
             SiteSetting.hidden_settings.include?(sym)
          "[FILTERED]"
        else
          SiteSetting.get(name)
        end
      end
    end

    private

    def create_js_context
      ctx =
        MiniRacer::Context.new(
          timeout: EVAL_TIMEOUT_MS,
          max_memory: MAX_MEMORY_BYTES,
          marshal_stack_depth: MARSHAL_STACK_DEPTH,
        )
      MiniRacerSandbox.harden_globals(ctx)
      MiniRacerSandbox.install_safe_eval(ctx)
      ctx
    end

    MAX_LOG_MESSAGE_CHARS = 4_096
    MAX_LOG_NODES = 1_000
    MAX_LOG_DEPTH = 10
    MAX_CALLBACK_ARG_CHARS = 1_024
    MAX_URL_ARG_CHARS = 8_192

    def setup_core_environment!
      @js_context.attach("__getSiteSetting", method(:fetch_site_setting))
      @js_context.attach("__getNodeItem", method(:fetch_node_item))
      @js_context.attach("__getNodeItems", method(:fetch_node_items))
      @js_context.attach("__getNodeContext", method(:fetch_node_context))
      @js_context.attach("__getNodeParams", method(:fetch_node_params))
      @js_context.attach("__isNodeExecuted", method(:node_executed?))
      @js_context.attach("__absoluteUrl", method(:absolute_url))

      execution = @workflow_context.fetch("__execution") { {} }
      declare_json("__vars", @vars)
      declare_json("__workflow_vars", @workflow_vars)
      declare_json("__executionData", execution)
      declare_json("__currentUser", build_current_user)

      exec(<<~JS)
        (function() {
          "use strict";
          const MAX_ARG_CHARS = #{MAX_CALLBACK_ARG_CHARS};
          const MAX_URL_CHARS = #{MAX_URL_ARG_CHARS};
          const origDefineProperty = Object.defineProperty;
          const origFreeze = Object.freeze;
          const origJsonParse = JSON.parse;
          const origString = String;
          const origNumber = Number;
          const origIsFinite = Number.isFinite;
          const origMathTrunc = Math.trunc;
          const origRangeError = RangeError;
          const origReflectApply = Reflect.apply;

          const rawGetSiteSetting = globalThis.__getSiteSetting;
          const rawGetNodeItem = globalThis.__getNodeItem;
          const rawGetNodeItems = globalThis.__getNodeItems;
          const rawGetNodeContext = globalThis.__getNodeContext;
          const rawGetNodeParams = globalThis.__getNodeParams;
          const rawIsNodeExecuted = globalThis.__isNodeExecuted;
          const rawAbsoluteUrl = globalThis.__absoluteUrl;

          delete globalThis.__getSiteSetting;
          delete globalThis.__getNodeItem;
          delete globalThis.__getNodeItems;
          delete globalThis.__getNodeContext;
          delete globalThis.__getNodeParams;
          delete globalThis.__isNodeExecuted;
          delete globalThis.__absoluteUrl;

          function boundString(val, maxChars = MAX_ARG_CHARS) {
            if (typeof val === "symbol") {
              return "";
            }
            const str = typeof val === "string" ? val : origString(val);
            if (str.length > maxChars) {
              throw new origRangeError("Callback argument exceeds maximum length of " + maxChars);
            }
            return str;
          }

          function boundOptionalInt(val) {
            if (val === undefined || val === null) {
              return null;
            }
            const n = origNumber(val);
            if (!origIsFinite(n)) {
              return null;
            }
            return origMathTrunc(n);
          }

          origDefineProperty(globalThis, '$vars', {
            value: origFreeze(__vars)
          });
          origDefineProperty(globalThis, '$workflow_vars', {
            value: origFreeze(__workflow_vars)
          });
          origDefineProperty(globalThis, '$execution', {
            value: origFreeze(__executionData)
          });
          origDefineProperty(globalThis, '$current_user', {
            value: origFreeze(__currentUser)
          });
          origDefineProperty(globalThis, '$site_settings', {
            value: new Proxy({}, {
              get: function(target, prop) {
                if (typeof prop === "symbol") return undefined;
                if (prop in target) return target[prop];
                target[prop] = origReflectApply(rawGetSiteSetting, null, [boundString(prop)]);
                return target[prop];
              },
              set: function() { return false; }
            })
          });

          function __WorkflowNodeOutput(name) {
            this.name = boundString(name);
          }

          function __workflowItemIndex() {
            return typeof __itemIndex === "undefined" ? 0 : boundOptionalInt(__itemIndex);
          }

          origDefineProperty(__WorkflowNodeOutput.prototype, 'item', {
            get: function() {
              return origJsonParse(
                origReflectApply(rawGetNodeItem, null, [boundString(this.name), __workflowItemIndex()])
              );
            },
            configurable: true
          });

          origDefineProperty(__WorkflowNodeOutput.prototype, 'context', {
            get: function() {
              return origJsonParse(
                origReflectApply(rawGetNodeContext, null, [boundString(this.name)])
              );
            },
            configurable: true
          });

          origDefineProperty(__WorkflowNodeOutput.prototype, 'params', {
            get: function() {
              return origJsonParse(
                origReflectApply(rawGetNodeParams, null, [boundString(this.name)])
              );
            },
            configurable: true
          });

          origDefineProperty(__WorkflowNodeOutput.prototype, 'isExecuted', {
            get: function() {
              return origReflectApply(rawIsNodeExecuted, null, [boundString(this.name)]);
            },
            configurable: true
          });

          __WorkflowNodeOutput.prototype.itemMatching = function(itemIndex) {
            if (itemIndex === undefined) {
              throw new Error("Missing item index for .itemMatching()");
            }
            return origJsonParse(
              origReflectApply(rawGetNodeItem, null, [boundString(this.name), boundOptionalInt(itemIndex)])
            );
          };

          __WorkflowNodeOutput.prototype.pairedItem = function(itemIndex) {
            return origJsonParse(
              origReflectApply(rawGetNodeItem, null, [
                boundString(this.name),
                itemIndex === undefined ? __workflowItemIndex() : boundOptionalInt(itemIndex)
              ])
            );
          };

          __WorkflowNodeOutput.prototype.all = function(branchIndex, runIndex) {
            return origJsonParse(
              origReflectApply(rawGetNodeItems, null, [
                boundString(this.name),
                boundOptionalInt(branchIndex),
                boundOptionalInt(runIndex)
              ])
            );
          };

          __WorkflowNodeOutput.prototype.first = function(branchIndex, runIndex) {
            var items = this.all(branchIndex, runIndex);
            return items[0] || { json: {} };
          };

          __WorkflowNodeOutput.prototype.last = function(branchIndex, runIndex) {
            var items = this.all(branchIndex, runIndex);
            return items[items.length - 1] || { json: {} };
          };

          origDefineProperty(globalThis, '$', {
            value: function(name) {
              return new __WorkflowNodeOutput(name);
            },
            configurable: true,
            writable: false
          });

          origDefineProperty(globalThis, '$helpers', {
            value: origFreeze({
              absoluteUrl: function(path) {
                return origReflectApply(rawAbsoluteUrl, null, [boundString(path, MAX_URL_CHARS)]);
              }
            })
          });
        })();
      JS
    end

    def fetch_site_setting(name)
      @site_setting_store.fetch(name)&.to_s
    rescue StandardError
      nil
    end

    def absolute_url(path)
      UrlHelper.absolute_without_cdn(path.to_s)
    end

    def fetch_node_item(name, item_index = nil)
      serialize_json_payload(
        node_output_proxy.item(name, item_index: item_index),
        label: "$().item",
      )
    end

    def fetch_node_items(name, branch_index = nil, run_index = nil)
      serialize_json_payload(
        node_output_proxy.all(name, branch_index:, run_index:),
        label: "$().all()",
      )
    end

    def fetch_node_context(name)
      serialize_json_payload(node_output_proxy.context(name), label: "$().context")
    end

    def fetch_node_params(name)
      serialize_json_payload(node_output_proxy.params(name), label: "$().params")
    end

    def node_executed?(name)
      node_output_proxy.executed?(name)
    end

    def node_output_proxy
      @node_output_proxy ||= NodeOutputProxy.new(@workflow_context)
    end

    def build_current_user
      return {} unless @user
      ExpressionContextSchema
        .environment_symbols
        .dig("$current_user", :fields)
        .to_h { |field_name, _| [field_name, @user.public_send(field_name)] }
    end

    def setup_console_capture!
      @log = Executor::StepLog.new
      capture =
        proc do |level, message|
          @log.public_send(level, message.to_s.byteslice(0, MAX_LOG_MESSAGE_CHARS).scrub)
        end
      @js_context.attach("__captureLog", proc { |message| capture.call(:info, message) })
      @js_context.attach("__captureWarn", proc { |message| capture.call(:warn, message) })
      @js_context.attach("__captureError", proc { |message| capture.call(:error, message) })

      exec(<<~JS)
        (function() {
          "use strict";
          const MAX_CHARS = #{MAX_LOG_MESSAGE_CHARS};
          const MAX_NODES = #{MAX_LOG_NODES};
          const MAX_DEPTH = #{MAX_LOG_DEPTH};
          const MAX_ENTRIES = #{Executor::StepLog::MAX_ENTRIES};

          const origDefineProperty = Object.defineProperty;
          const origFreeze = Object.freeze;
          const origKeys = Object.keys;
          const origIsArray = Array.isArray;
          const origReflectApply = Reflect.apply;
          const origStringSlice = String.prototype.slice;
          const origNumberToString = Number.prototype.toString;
          const origBigIntToString = BigInt.prototype.toString;
          const origDateToISOString = Date.prototype.toISOString;
          const origSymbolToString = Symbol.prototype.toString;

          const rawLog = globalThis.__captureLog;
          const rawWarn = globalThis.__captureWarn;
          const rawError = globalThis.__captureError;
          delete globalThis.__captureLog;
          delete globalThis.__captureWarn;
          delete globalThis.__captureError;

          let capturedEntries = 0;

          function formatArgs(args) {
            let out = "";
            let nodes = 0;
            let truncated = false;

            function append(str) {
              if (truncated) {
                return;
              }
              const remaining = MAX_CHARS - out.length;
              if (remaining <= 0) {
                truncated = true;
                return;
              }
              if (str.length > remaining) {
                out += origReflectApply(origStringSlice, str, [0, remaining]);
                truncated = true;
              } else {
                out += str;
              }
            }

            function writeValue(value, depth) {
              if (truncated) {
                return;
              }
              nodes += 1;
              if (nodes > MAX_NODES) {
                truncated = true;
                return;
              }
              if (value === null) {
                append("null");
                return;
              }
              if (value === undefined) {
                append("undefined");
                return;
              }
              const t = typeof value;
              if (t === "string") {
                append(value);
                return;
              }
              if (t === "boolean") {
                append(value ? "true" : "false");
                return;
              }
              if (t === "number") {
                append(origReflectApply(origNumberToString, value, []));
                return;
              }
              if (t === "bigint") {
                append(origReflectApply(origBigIntToString, value, []));
                return;
              }
              if (t === "symbol") {
                append(origReflectApply(origSymbolToString, value, []));
                return;
              }
              if (t === "function") {
                append("[Function]");
                return;
              }
              try {
                append(origReflectApply(origDateToISOString, value, []));
                return;
              } catch {}

              if (depth >= MAX_DEPTH) {
                append("[Object]");
                return;
              }

              if (origIsArray(value)) {
                append("[");
                const len = value.length;
                for (let i = 0; i < len && !truncated; i++) {
                  if (i > 0) append(", ");
                  writeValue(value[i], depth + 1);
                }
                append("]");
                return;
              }

              const keys = origKeys(value);
              append("{");
              for (let i = 0; i < keys.length && !truncated; i++) {
                if (i > 0) append(", ");
                append(keys[i]);
                append(": ");
                writeValue(value[keys[i]], depth + 1);
              }
              append("}");
            }

            for (let i = 0; i < args.length && !truncated; i++) {
              if (i > 0) append(" ");
              writeValue(args[i], 0);
            }

            if (truncated) {
              const limit = MAX_CHARS > 3 ? MAX_CHARS - 3 : 0;
              out = origReflectApply(origStringSlice, out, [0, limit]) + "...";
            }
            return out;
          }

          function emit(fn, args) {
            if (capturedEntries >= MAX_ENTRIES) {
              return;
            }
            capturedEntries += 1;
            origReflectApply(fn, null, [formatArgs(args)]);
          }

          origDefineProperty(globalThis, 'console', {
            value: origFreeze({
              log: function() { emit(rawLog, arguments); },
              info: function() { emit(rawLog, arguments); },
              warn: function() { emit(rawWarn, arguments); },
              error: function() { emit(rawError, arguments); }
            })
          });
        })();
      JS
    end

    def finish_eval!(started_at)
      return unless started_at

      elapsed_ms = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at) * 1000.0
      @budget_tracker&.charge!(elapsed_ms)
    end

    def serialize_json_payload(value, label:)
      self.class.serialize_json_payload(value, label:)
    end
  end
end
