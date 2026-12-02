# frozen_string_literal: true

RSpec.describe Jobs::Boards::CookCardNotes do
  fab!(:card) { Fabricate(:boards_card, notes: "Some **bold** notes") }
  fab!(:card_without_notes, :boards_card)

  before { enable_current_plugin }

  it "cooks notes for cards that have never been cooked" do
    card.update_columns(cooked_notes: nil)

    expect_not_enqueued_with(job: Jobs::Boards::ProcessCardNotes, args: { card_id: card.id }) do
      described_class.new.execute_onceoff({})
    end

    expect(card.reload.cooked_notes).to eq("<p>Some <strong>bold</strong> notes</p>")
    expect(card_without_notes.reload.cooked_notes).to be_nil
  end

  it "keeps notes that were edited while the backfill was running" do
    card.update_columns(cooked_notes: nil)
    PrettyText
      .stubs(:cook)
      .with do
        Boards::Card.where(id: card.id).update_all(notes: "Edited", cooked_notes: "<p>Edited</p>")
        true
      end
      .returns("<p>Stale</p>")

    expect_not_enqueued_with(job: Jobs::Boards::ProcessCardNotes, args: { card_id: card.id }) do
      described_class.new.execute_onceoff({})
    end

    expect(card.reload.cooked_notes).to eq("<p>Edited</p>")
  end

  it "does not change when cards were last updated" do
    card.update_columns(cooked_notes: nil, updated_at: 1.day.ago)

    expect { described_class.new.execute_onceoff({}) }.not_to change { card.reload.updated_at }
  end
end
