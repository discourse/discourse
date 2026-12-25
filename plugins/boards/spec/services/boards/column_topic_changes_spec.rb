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

  describe "#tag_ids" do
    it "includes a mandatory parent in the proposed category without editing the topic" do
      original_category = topic.category
      changes = described_class.new(topic:, column:, guardian: admin.guardian)

      expect(changes.category_id).to eq(destination.id)
      expect(changes.tag_names).to eq([tag.name])
      expect(changes.tag_ids).to contain_exactly(tag.id, parent.id)
      expect(topic.reload.category).to eq(original_category)
      expect(topic.tags).to contain_exactly(tag)
    end

    it "keeps a sibling column's tag implicit when the destination only allows its child" do
      editor = Fabricate(:trust_level_4)
      Fabricate(:boards_column, board:, tag: parent)
      column.update!(tag:)
      topic.tags = [parent]

      changes = described_class.new(topic:, column:, guardian: editor.guardian)

      expect(changes.tag_selection).to be_valid
      expect(changes.tag_ids).to contain_exactly(tag.id, parent.id)
    end
  end
end
