# frozen_string_literal: true

RSpec.describe Boards::Card do
  fab!(:admin)
  fab!(:category)
  fab!(:tag)
  fab!(:topic) { Fabricate(:topic, category: category) }

  before { enable_current_plugin }

  fab!(:board) { Boards::Board.create!(name: "Test", slug: "test-card", created_by_id: admin.id) }
  fab!(:column) { board.columns.create!(title: "Col", position: 0) }

  describe "validations" do
    it "is valid as a floater with title and column" do
      card =
        board.cards.build(
          card_type: :floater,
          title: "A task",
          column_id: column.id,
          position: 0,
          created_by_id: admin.id,
        )
      expect(card).to be_valid
    end

    it "is valid as a topic card with topic and column" do
      card =
        board.cards.build(
          card_type: :topic,
          topic_id: topic.id,
          column_id: column.id,
          position: 0,
          created_by_id: admin.id,
        )
      expect(card).to be_valid
    end

    it "requires title for floater cards" do
      card =
        board.cards.build(
          card_type: :floater,
          title: nil,
          column_id: column.id,
          position: 0,
          created_by_id: admin.id,
        )
      expect(card).not_to be_valid
      expect(card.errors[:title]).to include("can't be blank")
    end

    it "requires topic_id for topic cards" do
      card =
        board.cards.build(
          card_type: :topic,
          topic_id: nil,
          column_id: column.id,
          position: 0,
          created_by_id: admin.id,
        )
      expect(card).not_to be_valid
      expect(card.errors[:topic_id]).to include("can't be blank")
    end

    it "normalizes card_type to topic when topic_id is present" do
      card =
        board.cards.build(
          card_type: :floater,
          topic_id: topic.id,
          column_id: column.id,
          position: 0,
          created_by_id: admin.id,
        )
      card.valid?
      expect(card.card_type).to eq("topic")
    end

    it "requires column_id for floater cards" do
      card =
        board.cards.build(
          card_type: :floater,
          title: "Orphan",
          column_id: nil,
          position: 0,
          created_by_id: admin.id,
        )
      expect(card).not_to be_valid
      expect(card.errors[:column_id]).to include("can't be blank")
    end

    it "requires column_id for topic cards" do
      card =
        board.cards.build(
          card_type: :topic,
          topic_id: topic.id,
          column_id: nil,
          position: 0,
          created_by_id: admin.id,
        )
      expect(card).not_to be_valid
      expect(card.errors[:column_id]).to include("can't be blank")
    end

    it "requires position" do
      card =
        board.cards.build(
          card_type: :floater,
          title: "No position",
          column_id: column.id,
          position: nil,
          created_by_id: admin.id,
        )
      expect(card).not_to be_valid
      expect(card.errors[:position]).to include("can't be blank")
    end
  end

  describe "normalize_card_type" do
    it "auto-sets card_type to topic when topic_id is present" do
      card =
        board.cards.build(
          card_type: :floater,
          topic_id: topic.id,
          column_id: column.id,
          position: 0,
          created_by_id: admin.id,
        )
      card.valid?
      expect(card.card_type).to eq("topic")
    end

    it "does not change card_type when topic_id is blank" do
      card =
        board.cards.build(
          card_type: :floater,
          title: "Floater",
          column_id: column.id,
          position: 0,
          created_by_id: admin.id,
        )
      card.valid?
      expect(card.card_type).to eq("floater")
    end
  end

  describe "scopes" do
    it ".with_column returns only cards with a column" do
      in_col =
        board.cards.create!(
          card_type: :floater,
          title: "In column",
          column_id: column.id,
          position: 0,
          created_by_id: admin.id,
        )

      expect(described_class.with_column.pluck(:id)).to eq([in_col.id])
    end

    it ".ordered sorts by position then id" do
      card_b =
        board.cards.create!(
          card_type: :floater,
          title: "B",
          column_id: column.id,
          position: 1,
          created_by_id: admin.id,
        )
      card_a =
        board.cards.create!(
          card_type: :floater,
          title: "A",
          column_id: column.id,
          position: 0,
          created_by_id: admin.id,
        )

      expect(described_class.ordered.pluck(:id)).to eq([card_a.id, card_b.id])
    end
  end

  describe ".topic_visible_to" do
    subject(:visible_cards) { described_class.topic_visible_to(guardian) }

    fab!(:user)
    fab!(:private_category) { Fabricate(:private_category, group: Fabricate(:group)) }
    fab!(:public_card) { Fabricate(:boards_topic_card, board:, column:, topic:) }
    fab!(:private_card) do
      Fabricate(
        :boards_topic_card,
        board:,
        column:,
        topic: Fabricate(:topic, category: private_category),
      )
    end
    fab!(:floater_card) { Fabricate(:boards_card, board:, column:) }
    fab!(:deleted_topic_card) do
      Fabricate(
        :boards_topic_card,
        board:,
        column:,
        topic: Fabricate(:topic, deleted_at: 1.day.ago),
      )
    end
    fab!(:private_message_card) do
      Fabricate(:boards_topic_card, board:, column:, topic: Fabricate(:private_message_topic))
    end
    fab!(:category_definition_card) do
      Fabricate(
        :boards_topic_card,
        board:,
        column:,
        topic: Fabricate(:category_with_definition).topic,
      )
    end

    context "when the user cannot see the topic of a card" do
      let(:guardian) { user.guardian }

      it "returns the topic cards that the user can see" do
        expect(visible_cards).to contain_exactly(public_card)
      end
    end

    context "when the user is an admin" do
      let(:guardian) { admin.guardian }

      it "returns the cards of the topics that a topic list can show" do
        expect(visible_cards).to contain_exactly(public_card, private_card)
      end
    end
  end

  describe ".outside_constraints" do
    subject(:excluded_cards) { described_class.outside_constraints(category_ids:, tag_ids:) }

    fab!(:other_category, :category)
    fab!(:matching_card) do
      Fabricate(
        :boards_topic_card,
        board:,
        column:,
        topic: Fabricate(:topic, category:, tags: [tag]),
      )
    end
    fab!(:untagged_card) { Fabricate(:boards_topic_card, board:, column:, topic:) }
    fab!(:other_category_card) do
      Fabricate(
        :boards_topic_card,
        board:,
        column:,
        topic: Fabricate(:topic, category: other_category, tags: [tag]),
      )
    end
    fab!(:deleted_topic_card) do
      Fabricate(
        :boards_topic_card,
        board:,
        column:,
        topic: Fabricate(:topic, category:, tags: [tag], deleted_at: 1.day.ago),
      )
    end
    fab!(:floater_card) { Fabricate(:boards_card, board:, column:) }

    let(:category_ids) { [] }
    let(:tag_ids) { [] }

    context "when the constraints are empty" do
      it "returns no cards" do
        expect(excluded_cards).to be_empty
      end
    end

    context "when the constraints have categories" do
      let(:category_ids) { [category.id] }

      it "returns the topic cards in other categories" do
        expect(excluded_cards).to contain_exactly(other_category_card)
      end
    end

    context "when the constraints have tags" do
      let(:tag_ids) { [tag.id] }

      it "returns the topic cards without any of the tags" do
        expect(excluded_cards).to contain_exactly(untagged_card)
      end
    end

    context "when the constraints have categories and tags" do
      let(:category_ids) { [category.id] }
      let(:tag_ids) { [tag.id] }

      it "returns the topic cards outside the categories or without the tags" do
        expect(excluded_cards).to contain_exactly(untagged_card, other_category_card)
      end
    end
  end

  describe ".normalize_tag_ids!" do
    it "rejects malformed tag ids" do
      expect { described_class.normalize_tag_ids!(["#{tag.id}abc"]) }.to raise_error(
        Discourse::InvalidParameters,
      )
    end
  end

  describe ".ordered_tags" do
    it "omits missing tags" do
      expect(described_class.ordered_tags([tag.id, tag.id + 1000])).to eq([tag])
    end
  end

  describe "#tags" do
    fab!(:tag_a) { Fabricate(:tag, name: "alpha") }
    fab!(:tag_b) { Fabricate(:tag, name: "beta") }

    it "returns tags ordered by name" do
      card =
        board.cards.create!(
          card_type: :floater,
          title: "T",
          column_id: column.id,
          position: 0,
          created_by_id: admin.id,
          tag_ids: [tag_b.id, tag_a.id],
        )

      expect(card.tags).to eq([tag_a, tag_b])
    end

    it "memoizes the result" do
      card =
        board.cards.create!(
          card_type: :floater,
          title: "T",
          column_id: column.id,
          position: 0,
          created_by_id: admin.id,
          tag_ids: [tag_a.id],
        )
      card.tags

      queries = track_sql_queries { 5.times { card.tags } }
      expect(queries).to be_empty
    end
  end

  describe ".preload_tags" do
    fab!(:tag_a) { Fabricate(:tag, name: "alpha") }
    fab!(:tag_b) { Fabricate(:tag, name: "beta") }

    it "loads tags for many cards in a single query" do
      card_a =
        board.cards.create!(
          card_type: :floater,
          title: "A",
          column_id: column.id,
          position: 0,
          created_by_id: admin.id,
          tag_ids: [tag_a.id],
        )
      card_b =
        board.cards.create!(
          card_type: :floater,
          title: "B",
          column_id: column.id,
          position: 1,
          created_by_id: admin.id,
          tag_ids: [tag_a.id, tag_b.id],
        )

      cards = [card_a, card_b]
      described_class.preload_tags(cards)

      queries = track_sql_queries { cards.each(&:tags) }
      expect(queries).to be_empty
      expect(card_a.tags).to eq([tag_a])
      expect(card_b.tags).to eq([tag_a, tag_b])
    end

    it "handles empty input and cards without tags" do
      expect(described_class.preload_tags([])).to eq([])

      card =
        board.cards.create!(
          card_type: :floater,
          title: "T",
          column_id: column.id,
          position: 0,
          created_by_id: admin.id,
        )
      described_class.preload_tags([card])

      expect(card.tags).to eq([])
    end
  end

  describe "#recency_at" do
    it "uses the later of topic bumped_at and column_changed_at for topic cards" do
      bumped_at = 2.days.ago
      column_changed_at = 1.day.ago
      topic.update_columns(bumped_at: bumped_at)
      card =
        board.cards.create!(
          card_type: :topic,
          topic_id: topic.id,
          column_id: column.id,
          position: 0,
          column_changed_at: column_changed_at,
          created_by_id: admin.id,
        )

      expect(card.reload.recency_at.to_i).to eq(column_changed_at.to_i)
    end

    it "uses the later of updated_at and column_changed_at for floater cards" do
      column_changed_at = 3.days.ago
      updated_at = 2.hours.ago
      card =
        board.cards.create!(
          card_type: :floater,
          title: "Recent floater",
          column_id: column.id,
          position: 0,
          column_changed_at: column_changed_at,
          created_by_id: admin.id,
        )
      card.update_columns(updated_at: updated_at)

      expect(card.reload.recency_at.to_i).to eq(updated_at.to_i)
    end
  end

  describe "#unicode_title" do
    it "uses the card title for floater cards" do
      card = Fabricate(:boards_card, board:, column:, title: "Launch :rocket:")

      expect(card.unicode_title).to eq("Launch 🚀")
    end

    it "uses the resolved topic title for topic cards" do
      topic.update!(title: "Launch :rocket:")
      card = Fabricate(:boards_topic_card, board:, column:, topic:)

      expect(card.unicode_title).to eq("Launch 🚀")
    end
  end

  describe "notes length" do
    it "rejects notes over the limit" do
      card =
        Fabricate.build(
          :boards_card,
          board:,
          column:,
          notes: "a" * (described_class::MAX_NOTES_LENGTH + 1),
        )

      expect(card).not_to be_valid
      expect(card.errors[:notes]).to be_present
    end

    it "still saves other changes to a card whose existing notes are over the limit" do
      card = Fabricate(:boards_card, board:, column:)
      card.update_columns(notes: "a" * (described_class::MAX_NOTES_LENGTH + 1))

      expect(card.reload.update(title: "Renamed")).to eq(true)
    end
  end

  describe "#cooked_notes" do
    it "cooks notes when they are saved" do
      card = Fabricate(:boards_card, board:, column:, notes: "Some **bold** notes")

      expect(card).to have_attributes(
        cooked_notes: "<p>Some <strong>bold</strong> notes</p>",
        baked_version: described_class::BAKED_VERSION,
      )
    end

    it "recooks notes when they change" do
      card = Fabricate(:boards_card, board:, column:, notes: "Before")
      card.update_columns(baked_version: nil)

      card.update!(notes: "After")

      expect(card).to have_attributes(
        cooked_notes: "<p>After</p>",
        baked_version: described_class::BAKED_VERSION,
      )
    end

    it "saves cooked notes when a concurrent edit replaced the HTML it originally loaded" do
      card = Fabricate(:boards_card, board:, column:, notes: "**Original**")
      concurrent_card = described_class.find(card.id)

      card.update!(notes: "Different")
      concurrent_card.update!(notes: "__Original__")

      expect(card.reload).to have_attributes(
        notes: "__Original__",
        cooked_notes: "<p><strong>Original</strong></p>",
      )
    end

    it "clears cooked notes when notes are removed" do
      card = Fabricate(:boards_card, board:, column:, notes: "Before")

      card.update!(notes: "")

      expect(card.cooked_notes).to be_nil
    end
  end
end
