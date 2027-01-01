# frozen_string_literal: true

describe "Warm system runtime isolation" do
  context "when running consecutive examples", order: :defined do
    it "sets __discourseSystemTestFastDraftAutosave in the first example" do
      visit "/about"
      page.execute_script("globalThis.__discourseSystemTestFastDraftAutosave = true")
      expect(page.evaluate_script("globalThis.__discourseSystemTestFastDraftAutosave")).to eq(true)
    end

    it "clears __discourseSystemTestFastDraftAutosave before the next example" do
      visit "/about"
      expect(page.evaluate_script("globalThis.__discourseSystemTestFastDraftAutosave")).to be_nil
    end
  end

  it "falls back to a full reload after execute_script mutates a browser global" do
    visit "/about"
    page.execute_script("URL.createObjectURL = () => 'mocked-object-url'")
    expect(page.evaluate_script("URL.createObjectURL(new Blob())")).to eq("mocked-object-url")

    visit "/about"
    expect(page.evaluate_script("URL.createObjectURL(new Blob())")).to start_with("blob:")
  end
end
