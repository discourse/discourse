# frozen_string_literal: true

RSpec.describe DiscourseSuggestedEdits::ChangeApplier do
  def change(start_offset:, before_text: "", after_text: "new")
    SuggestedEditChange.new(position: 0, start_offset:, before_text:, after_text:)
  end

  it "appends at the end of the raw but refuses offsets beyond it" do
    expect(described_class.call(raw: "text ", changes: [change(start_offset: 5)])).to eq("text new")

    expect {
      described_class.call(raw: "text ", changes: [change(start_offset: 6)])
    }.to raise_error(described_class::MismatchError)
  end
end
