# frozen_string_literal: true

RSpec.describe Boards::Api::TopicMovesController do
  fab!(:admin)
  fab!(:writer, :user)
  fab!(:assignee, :user)
  fab!(:write_group, :group)
  fab!(:assign_group, :group)
  fab!(:category) { Fabricate(:category, name: "Todo") }
  fab!(:topic) { Fabricate(:topic, category: category, user: writer) }

  before do
    enable_current_plugin
    write_group.add(writer)
    write_group.add(admin)
  end

  it "creates or updates a topic card on move" do
    board = Boards::Board.create!(name: "Todo", slug: "todo-3", created_by_id: admin.id)
    Fabricate(
      :access_control_list_with_groups,
      target: board,
      permission: "edit",
      groups: [write_group],
    )
    column = board.columns.create!(title: "Doing", position: 0)

    sign_in(admin)

    post "/boards/api/boards/#{board.id}/topic-moves.json",
         params: {
           topic_id: topic.id,
           to_column_id: column.id,
         }

    expect(response.status).to eq(201)

    card = board.cards.find_by(topic_id: topic.id)
    expect(card).to be_present
    expect(card.column_id).to eq(column.id)
    expect(card.card_type).to eq("topic")
  end

  it "omits private assignment metadata from move response" do
    SiteSetting.assign_enabled = true
    SiteSetting.assign_allowed_on_groups = assign_group.id.to_s
    writer.update!(moderator: true)
    Fabricate(:topic_assignment, topic:, assigned_to: assignee)
    board = Boards::Board.create!(name: "Todo", slug: "todo-assignments", created_by_id: admin.id)
    Fabricate(
      :access_control_list_with_groups,
      target: board,
      permission: "edit",
      groups: [write_group],
    )
    column = board.columns.create!(title: "Doing", position: 0)

    sign_in(writer)

    post "/boards/api/boards/#{board.id}/topic-moves.json",
         params: {
           topic_id: topic.id,
           to_column_id: column.id,
         }

    expect(response.status).to eq(201)
    expect(response.parsed_body.dig("card", "topic").keys).not_to include(
      "assigned_to_user",
      "assigned_to_group",
      "all_assigned_users",
      "assignments",
    )
  end

  describe "#create" do
    it "rejects moving an older topic into a full tagged column" do
      SiteSetting.tagging_enabled = true
      board = Fabricate(:boards_board, created_by: admin, category_ids: [category.id])
      tag = Fabricate(:tag)
      column = Fabricate(:boards_column, board:, tag:)
      older_topic = Fabricate(:topic, category:, bumped_at: 2.days.ago)
      newer_topic = Fabricate(:topic, category:, bumped_at: 1.day.ago)
      newer_topic.tags = [tag]
      retained_card = Fabricate(:boards_topic_card, board:, column:, topic: newer_topic)
      sign_in(admin)

      stub_const(Boards::TopicSync, :MAX_CARDS_PER_COLUMN, 1) do
        post "/boards/api/boards/#{board.id}/topic-moves.json",
             params: {
               topic_id: older_topic.id,
               to_column_id: column.id,
             }
      end

      expect(response.status).to eq(400)
      expect(older_topic.reload.tags).to be_empty
      expect(column.cards).to contain_exactly(retained_card)
    end

    it "rejects moving a topic to an archived board" do
      board = Fabricate(:boards_board, slug: "archived-board", archived: true)
      column = Fabricate(:boards_column, board:)
      sign_in(admin)

      post "/boards/api/boards/#{board.id}/topic-moves.json",
           params: {
             topic_id: topic.id,
             to_column_id: column.id,
           }

      expect(response.status).to eq(403)
      expect(board.cards).to be_empty
    end
  end
end
