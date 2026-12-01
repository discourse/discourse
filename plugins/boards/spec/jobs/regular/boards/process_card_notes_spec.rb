# frozen_string_literal: true

RSpec.describe Jobs::Boards::ProcessCardNotes do
  subject(:execute) { described_class.new.execute(card_id: card.id) }

  fab!(:card) { Fabricate(:boards_card, notes: "https://example.com/article") }

  let(:onebox_html) { "<aside class=\"onebox\">Article preview</aside>" }

  before { enable_current_plugin }

  it "replaces onebox links with their previews without changing the card timestamp" do
    Oneboxer.stubs(:onebox).returns(onebox_html)

    expect { execute }.not_to change { card.reload.updated_at }
    expect(card.cooked_notes).to include("Article preview")
  end

  it "resolves oneboxes as an anonymous user" do
    Oneboxer
      .expects(:onebox)
      .with("https://example.com/article", has_entry(user_id: nil))
      .returns(onebox_html)

    execute
  end

  context "when the notes are edited while oneboxes are fetched" do
    it "keeps the newer notes" do
      Oneboxer
        .stubs(:onebox)
        .with do
          card.update!(notes: "Newer notes")
          true
        end
        .returns(onebox_html)

      execute

      expect(card.reload.cooked_notes).to eq("<p>Newer notes</p>")
    end
  end

  context "when the board is archived" do
    before { card.board.update!(archived: true) }

    it "leaves the notes untouched" do
      Oneboxer.expects(:onebox).never

      expect { execute }.not_to change { card.reload.cooked_notes }
    end
  end

  context "when the card has no notes" do
    before { card.update!(notes: nil) }

    it "does nothing" do
      Oneboxer.expects(:onebox).never

      execute
    end
  end
end
