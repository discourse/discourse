# frozen_string_literal: true

require "rails_helper"

RSpec.describe DiscourseAi::Agents::ToolRunner do
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:bot_user) { Fabricate(:user, admin: true, refresh_auto_groups: true) }
  fab!(:tool) do
    AiTool.create!(
      name: "test_tool",
      tool_name: "test_tool",
      description: "a test tool",
      script: "function invoke(params) { return { result: 'ok' }; }",
      summary: "test",
      created_by: user,
    )
  end
  fab!(:llm_model)
  fab!(:ai_secret)
  let(:llm) { DiscourseAi::Completions::Llm.proxy(llm_model.id) }

  before { enable_current_plugin }

  describe "#invoke" do
    it "can execute a simple script" do
      runner = described_class.new(parameters: {}, llm: llm, bot_user: bot_user, tool: tool)
      result = runner.invoke
      expect(result).to eq({ "result" => "ok" })
    end

    it "combines multiple LLM text blocks before returning them to scripts" do
      tool.update!(script: <<~JS)
          function invoke() {
            return { result: llm.generate("Generate a greeting") };
          }
        JS
      result = nil
      DiscourseAi::Completions::Llm.with_prepared_responses([["hello ", "world"]]) do
        runner = described_class.new(parameters: {}, llm: llm, bot_user: bot_user, tool: tool)
        result = runner.invoke
      end

      expect(result["result"]).to eq("hello world")
    end

    it "accepts console calls" do
      tool.update!(script: "function invoke() { console.log('hi'); return 1; }")
      runner = described_class.new(parameters: {}, llm: llm, bot_user: bot_user, tool: tool)
      expect(runner.invoke).to eq(1)
    end

    it "lets a script reuse the names of the framework's private helpers" do
      tool.update!(script: <<~JS)
        const toBytes = (value) => "mine: " + value;
        function fromBytes(value) { return value; }
        function invoke() { return [toBytes("a"), crypto.sha256Bytes(crypto.randomBytes(4)).length]; }
      JS
      runner = described_class.new(parameters: {}, llm: llm, bot_user: bot_user, tool: tool)
      expect(runner.invoke).to eq(["mine: a", 32])
    end

    it "exposes discourse.baseUrl" do
      tool.update!(script: "function invoke() { return { baseUrl: discourse.baseUrl }; }")
      runner = described_class.new(parameters: {}, llm: llm, bot_user: bot_user, tool: tool)
      result = runner.invoke
      expect(result["baseUrl"]).to eq(Discourse.base_url)
    end

    it "allows scripts to resolve configured secret aliases" do
      tool.update!(
        secret_contracts: [{ alias: "external_api_key" }],
        script: "function invoke() { return { key: secrets.get('external_api_key') }; }",
      )
      AiToolSecretBinding.create!(
        ai_tool: tool,
        alias: "external_api_key",
        ai_secret_id: ai_secret.id,
      )

      runner = described_class.new(parameters: {}, llm: llm, bot_user: bot_user, tool: tool)
      result = runner.invoke

      expect(result["key"]).to eq(ai_secret.secret)
    end

    it "raises when secret alias is not bound" do
      tool.update!(
        secret_contracts: [{ alias: "external_api_key" }],
        script: "function invoke() { return secrets.get('external_api_key'); }",
      )

      runner = described_class.new(parameters: {}, llm: llm, bot_user: bot_user, tool: tool)

      expect { runner.invoke }.to raise_error(
        Discourse::InvalidParameters,
        /Missing required credential bindings/,
      )
    end

    it "resolves secrets from in-flight secret_bindings override" do
      tool.update!(
        secret_contracts: [{ alias: "external_api_key" }],
        script: "function invoke() { return { key: secrets.get('external_api_key') }; }",
      )

      bindings = [{ "alias" => "external_api_key", "ai_secret_id" => ai_secret.id }]

      runner =
        described_class.new(
          parameters: {
          },
          llm: llm,
          bot_user: bot_user,
          tool: tool,
          secret_bindings: bindings,
        )
      result = runner.invoke

      expect(result["key"]).to eq(ai_secret.secret)
    end
  end

  describe "#eval_with_timeout" do
    it "raises script, syntax and host function errors" do
      runner = described_class.new(parameters: {}, llm: llm, bot_user: bot_user, tool: tool)

      expect { runner.eval_with_timeout('throw new Error("script failed")') }.to raise_error(
        QuickRacer::RuntimeError,
        /script failed/,
      )
      expect { runner.eval_with_timeout("function {") }.to raise_error(QuickRacer::ParseError)
      expect { runner.eval_with_timeout("secrets.get('missing')") }.to raise_error(
        QuickRacer::ScriptError,
      )
      expect(
        runner.eval_with_timeout("try { secrets.get('missing') } catch (e) { e.message }"),
      ).to include("missing")
      expect {
        runner.eval_with_timeout(
          "try { secrets.get('missing') } catch (e) {}; throw new Error('script failed')",
        )
      }.to raise_error(QuickRacer::RuntimeError, /script failed/)
      expect(runner.eval_with_timeout("1 + 1")).to eq(2)
    end

    it "raises a host function error that reaches the top of the script" do
      runner = described_class.new(parameters: {}, llm: llm, bot_user: bot_user, tool: tool)
      error = StandardError.new("")
      runner.js_context.attach("explode", ->(*) { raise error })

      expect { runner.eval_with_timeout("explode()") }.to raise_error(error)
    end

    it "hides the message of an unexpected host function error from the script" do
      runner = described_class.new(parameters: {}, llm: llm, bot_user: bot_user, tool: tool)
      runner.js_context.attach("explode", ->(*) { raise "secret detail" })

      expect(runner.eval_with_timeout("try { explode() } catch (e) { e.message }")).to eq(
        "host function failed",
      )
    end

    it "limits how often a script can call each host function" do
      runner = described_class.new(parameters: {}, llm: llm, bot_user: bot_user, tool: tool)
      count_calls = ->(call) { runner.eval_with_timeout(<<~JS) }
          (() => {
            let calls = 0;
            try { while (true) { #{call}; calls++; } } catch (e) { return [calls, e.message]; }
          })()
        JS

      expect(count_calls.call("crypto.sha256('x')")).to eq(
        [500, "_crypto_sha256_hex was called more than 500 times"],
      )
      expect(count_calls.call("upload.getUrl('upload://missing')").first).to eq(500)
      expect(count_calls.call("_discourse_set_custom_field('bogus', 1, 'k', 'v')").first).to eq(200)
      expect(count_calls.call("index.getFile('missing')").first).to eq(50)
    end

    it "terminates runaway scripts when they run out of fuel and starts a new context" do
      tool.update!(script: "function invoke() { while (true) {} }")
      runner = described_class.new(parameters: {}, llm: llm, bot_user: bot_user, tool: tool)

      stub_const(described_class, :FUEL, 100_000_000) do
        expect(runner.invoke).to eq(error: "all fuel consumed by JavaScript")
      end
      expect(runner.eval_with_timeout("1 + 1")).to eq(2)
    end

    it "excludes time spent in attached functions from the script timeout" do
      runner =
        described_class.new(parameters: {}, llm: llm, bot_user: bot_user, tool: tool, timeout: 10)
      expect(runner.eval_with_timeout("sleep(50); 42")).to eq(42)
    end

    it "caps the total sleep time of a run" do
      runner = described_class.new(parameters: {}, llm: llm, bot_user: bot_user, tool: tool)

      stub_const(described_class, :MAX_TOTAL_SLEEP_MS, 30) do
        expect(runner.eval_with_timeout(<<~JS)).to eq("Total sleep time cannot exceed 30ms per run")
            sleep(20);
            sleep(10);
            try { sleep(1); } catch (e) { e.message }
          JS
      end
    end

    it "stops a script that keeps catching errors from attached functions once the timeout passes" do
      runner =
        described_class.new(parameters: {}, llm: llm, bot_user: bot_user, tool: tool, timeout: 10)

      expect { runner.eval_with_timeout(<<~JS) }.to raise_error(
          while (true) {
            try { secrets.get('missing') } catch (e) {}
            for (let i = 0; i < 20000; i++) {}
          }
        JS
        QuickRacer::ScriptTerminatedError,
        /timeout/,
      )
    end
  end

  describe "#details" do
    it "returns an empty string once the context is disposed" do
      runner = described_class.new(parameters: {}, llm: llm, bot_user: bot_user, tool: tool)
      runner.invoke
      runner.js_context.dispose
      expect(runner.details).to eq("")
    end
  end

  describe "#has_custom_system_message?" do
    it "returns false when script does not define customSystemMessage" do
      runner = described_class.new(parameters: {}, llm: llm, bot_user: bot_user, tool: tool)
      expect(runner.has_custom_system_message?).to eq(false)
    end
  end

  describe "#custom_system_message" do
    it "returns the string from customSystemMessage()" do
      tool.update!(script: <<~JS)
          function invoke(params) { return {}; }
          function customSystemMessage() { return "You are a coding assistant"; }
        JS
      runner = described_class.new(parameters: {}, llm: llm, bot_user: bot_user, tool: tool)
      expect(runner.has_custom_system_message?).to eq(true)
      expect(runner.custom_system_message).to eq("You are a coding assistant")
    end

    it "returns nil when customSystemMessage returns null" do
      tool.update!(script: <<~JS)
          function invoke(params) { return {}; }
          function customSystemMessage() { return null; }
        JS
      runner = described_class.new(parameters: {}, llm: llm, bot_user: bot_user, tool: tool)
      expect(runner.custom_system_message).to be_nil
    end

    it "returns nil when script errors" do
      tool.update!(script: <<~JS)
          function invoke(params) { return {}; }
          function customSystemMessage() { throw new Error("oops"); }
        JS
      runner = described_class.new(parameters: {}, llm: llm, bot_user: bot_user, tool: tool)
      expect(runner.custom_system_message).to be_nil
    end
  end
end
