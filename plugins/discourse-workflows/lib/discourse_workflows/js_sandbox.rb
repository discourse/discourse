# frozen_string_literal: true

module DiscourseWorkflows
  class JsSandbox
    FUEL = 2_500_000_000
    MAX_INJECTED_JSON_BYTES = 5.megabytes
    MAX_MEMORY_BYTES = 64.megabytes
    MAX_CALLS = 500

    attr_reader :js_context, :log

    class BudgetExceededError < StandardError
    end

    class SandboxError < StandardError
    end

    # The sandbox can't run any more JavaScript.
    class SandboxTerminatedError < SandboxError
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
      run_js { @js_context.eval(code) }
    end

    def rebind_code_item(item, item_index: 0)
      call_js("__rebindCodeItem", json_value(item, label: "$input.item"), item_index)
    end

    def rebind_expression_item(item, item_index: 0)
      call_js("__rebindExpressionItem", json_value(item, label: "$input.item"), item_index)
    end

    def declare_json(name, value)
      call_js("__declareGlobal", name, json_value(value, label: name))
    end

    def attach(name, callable, max_calls: MAX_CALLS)
      @js_context.attach(name, callable, max_calls:)
    end

    def self.serialize_json_payload(value, label:)
      payload = value.to_json

      return payload if payload.bytesize <= MAX_INJECTED_JSON_BYTES

      raise PayloadTooLargeError,
            "Sandbox payload '#{label}' exceeds #{MAX_INJECTED_JSON_BYTES} bytes"
    end

    def disposed?
      @js_context.nil? || @js_context.disposed?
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

    def call_js(function_name, *args)
      run_js { @js_context.call(function_name, *args) }
    end

    def run_js(&block)
      raise @termination_error if @termination_error

      guarded(&block)
    rescue BudgetExceededError, SandboxTerminatedError => e
      @termination_error ||= e if disposed?
      raise
    end

    def guarded
      started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      yield
    rescue QuickRacer::ScriptTerminatedError => e
      raise BudgetExceededError, e.message
    rescue QuickRacer::Error => e
      message = e.try(:js_message) || e.message
      raise SandboxTerminatedError, "JavaScript sandbox stopped: #{message}" if disposed?
      raise SandboxError, "Sandbox execution failed: #{message}"
    rescue SandboxError, PayloadTooLargeError
      raise
    rescue StandardError => e
      raise SandboxError, "Sandbox execution failed: #{e.message}"
    ensure
      finish_eval!(started_at)
    end

    def create_js_context
      QuickRacer::Context.new(fuel: FUEL, max_memory: MAX_MEMORY_BYTES)
    end

    def setup_core_environment!
      attach("__getSiteSetting", method(:fetch_site_setting))
      attach("__getNodeItem", method(:fetch_node_item))
      attach("__getNodeItems", method(:fetch_node_items))
      attach("__getNodeContext", method(:fetch_node_context))
      attach("__getNodeParams", method(:fetch_node_params))
      attach("__isNodeExecuted", method(:node_executed?))
      attach("__absoluteUrl", method(:absolute_url))

      eval(<<~JS)
        (function(global) {
          var defineProperty = Object.defineProperty;
          var getOwnPropertyDescriptor = Object.getOwnPropertyDescriptor;

          function hostFunction(name, fn) {
            defineProperty(global, name, { value: fn });
          }

          // Behaves like a global `var`, so inherited setters such as `__proto__` never run.
          hostFunction("__declareGlobal", function(name, value) {
            if (getOwnPropertyDescriptor(global, name)) {
              global[name] = value;
            } else {
              defineProperty(global, name, { value: value, writable: true, enumerable: true });
            }
          });

          hostFunction("__rebindCodeItem", function(item, itemIndex) {
            $input.item = item;
            __itemIndex = itemIndex;
          });

          hostFunction("__rebindExpressionItem", function(item, itemIndex) {
            $input.item = item;
            __data["__inputItem"] = $input.item;
            __data["$json"] = $input.item.json;
            __data["$itemIndex"] = itemIndex;
          });
        })(globalThis);
      JS

      execution = @workflow_context.fetch("__execution") { {} }
      declare_json("__vars", @vars)
      declare_json("__workflow_vars", @workflow_vars)
      declare_json("__executionData", execution)
      declare_json("__currentUser", build_current_user)

      eval(<<~JS)
        Object.defineProperty(this, '$vars', {
          value: Object.freeze(__vars)
        });
        Object.defineProperty(this, '$workflow_vars', {
          value: Object.freeze(__workflow_vars)
        });
        Object.defineProperty(this, '$execution', {
          value: Object.freeze(__executionData)
        });
        Object.defineProperty(this, '$current_user', {
          value: Object.freeze(__currentUser)
        });
        Object.defineProperty(this, '$site_settings', {
          value: new Proxy({}, {
            get: function(target, prop) {
              if (prop in target) return target[prop];
              target[prop] = __getSiteSetting(prop);
              return target[prop];
            },
            set: function() { return false; }
          })
        });
        function __WorkflowNodeOutput(name) {
          this.name = name;
        }

        function __workflowItemIndex() {
          return typeof __itemIndex === "undefined" ? 0 : __itemIndex;
        }

        Object.defineProperty(__WorkflowNodeOutput.prototype, 'item', {
          get: function() {
            return JSON.parse(__getNodeItem(this.name, __workflowItemIndex()));
          },
          configurable: true
        });

        Object.defineProperty(__WorkflowNodeOutput.prototype, 'context', {
          get: function() {
            return JSON.parse(__getNodeContext(this.name));
          },
          configurable: true
        });

        Object.defineProperty(__WorkflowNodeOutput.prototype, 'params', {
          get: function() {
            return JSON.parse(__getNodeParams(this.name));
          },
          configurable: true
        });

        Object.defineProperty(__WorkflowNodeOutput.prototype, 'isExecuted', {
          get: function() {
            return __isNodeExecuted(this.name);
          },
          configurable: true
        });

        __WorkflowNodeOutput.prototype.itemMatching = function(itemIndex) {
          if (itemIndex === undefined) {
            throw new Error("Missing item index for .itemMatching()");
          }
          return JSON.parse(__getNodeItem(this.name, itemIndex));
        };

        __WorkflowNodeOutput.prototype.pairedItem = function(itemIndex) {
          return JSON.parse(
            __getNodeItem(
              this.name,
              itemIndex === undefined ? __workflowItemIndex() : itemIndex
            )
          );
        };

        __WorkflowNodeOutput.prototype.all = function(branchIndex, runIndex) {
          return JSON.parse(__getNodeItems(this.name, branchIndex, runIndex));
        };

        __WorkflowNodeOutput.prototype.first = function(branchIndex, runIndex) {
          var items = this.all(branchIndex, runIndex);
          return items[0] || { json: {} };
        };

        __WorkflowNodeOutput.prototype.last = function(branchIndex, runIndex) {
          var items = this.all(branchIndex, runIndex);
          return items[items.length - 1] || { json: {} };
        };

        Object.defineProperty(this, '$', {
          value: function(name) {
            return new __WorkflowNodeOutput(name);
          },
          configurable: true,
          writable: false
        });

        Object.defineProperty(this, '$helpers', {
          value: Object.freeze({
            absoluteUrl: function(path) { return __absoluteUrl(path); }
          })
        });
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
      capture = proc { |level, *args| @log.public_send(level, args.map(&:to_s).join(" ")) }
      attach("__captureLog", proc { |*args| capture.call(:info, *args) })
      attach("__captureWarn", proc { |*args| capture.call(:warn, *args) })
      attach("__captureError", proc { |*args| capture.call(:error, *args) })

      eval(<<~JS)
        Object.defineProperty(this, 'console', {
          value: Object.freeze({
            log: function() { __captureLog(...arguments); },
            info: function() { __captureLog(...arguments); },
            warn: function() { __captureWarn(...arguments); },
            error: function() { __captureError(...arguments); }
          })
        });
      JS
    end

    def finish_eval!(started_at)
      return unless started_at && @budget_tracker

      @budget_tracker.charge!(
        fuel: @js_context&.fuel_consumed.to_i,
        elapsed_ms: elapsed_ms(started_at),
      )
    end

    def elapsed_ms(started_at)
      (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at) * 1000.0
    end

    def serialize_json_payload(value, label:)
      self.class.serialize_json_payload(value, label:)
    end

    def json_value(value, label:)
      json = value.as_json
      serialize_json_payload(json, label:)
      json
    end
  end
end
