# frozen_string_literal: true

describe "Warm system runtime isolation" do
  context "when running consecutive examples", order: :defined do
    first_shell_id = nil

    it "sets __discourseSystemTestFastDraftAutosave in the first example" do
      visit "/about"
      expect(page).to have_css("#main.ember-application")
      first_shell_id = page.evaluate_script("window.__discourseWarmRuntime?.shellId")
      page.execute_script("globalThis.__discourseSystemTestFastDraftAutosave = true")
      expect(page.evaluate_script("globalThis.__discourseSystemTestFastDraftAutosave")).to eq(true)
    end

    it "clears __discourseSystemTestFastDraftAutosave on the same warm shell" do
      visit "/about"
      expect(page).to have_css("#main.ember-application")
      if WarmSystemRuntime.enabled?
        expect(first_shell_id).to be_present
        expect(page.evaluate_script("window.__discourseWarmRuntime?.shellId")).to eq(first_shell_id)
      end
      expect(page.evaluate_script("globalThis.__discourseSystemTestFastDraftAutosave")).to be_nil
    end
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
end
