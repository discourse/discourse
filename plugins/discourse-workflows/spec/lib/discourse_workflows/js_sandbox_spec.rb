# frozen_string_literal: true

RSpec.describe DiscourseWorkflows::JsSandbox do
  subject(:sandbox) do
    described_class
      .new(workflow_context, user: user, vars: vars)
      .tap { |instance| owned_sandboxes << instance }
  end

  fab!(:user)

  let(:workflow_context) { { "$trigger" => { "topic_id" => 42 } } }
  let(:vars) { { "API_URL" => "https://example.com" } }
  let(:owned_sandboxes) { [] }

  after { owned_sandboxes.each(&:dispose) }

  describe "fuel" do
    it "raises when JS execution runs out of fuel" do
      expect { sandbox.eval("while(true) {}") }.to raise_error(
        DiscourseWorkflows::JsSandbox::BudgetExceededError,
        /all fuel consumed by JavaScript/,
      )
    end
  end

  describe "memory limit" do
    it "raises when JS allocates too much memory" do
      # a generous fuel budget keeps the memory cap as the only limit that can fire
      stub_const(DiscourseWorkflows::JsSandbox, :FUEL, 125_000_000_000) do
        expect { sandbox.eval(<<~JS) }.to raise_error(DiscourseWorkflows::JsSandbox::SandboxError)
          var a = [];
          while(true) { a.push(new Array(100000).fill(1.5)); }
        JS
      end
    end
  end

  describe "termination" do
    it "keeps raising the original error once the sandbox is disposed" do
      deep_json = "JSON.parse('['.repeat(100000) + ']'.repeat(100000))"

      [deep_json, "1 + 1"].each do |code|
        expect { sandbox.eval(code) }.to raise_error(
          described_class::SandboxTerminatedError,
          /sandbox stopped: RangeError: Maximum call stack size exceeded/,
        )
      end
    end

    it "stays usable after an ordinary JavaScript error" do
      expect { sandbox.eval("(function f() { f(); })()") }.to raise_error(
        an_instance_of(described_class::SandboxError),
      )
      expect(sandbox.eval("1 + 1")).to eq(2)
    end
  end

  describe "site setting filtering" do
    it "returns [FILTERED] for secret settings" do
      SiteSetting.secret_settings << :some_secret_key
      result = sandbox.eval("$site_settings.some_secret_key")
      expect(result).to eq("[FILTERED]")
    ensure
      SiteSetting.secret_settings.delete(:some_secret_key)
    end

    it "returns [FILTERED] for hidden settings" do
      SiteSetting.stubs(:hidden_settings).returns(Set.new([:some_hidden_key]))
      result = sandbox.eval("$site_settings.some_hidden_key")
      expect(result).to eq("[FILTERED]")
    end

    it "returns the value for normal settings" do
      SiteSetting.title = "Test Forum"
      expect(sandbox.eval("$site_settings.title")).to eq("Test Forum")
    end
  end

  describe "$helpers.absoluteUrl" do
    it "prefixes a root-relative path with the site's base URL" do
      result = sandbox.eval('$helpers.absoluteUrl("/t/some-slug/123/4")')
      expect(result).to eq("#{Discourse.base_url}/t/some-slug/123/4")
    end

    it "returns an already-absolute URL unchanged" do
      result = sandbox.eval('$helpers.absoluteUrl("https://example.com/foo")')
      expect(result).to eq("https://example.com/foo")
    end
  end

  describe "private node names" do
    it "returns empty object for underscore-prefixed node names" do
      context = { "_internal" => [{ "json" => { "secret" => "data" } }] }
      private_sandbox = described_class.new(context, vars: {})

      result = private_sandbox.eval("$('_internal').item")
      expect(result).to eq({ "json" => {} })
    ensure
      private_sandbox&.dispose
    end

    it "returns node data for normal names" do
      context = { "My Node" => [{ "json" => { "value" => 123 } }] }
      named_sandbox = described_class.new(context, vars: {})

      result = named_sandbox.eval("$('My Node').first()")
      expect(result).to eq({ "json" => { "value" => 123 } })
    ensure
      named_sandbox&.dispose
    end
  end

  describe "host function call limits" do
    let(:workflow_context) { { "My Node" => [{ "json" => { "value" => 123 } }] } }

    def count_calls(call)
      sandbox.eval(<<~JS)
        var calls = 0;
        try { while (true) { #{call}; calls++; } } catch (e) { [calls, e.message] }
      JS
    end

    it "lets a script call each host function up to MAX_CALLS times in one eval" do
      expect(count_calls("$('My Node').first()")).to eq(
        [described_class::MAX_CALLS, "__getNodeItems was called more than 500 times"],
      )
      expect(count_calls("$helpers.absoluteUrl('/t/1')").first).to eq(described_class::MAX_CALLS)
    end

    it "terminates a script that keeps calling past the limit" do
      expect {
        sandbox.eval("while (true) { try { $('My Node').first() } catch (e) {} }")
      }.to raise_error(described_class::BudgetExceededError, /more than 500 times/)
    end
  end

  describe "current user exposure" do
    it "only exposes schema-declared fields" do
      result = sandbox.eval("JSON.stringify(Object.keys($current_user).sort())")
      keys = JSON.parse(result)
      expect(keys).to contain_exactly("id", "username")
    end

    it "populates user fields correctly" do
      expect(sandbox.eval("$current_user.id")).to eq(user.id)
      expect(sandbox.eval("$current_user.username")).to eq(user.username)
    end

    it "returns empty object when no user is provided" do
      no_user_sandbox = described_class.new(workflow_context, vars: vars)
      expect(no_user_sandbox.eval("JSON.stringify($current_user)")).to eq("{}")
    ensure
      no_user_sandbox&.dispose
    end
  end

  describe "$execution exposure" do
    it "exposes execution variables from workflow context" do
      context = { "__execution" => { "id" => 42, "workflow_name" => "My Workflow" } }
      exec_sandbox = described_class.new(context, vars: {})

      expect(exec_sandbox.eval("$execution.id")).to eq(42)
      expect(exec_sandbox.eval("$execution.workflow_name")).to eq("My Workflow")
    ensure
      exec_sandbox&.dispose
    end

    it "defaults to empty object when no execution context" do
      expect(sandbox.eval("JSON.stringify($execution)")).to eq("{}")
    end
  end

  describe "console capture" do
    it "captures log messages when enabled" do
      capturing_sandbox =
        described_class.new(workflow_context, user: user, vars: vars, capture_logs: true)

      capturing_sandbox.eval('console.log("hello")')
      capturing_sandbox.eval('console.warn("careful")')
      capturing_sandbox.eval('console.error("boom")')

      entries = capturing_sandbox.log.as_json
      expect(entries.map { |e| e["message"] }).to eq(%w[hello careful boom])
      expect(entries.map { |e| e["level"] }).to eq(%w[info warn error])
    ensure
      capturing_sandbox&.dispose
    end
  end

  describe "workflow budget" do
    it "adds up the fuel of every evaluation in the run" do
      loop_js = "(() => { let n = 0; for (let i = 0; i < 100000; i++) { n += i; } return n; })()"
      budget_state = {}
      fuel_used = -> { budget_state[DiscourseWorkflows::SandboxBudget::FUEL_KEY] }
      first_sandbox, second_sandbox =
        Array.new(2) do
          described_class.new(
            workflow_context,
            user:,
            vars:,
            budget_tracker: DiscourseWorkflows::SandboxBudget.new(budget_state, fuel: 150_000_000),
          )
        end
      owned_sandboxes.push(first_sandbox, second_sandbox)
      setup_fuel = fuel_used.call

      first_sandbox.eval(loop_js)
      second_sandbox.eval(loop_js)

      loop_fuel = owned_sandboxes.sum { |instance| instance.js_context.fuel_consumed }
      expect(fuel_used.call).to eq(setup_fuel + loop_fuel)
      expect { first_sandbox.eval(loop_js) }.to raise_error(
        described_class::BudgetExceededError,
        /did more work than allowed/,
      )
    end
  end

  describe "embedded JSON payloads" do
    it "declares a payload close to MAX_INJECTED_JSON_BYTES within the fuel budget" do
      items =
        Array.new(32_000) { |id| { "json" => { "id" => id, "title" => "Title #{id} " * 10 } } }
      expect(items.to_json.bytesize).to be > 4.5.megabytes

      sandbox.declare_json("__items", items)

      expect(sandbox.eval("__items.length")).to eq(32_000)
    end

    it "rejects payloads larger than MAX_INJECTED_JSON_BYTES" do
      oversized_payload = { "data" => "x" * described_class::MAX_INJECTED_JSON_BYTES }

      expect { sandbox.declare_json("__huge", oversized_payload) }.to raise_error(
        described_class::PayloadTooLargeError,
        /__huge/,
      )
    end

    context "when an attached function returns a payload that is too large" do
      before do
        sandbox.attach(
          "__huge",
          -> do
            described_class.serialize_json_payload(
              "x" * described_class::MAX_INJECTED_JSON_BYTES,
              label: "huge",
            )
          end,
        )
      end

      it "raises the payload error when the script doesn't catch it" do
        expect { sandbox.eval("__huge()") }.to raise_error(
          described_class::PayloadTooLargeError,
          /huge/,
        )
      end

      it "lets the script catch the payload error" do
        expect(sandbox.eval("try { __huge() } catch (e) { 'caught' }")).to eq("caught")
      end

      it "reports a later script error rather than a caught payload error" do
        expect {
          sandbox.eval("try { __huge() } catch (e) {}; throw new Error('later')")
        }.to raise_error(described_class::SandboxError, /Error: later/)
      end
    end
  end
end
