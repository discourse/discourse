# frozen_string_literal: true

RSpec.describe "Board card synchronization after topic changes" do
  fab!(:admin)
  fab!(:category)
  fab!(:source_tag, :tag)
  fab!(:destination_tag, :tag)
  fab!(:topic) { Fabricate(:topic_with_op, category:, tags: [source_tag]) }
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

  it "does not sync or publish a tag change rolled back by the caller" do
    messages =
      MessageBus.track_publish("/boards/#{board.id}") do
        Topic.transaction(requires_new: true) do
          Topic.transaction(requires_new: true) do
            expect(
              DiscourseTagging.tag_topic_by_names(topic, admin.guardian, [destination_tag.name]),
            ).to eq(true)
          end
          expect(board.cards.where(topic:)).to contain_exactly(card)
          raise ActiveRecord::Rollback
        end
      end

    expect(messages).to be_empty
    expect(topic.reload.tags).to contain_exactly(source_tag)
    expect(board.cards.where(topic:)).to contain_exactly(card)
  end

  it "syncs the parent tag added when moving a topic with the same submitted tags" do
    group = Fabricate(:tag_group, tags: [source_tag], parent_tag_id: destination_tag.id)
    target = Fabricate(:category, allowed_tag_groups: [group.name], allow_global_tags: false)
    board.update!(category_ids: [target.id])

    Topic.transaction(requires_new: true) do
      expect(topic.first_post.revise(admin, category_id: target.id, tags: [source_tag.name])).to eq(
        true,
      )
      expect(destination.cards).to be_empty
    end

    expect(destination.cards.reload.sole.topic_id).to eq(topic.id)
    expect(board.cards.where(topic:).pluck(:column_id)).to contain_exactly(
      source.id,
      destination.id,
    )
  end

  it "reconciles stale cards after the topic closure commits" do
    topic.tags = [destination_tag]
    expect(board.cards.where(topic:)).to contain_exactly(card)

    aggregate_failures do
      Topic.transaction(requires_new: true) do
        topic.update_status("closed", true, admin)

        expect(topic.reload).to be_closed
        expect(board.cards.where(topic:)).to contain_exactly(card)
      end

      expect(board.cards.where(topic:)).to contain_exactly(have_attributes(column: destination))
    end
  end
end
