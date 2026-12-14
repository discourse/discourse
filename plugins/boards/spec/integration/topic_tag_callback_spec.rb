# frozen_string_literal: true

RSpec.describe "Board card synchronization after topic tags change" do
  fab!(:admin)
  fab!(:category)
  fab!(:source_tag, :tag)
  fab!(:destination_tag, :tag)
  fab!(:topic) { Fabricate(:topic, category:, tags: [source_tag]) }
  fab!(:board) { Fabricate(:boards_board, category_ids: [category.id]) }
  fab!(:source) { Fabricate(:boards_column, board:, tag: source_tag) }
  fab!(:destination) { Fabricate(:boards_column, board:, tag: destination_tag) }
  fab!(:card) { Fabricate(:boards_topic_card, board:, column: source, topic:) }

  before do
    enable_current_plugin
    SiteSetting.tagging_enabled = true
  end

  it "reconciles cards after the tag edit commits" do
    aggregate_failures do
      Topic.transaction(requires_new: true) do
        expect(
          DiscourseTagging.tag_topic_by_names(topic, admin.guardian, [destination_tag.name]),
        ).to be(true)
        expect(board.cards.where(topic:)).to contain_exactly(card)
      end

      expect(board.cards.where(topic:)).to contain_exactly(have_attributes(column: destination))
    end
  end
end
