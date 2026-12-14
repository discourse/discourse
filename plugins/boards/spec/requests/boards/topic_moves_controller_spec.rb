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

    it "rolls back the move when the destination category would hide the topic from the administrator" do
      SiteSetting.suppress_secured_categories_from_admin = true
      private_category = Fabricate(:private_category, group: Fabricate(:group))
      topic = Fabricate(:topic_with_op, category:)
      board = Fabricate(:boards_board, created_by: admin)
      destination = Fabricate(:boards_column, board:, move_to_category: private_category)
      sign_in(admin)

      post "/boards/api/boards/#{board.id}/topic-moves.json",
           params: {
             topic_id: topic.id,
             to_column_id: destination.id,
           }

      aggregate_failures do
        expect(response.status).to eq(403)
        expect(topic.reload.category).to eq(category)
        expect(board.cards.where(topic:)).to be_empty
      end
    end

    it "places a new topic card after the requested card in a tagged priority column" do
      SiteSetting.tagging_enabled = true
      column_tag = Fabricate(:tag)
      anchor_topic = Fabricate(:topic, category:, tags: [column_tag])
      following_topic = Fabricate(:topic, category:, tags: [column_tag])
      board = Fabricate(:boards_board, created_by: admin, category_ids: [category.id])
      column = Fabricate(:boards_column, board:, tag: column_tag, default_sort: "priority")
      anchor_card =
        Fabricate(:boards_topic_card, board:, column:, topic: anchor_topic, position: 100)
      Fabricate(:boards_topic_card, board:, column:, topic: following_topic, position: 200)
      sign_in(admin)

      post "/boards/api/boards/#{board.id}/topic-moves.json",
           params: {
             topic_id: topic.id,
             to_column_id: column.id,
             after_card_id: anchor_card.id,
           }

      expect(response.status).to eq(201)
      expect(column.cards.order(:position).pluck(:topic_id)).to eq(
        [anchor_topic.id, topic.id, following_topic.id],
      )
    end

    it "rejects an untagged destination when the topic's child tag retains a sibling's tag" do
      SiteSetting.tagging_enabled = true
      parent_tag = Fabricate(:tag)
      child_tag = Fabricate(:tag)
      Fabricate(:tag_group, tags: [child_tag], parent_tag_id: parent_tag.id)
      topic.update!(tags: [child_tag, parent_tag])
      board =
        Fabricate(
          :boards_board,
          created_by: admin,
          category_ids: [category.id],
          tag_ids: [parent_tag.id],
        )
      destination = Fabricate(:boards_column, board:)
      sibling = Fabricate(:boards_column, board:, tag: parent_tag)
      card = Fabricate(:boards_topic_card, board:, column: sibling, topic:)
      sign_in(admin)

      post "/boards/api/boards/#{board.id}/topic-moves.json",
           params: {
             topic_id: topic.id,
             to_column_id: destination.id,
           }

      aggregate_failures do
        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to contain_exactly(
          I18n.t("boards.errors.topic_does_not_match_constraints"),
        )
        expect(board.cards.where(topic:)).to contain_exactly(
          have_attributes(id: card.id, column: sibling),
        )
        expect(topic.reload.tags).to contain_exactly(child_tag, parent_tag)
      end
    end

    it "rejects an untagged destination when a hidden sibling tag must be retained" do
      SiteSetting.tagging_enabled = true
      actor = Fabricate(:trust_level_2)
      hidden_tag = Fabricate(:tag)
      Fabricate(:tag_group, tags: [hidden_tag], permissions: { "staff" => 1 })
      topic = Fabricate(:topic_with_op, category:, user: actor, tags: [hidden_tag])
      board = Fabricate(:boards_board, created_by: actor, category_ids: [category.id])
      sibling = Fabricate(:boards_column, board:, tag: hidden_tag)
      destination = Fabricate(:boards_column, board:)
      sibling_card = Fabricate(:boards_topic_card, board:, topic:, column: sibling)
      sign_in(actor)

      post "/boards/api/boards/#{board.id}/topic-moves.json",
           params: {
             topic_id: topic.id,
             to_column_id: destination.id,
           }

      aggregate_failures do
        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to contain_exactly(
          I18n.t("boards.errors.topic_does_not_match_constraints"),
        )
        expect(board.cards.where(topic:)).to contain_exactly(sibling_card)
        expect(topic.reload.tags).to contain_exactly(hidden_tag)
      end
    end

    it "keeps the required parent tag when placing a topic in its child-tagged column" do
      SiteSetting.tagging_enabled = true
      parent_tag = Fabricate(:tag)
      child_tag = Fabricate(:tag)
      Fabricate(:tag_group, tags: [child_tag], parent_tag_id: parent_tag.id)
      topic.update!(tags: [parent_tag])
      board = Fabricate(:boards_board, created_by: admin, category_ids: [category.id])
      parent_column = Fabricate(:boards_column, board:, tag: parent_tag)
      child_column = Fabricate(:boards_column, board:, tag: child_tag)
      parent_card = Fabricate(:boards_topic_card, board:, column: parent_column, topic:)
      sign_in(admin)

      post "/boards/api/boards/#{board.id}/topic-moves.json",
           params: {
             topic_id: topic.id,
             to_column_id: child_column.id,
           }

      expect(response.status).to eq(201)
      child_card_id = response.parsed_body.dig("card", "id")

      Boards::TopicSync.backfill_board(board)

      expect(board.cards.where(topic:).pluck(:id, :column_id)).to contain_exactly(
        [parent_card.id, parent_column.id],
        [child_card_id, child_column.id],
      )
      expect(topic.reload.tags).to contain_exactly(parent_tag, child_tag)
    end

    it "rejects a destination tag restricted to another category" do
      SiteSetting.tagging_enabled = true
      parent_tag = Fabricate(:tag)
      child_tag = Fabricate(:tag)
      existing_tag = Fabricate(:tag)
      Fabricate(:tag_group, tags: [child_tag], parent_tag_id: parent_tag.id)
      Fabricate(:category, allowed_tags: [child_tag.name])
      topic.update!(tags: [existing_tag])
      board = Fabricate(:boards_board, created_by: admin, tag_ids: [parent_tag.id])
      destination = Fabricate(:boards_column, board:, tag: child_tag)
      sign_in(admin)

      post "/boards/api/boards/#{board.id}/topic-moves.json",
           params: {
             topic_id: topic.id,
             to_column_id: destination.id,
           }

      aggregate_failures do
        expect(response.status).to eq(400)
        expect(response.parsed_body["errors"]).to contain_exactly(
          I18n.t("invalid_params", message: I18n.t("boards.errors.column_tags_not_applied")),
        )
        expect(board.cards.where(topic:)).to be_empty
        expect(topic.reload.tags).to contain_exactly(existing_tag)
      end
    end

    it "rejects an older topic when a tagged destination is at its retention limit" do
      SiteSetting.tagging_enabled = true
      parent_tag = Fabricate(:tag)
      child_tag = Fabricate(:tag)
      existing_tag = Fabricate(:tag)
      Fabricate(:tag_group, tags: [child_tag], parent_tag_id: parent_tag.id)
      topic.update!(tags: [existing_tag], bumped_at: 2.days.ago)
      newer_topic =
        Fabricate(:topic, category:, tags: [parent_tag, child_tag], bumped_at: 1.day.ago)
      board = Fabricate(:boards_board, created_by: admin, tag_ids: [parent_tag.id])
      destination = Fabricate(:boards_column, board:, tag: child_tag)
      newer_card = Fabricate(:boards_topic_card, board:, column: destination, topic: newer_topic)
      sign_in(admin)

      stub_const(Boards::TopicSync, :MAX_CARDS_PER_COLUMN, 1) do
        post "/boards/api/boards/#{board.id}/topic-moves.json",
             params: {
               topic_id: topic.id,
               to_column_id: destination.id,
             }
      end

      aggregate_failures do
        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to contain_exactly(
          I18n.t("boards.errors.topic_outside_column_retention_limit"),
        )
        expect(board.cards).to contain_exactly(newer_card)
        expect(topic.reload.tags).to contain_exactly(existing_tag)
      end
    end
  end
end
