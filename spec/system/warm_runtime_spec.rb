# frozen_string_literal: true

describe "Warm system runtime isolation" do
  fab!(:user)

  it "clears __discourseSystemTestFastDraftAutosave on the same warm shell" do
    visit "/about"
    expect(page).to have_css("#main.ember-application")
    first_shell_id = page.evaluate_script("window.__discourseWarmRuntime?.shellId")
    WarmSystemRuntime.with_safe_script do
      page.execute_script("globalThis.__discourseSystemTestFastDraftAutosave = true")
    end
    expect(page.evaluate_script("globalThis.__discourseSystemTestFastDraftAutosave")).to eq(true)

    if WarmSystemRuntime.enabled? && SystemDrivers.reuse_page?(RSpec.current_example)
      expect(WarmSystemRuntime.try_warm_teardown(page, RSpec.current_example)).to eq(true)
      visit "/about"
      expect(page).to have_css("#main.ember-application")
      expect(first_shell_id).to be_present
      expect(page.evaluate_script("window.__discourseWarmRuntime?.shellId")).to eq(first_shell_id)
    else
      Capybara.reset_session!
      visit "/about"
      expect(page).to have_css("#main.ember-application")
    end

    expect(page.evaluate_script("globalThis.__discourseSystemTestFastDraftAutosave")).to be_nil
  end

  it "falls back to a full reload after execute_script mutates a browser global" do
    visit "/about"
    expect(page).to have_css("#main.ember-application")
    page.execute_script("URL.createObjectURL = () => 'mocked-object-url'")
    expect(page.evaluate_script("URL.createObjectURL(new Blob())")).to eq("mocked-object-url")

    visit "/about"
    expect(page).to have_css("#main.ember-application")
    expect(page.evaluate_script("URL.createObjectURL(new Blob())")).to start_with("blob:")
  end

  it "prevents parking after execute_script deletes URL.parse" do
    visit "/about"
    expect(page).to have_css("#main.ember-application")
    page.execute_script("delete URL.parse")
    expect(page.evaluate_script("typeof URL.parse")).to eq("undefined")

    if WarmSystemRuntime.enabled? && SystemDrivers.reuse_page?(RSpec.current_example)
      allow(TestTelemetry).to receive(:value).and_call_original
      expect(WarmSystemRuntime.try_warm_teardown(page, RSpec.current_example)).to eq(false)
      expect(TestTelemetry).to have_received(:value).with(
        :warm_fallback_reason,
        "execute_script_used",
      )
    end

    Capybara.reset_session!
    visit "/about"
    expect(page).to have_css("#main.ember-application")
    expect(page.evaluate_script("typeof URL.parse")).to eq("function")
  end

  it "rejects parking via integrity check when URL.parse is deleted" do
    visit "/about"
    expect(page).to have_css("#main.ember-application")
    WarmSystemRuntime.with_safe_script { page.execute_script("delete URL.parse") }
    expect(page.evaluate_script("typeof URL.parse")).to eq("undefined")

    if WarmSystemRuntime.enabled? && SystemDrivers.reuse_page?(RSpec.current_example)
      allow(TestTelemetry).to receive(:value).and_call_original
      expect(WarmSystemRuntime.try_warm_teardown(page, RSpec.current_example)).to eq(false)
      expect(TestTelemetry).to have_received(:value).with(
        :warm_fallback_reason,
        "mutated_global:URL.parse",
      )
    end

    Capybara.reset_session!
    visit "/about"
    expect(page).to have_css("#main.ember-application")
    expect(page.evaluate_script("typeof URL.parse")).to eq("function")
  end

  it "preserves execute_script guard across same document fragment navigation" do
    visit "/about"
    expect(page).to have_css("#main.ember-application")
    page.execute_script("window.__warmFragmentTest = true")

    visit "/about#details"
    expect(page).to have_css("#main.ember-application")

    if WarmSystemRuntime.enabled? && SystemDrivers.reuse_page?(RSpec.current_example)
      allow(TestTelemetry).to receive(:value).and_call_original
      expect(WarmSystemRuntime.try_warm_teardown(page, RSpec.current_example)).to eq(false)
      expect(TestTelemetry).to have_received(:value).with(
        :warm_fallback_reason,
        "execute_script_used",
      )
    end
  end

  it "falls back to a full reload when execute_script runs after sign_in on a parked shell" do
    visit "/about"
    expect(page).to have_css("#main.ember-application")

    if WarmSystemRuntime.enabled? && SystemDrivers.reuse_page?(RSpec.current_example)
      expect(WarmSystemRuntime.try_warm_teardown(page, RSpec.current_example)).to eq(true)
    end

    sign_in(user)
    page.execute_script("URL.createObjectURL = () => 'mocked-after-sign-in'")
    expect(page.evaluate_script("URL.createObjectURL(new Blob())")).to eq("mocked-after-sign-in")

    visit "/about"
    expect(page).to have_css("#main.ember-application")
    expect(page.evaluate_script("URL.createObjectURL(new Blob())")).to start_with("blob:")
  end

  it "skips warm fetch via precheck when default_locale changes on a parked shell" do
    visit "/about"
    expect(page).to have_css("#main.ember-application")
    first_shell_id = page.evaluate_script("window.__discourseWarmRuntime?.shellId")

    if WarmSystemRuntime.enabled? && SystemDrivers.reuse_page?(RSpec.current_example)
      expect(first_shell_id).to be_present
      expect(WarmSystemRuntime.try_warm_teardown(page, RSpec.current_example)).to eq(true)
      SiteSetting.default_locale = "fr"

      allow(WarmSystemRuntime).to receive(:eval_async).and_call_original
      allow(TestTelemetry).to receive(:count).and_call_original

      visit "/about"
      expect(page).to have_css("#main.ember-application")
      expect(WarmSystemRuntime).not_to have_received(:eval_async).with(
        anything,
        a_string_including("warmVisit"),
      )
      expect(TestTelemetry).to have_received(:count).with(:warm_precheck_skips)
      expect(page.evaluate_script("window.__discourseWarmRuntime?.shellId")).not_to eq(
        first_shell_id,
      )
    end
  end

  it "skips softVisit via precheck when default_locale changes before a subsequent visit" do
    visit "/about"
    expect(page).to have_css("#main.ember-application")
    first_shell_id = page.evaluate_script("window.__discourseWarmRuntime?.shellId")

    if WarmSystemRuntime.enabled? && SystemDrivers.reuse_page?(RSpec.current_example)
      expect(first_shell_id).to be_present
      SiteSetting.default_locale = "fr"

      allow(WarmSystemRuntime).to receive(:eval_async).and_call_original
      allow(TestTelemetry).to receive(:count).and_call_original

      visit "/about"
      expect(page).to have_css("#main.ember-application")
      expect(WarmSystemRuntime).not_to have_received(:eval_async).with(
        anything,
        a_string_including("softVisit"),
      )
      expect(TestTelemetry).to have_received(:count).with(:warm_precheck_skips)
      expect(page.evaluate_script("window.__discourseWarmRuntime?.shellId")).not_to eq(
        first_shell_id,
      )
    end
  end

  it "includes enabled JS bearing plugins in runtime_fingerprint" do
    enabled = true
    plugin_a = instance_double(Plugin::Instance, name: "plugin-a", enabled?: true)
    plugin_b = instance_double(Plugin::Instance, name: "plugin-b")
    allow(plugin_b).to receive(:enabled?) { enabled }
    allow(WarmSystemRuntime).to receive(:js_bearing_plugins).and_return([plugin_b, plugin_a])

    before_toggle = WarmSystemRuntime.runtime_fingerprint
    enabled = false
    after_toggle = WarmSystemRuntime.runtime_fingerprint

    expect(before_toggle[0]).to eq(%w[plugin-a plugin-b])
    expect(after_toggle[0]).to eq(%w[plugin-a])
    expect(after_toggle).not_to eq(before_toggle)
  end
end
