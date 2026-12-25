# frozen_string_literal: true

RSpec.describe "DSelect system spec page object" do
  # Page objects load only with system specs, so this reads the public methods from source.
  let(:public_methods) do
    source = File.read(Rails.root.join("spec/system/page_objects/components/ui_kit/d_select.rb"))
    source.split(/^\s+private$/).first.scan(/^\s+def (\w+[?!]?)/).flatten
  end

  # `expect(x).not_to have_foo` waits the whole Capybara wait for `has_foo?` to turn false,
  # while `to have_no_foo` returns as soon as it does. Each waiting check therefore needs a
  # `has_no_` twin, so a spec never has to negate one.
  it "pairs every has_ check with a has_no_ twin" do
    checks = public_methods.grep(/\Ahas_.*\?\z/)
    positives = checks.reject { |name| name.start_with?("has_no_") }

    missing = positives.reject { |name| checks.include?(name.sub(/\Ahas_/, "has_no_")) }

    expect(missing).to eq([])
  end

  it "pairs the waiting state checks with their opposites" do
    expect(public_methods).to include(
      "open?",
      "closed?",
      "disabled?",
      "enabled?",
      "multiple?",
      "single?",
    )
  end
end
