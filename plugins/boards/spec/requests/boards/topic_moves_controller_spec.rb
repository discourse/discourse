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
    it "allows a wiki editor to add the column tag and preserves hidden tags" do
      SiteSetting.tagging_enabled = true
      SiteSetting.edit_wiki_post_allowed_groups = write_group.id.to_s
      Group.refresh_automatic_groups_for_user!(writer)
      board = Fabricate(:boards_board, created_by: admin)
      Fabricate(
        :access_control_list_with_groups,
        target: board,
        permission: "edit",
        groups: [write_group],
      )
      column_tag = Fabricate(:tag)
      column = Fabricate(:boards_column, board:, tag: column_tag)
      hidden_tag = Fabricate(:tag)
      Fabricate(:tag_group, tags: [hidden_tag], permissions: { "staff" => :full })
      wiki = Fabricate(:post, user: admin, wiki: true)
      wiki.topic.tags = [hidden_tag]
      sign_in(writer)

      post "/boards/api/boards/#{board.id}/topic-moves.json",
           params: {
             topic_id: wiki.topic_id,
             to_column_id: column.id,
           }

      expect(response.status).to eq(201)
      expect(wiki.topic.reload.tags).to contain_exactly(hidden_tag, column_tag)
    end

    it "adds the destination category's implicit parent when the submitted tags are unchanged" do
      SiteSetting.tagging_enabled = true
      parent = Fabricate(:tag)
      child = Fabricate(:tag)
      child_group = Fabricate(:tag_group, parent_tag_id: parent.id, tags: [child])
      destination =
        Fabricate(:category, allowed_tag_groups: [child_group.name], allow_global_tags: false)
      board = Fabricate(:boards_board, created_by: admin, tag_ids: [parent.id])
      column = Fabricate(:boards_column, board:, move_to_category_id: destination.id)
      moved_topic = Fabricate(:topic_with_op, category:, tags: [child])
      sign_in(admin)

      post "/boards/api/boards/#{board.id}/topic-moves.json",
           params: {
             topic_id: moved_topic.id,
             to_column_id: column.id,
           }

      expect(response.status).to eq(201)
      expect(moved_topic.reload.category).to eq(destination)
      expect(moved_topic.tags).to contain_exactly(child, parent)
    end

    it "rolls back when the destination filters out the column tag" do
      SiteSetting.tagging_enabled = true
      allowed_tag = Fabricate(:tag)
      allowed_group = Fabricate(:tag_group, tags: [allowed_tag])
      destination =
        Fabricate(:category, allowed_tag_groups: [allowed_group.name], allow_global_tags: false)
      board = Fabricate(:boards_board, created_by: admin)
      column =
        Fabricate(:boards_column, board:, move_to_category_id: destination.id, tag: Fabricate(:tag))
      moved_topic = Fabricate(:topic_with_op, category:, tags: [allowed_tag])
      sign_in(admin)

      post "/boards/api/boards/#{board.id}/topic-moves.json",
           params: {
             topic_id: moved_topic.id,
             to_column_id: column.id,
           }

      expect(response.status).to eq(400)
      expect(moved_topic.reload.category).to eq(category)
      expect(moved_topic.tags).to contain_exactly(allowed_tag)
      expect(column.cards).to be_empty
    end

    it "preserves the note and status when restoring the configured assignee on reopen" do
      SiteSetting.assign_enabled = true
      SiteSetting.enable_assign_status = true
      SiteSetting.reassign_on_open = true
      board = Fabricate(:boards_board, created_by: admin)
      destination = Fabricate(:category)
      column =
        Fabricate(
          :boards_column,
          board:,
          move_to_category_id: destination.id,
          move_to_status: "open",
          move_to_assigned: admin.username,
        )
      moved_topic = Fabricate(:topic_with_op, category:, closed: true)
      saved_assignment =
        Fabricate(
          :topic_assignment,
          topic: moved_topic,
          assigned_to: admin,
          active: false,
          note: "Review the follow-up",
          status: "In Progress",
        )
      sign_in(admin)

      post "/boards/api/boards/#{board.id}/topic-moves.json",
           params: {
             topic_id: moved_topic.id,
             to_column_id: column.id,
           }

      expect(response.status).to eq(201)
      expect(moved_topic.reload).to have_attributes(category: destination, closed: false)
      expect(saved_assignment.reload).to have_attributes(
        active: true,
        note: "Review the follow-up",
        status: "In Progress",
      )
    end

    it "clears inactive topic and reply assignments before reopening in an unassigning column" do
      SiteSetting.assign_enabled = true
      SiteSetting.reassign_on_open = true
      board = Fabricate(:boards_board, created_by: admin)
      column = Fabricate(:boards_column, board:, move_to_status: "open", move_to_assigned: "nobody")
      moved_topic = Fabricate(:topic_with_op, closed: true)
      reply = Fabricate(:post, topic: moved_topic)
      Fabricate(:topic_assignment, topic: moved_topic, assigned_to: admin, active: false)
      Fabricate(:post_assignment, post: reply, assigned_to: admin, active: false)
      sign_in(admin)

      expect_not_enqueued_with(job: :assign_notification) do
        post "/boards/api/boards/#{board.id}/topic-moves.json",
             params: {
               topic_id: moved_topic.id,
               to_column_id: column.id,
             }
      end

      expect(response.status).to eq(201)
      expect(moved_topic.reload).not_to be_closed
      expect(Assignment.where(topic: moved_topic)).to be_empty
    end

    it "rejects retaining an assigned group with a member who cannot see the final category" do
      SiteSetting.assign_enabled = true
      board = Fabricate(:boards_board, created_by: admin)
      assigned_group = Fabricate(:group, assignable_level: Group::ALIAS_LEVELS[:everyone])
      assigned_group.add(assignee)
      destination = Fabricate(:private_category, group: Fabricate(:group))
      column =
        Fabricate(
          :boards_column,
          board:,
          move_to_category_id: destination.id,
          move_to_assigned: assigned_group.name,
        )
      moved_topic = Fabricate(:topic_with_op, category:)
      saved_assignment =
        Fabricate(:topic_assignment, topic: moved_topic, assigned_to: assigned_group)
      sign_in(admin)

      post "/boards/api/boards/#{board.id}/topic-moves.json",
           params: {
             topic_id: moved_topic.id,
             to_column_id: column.id,
           }

      expect(response.status).to eq(400)
      expect(moved_topic.reload.category).to eq(category)
      expect(saved_assignment.reload).to be_active
      expect(column.cards).to be_empty
    end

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
