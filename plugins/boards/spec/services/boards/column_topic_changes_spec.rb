# frozen_string_literal: true

RSpec.describe Boards::ColumnTopicChanges do
  fab!(:admin)
  fab!(:board, :boards_board)
  fab!(:topic, :topic_with_op)
  fab!(:tag)
  fab!(:parent, :tag)
  fab!(:group) { Fabricate(:tag_group, parent_tag_id: parent.id, tags: [tag]) }
  fab!(:destination) do
    Fabricate(:category, allowed_tag_groups: [group.name], allow_global_tags: false)
  end
  fab!(:column) { Fabricate(:boards_column, board:, move_to_category: destination) }

  before do
    enable_current_plugin
    SiteSetting.tagging_enabled = true
    topic.tags = [tag]
  end

  describe "#apply!" do
    it "adds the destination category's mandatory parent when the submitted tags are unchanged" do
      board.update!(tag_ids: [parent.id])
      changes = described_class.new(topic:, column:, guardian: admin.guardian)

      expect(changes.matches_board?).to be(true)
      changes.apply!

      expect(topic.reload.category).to eq(destination)
      expect(topic.tags).to contain_exactly(tag, parent)
    end

    it "rejects a filtered column tag even when the topic keeps an allowed tag" do
      column.update!(tag: Fabricate(:tag))
      original_category = topic.category
      changes = described_class.new(topic:, column:, guardian: admin.guardian)

      expect { changes.apply! }.to raise_error(
        Discourse::InvalidParameters,
        I18n.t("boards.errors.column_tags_not_applied"),
      )

      expect(topic.reload.category).to eq(original_category)
      expect(topic.tags).to contain_exactly(tag)
    end
  end
end
