# frozen_string_literal: true

describe "Warm system runtime isolation" do
  fab!(:user)

  it "clears __discourseSystemTestFastDraftAutosave on the same warm shell" do
    visit "/about"
    expect(page).to have_css("#main.ember-application")
    first_shell_id = page.evaluate_script("window.__discourseWarmRuntime?.shellId")
    page.execute_script("globalThis.__discourseSystemTestFastDraftAutosave = true")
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
      expect(WarmSystemRuntime.try_warm_teardown(page, RSpec.current_example)).to eq(true)
      SiteSetting.default_locale = "fr"

      allow(WarmSystemRuntime).to receive(:eval_async).and_call_original

      visit "/about"
      expect(page).to have_css("#main.ember-application")
      expect(WarmSystemRuntime).not_to have_received(:eval_async).with(
        anything,
        a_string_including("warmVisit"),
      )
      expect(page.evaluate_script("window.__discourseWarmRuntime?.shellId")).not_to eq(
        first_shell_id,
      )
    end
  end
end
