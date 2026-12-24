# frozen_string_literal: true

RSpec.describe "Archived boards" do
  fab!(:admin)

  before { enable_current_plugin }

  describe "archive visibility across board listings" do
    fab!(:open_board, :boards_board)
    fab!(:archived_board) { Fabricate(:boards_board, slug: "archived-board", archived: true) }

    it "includes archived boards in the index but excludes them from available boards" do
      sign_in(admin)

      get "/boards/api/boards.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["boards"].map { |board| board["id"] }).to contain_exactly(
        open_board.id,
        archived_board.id,
      )

      get "/boards/api/boards/available.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["boards"].map { |board| board["id"] }).to eq([open_board.id])
    end
  end

  describe "archived board mutation protection" do
    fab!(:board) { Fabricate(:boards_board, slug: "archived-board", archived: true) }
    fab!(:column) { Fabricate(:boards_column, board:) }
    fab!(:card) { Fabricate(:boards_card, board:, column:) }

    it "rejects board edits, deletion, and column reordering even for an administrator" do
      sign_in(admin)

      put "/boards/api/boards/#{board.id}.json", params: { board: { name: "Changed" } }
      expect(response.status).to eq(403)

      post "/boards/api/boards/#{board.id}/move-column.json",
           params: {
             column_id: column.id,
             direction: 1,
           }
      expect(response.status).to eq(403)

      delete "/boards/api/boards/#{board.id}.json"
      expect(response.status).to eq(403)
      expect(board.reload).to be_archived
    end
  end

  describe "repeated archival" do
    it "restores the current slug across multiple archive cycles" do
      board = Fabricate(:boards_board, slug: "roadmap")
      sign_in(admin)

      post "/boards/api/boards/#{board.id}/archive.json"
      expect(response.status).to eq(200)
      Fabricate(:boards_board, slug: "roadmap")
      post "/boards/api/boards/#{board.id}/unarchive.json", params: { slug: "new-roadmap" }
      expect(response.status).to eq(200)
      post "/boards/api/boards/#{board.id}/archive.json"
      expect(response.status).to eq(200)
      post "/boards/api/boards/#{board.id}/unarchive.json"
      expect(response.status).to eq(200)

      expect(response.parsed_body["board"]).to include("slug" => "new-roadmap", "archived" => false)
      expect(board.history.order(:id).pluck(:action)).to eq(
        %w[board_archived board_unarchived board_archived board_unarchived],
      )
    end
  end

  describe "archived card mutation protection" do
    fab!(:write_group, :group)
    fab!(:read_group, :group)
    fab!(:board) do
      board = Boards::Board.create!(name: "Test Board", slug: "test-board", created_by_id: admin.id)
      Fabricate(
        :access_control_list_with_groups,
        target: board,
        permission: "edit",
        groups: [write_group],
      )
      Fabricate(
        :access_control_list_with_groups,
        target: board,
        permission: "view",
        groups: [read_group],
      )
      board
    end
    fab!(:col_todo) { board.columns.create!(title: "To Do", position: 0) }
    fab!(:done_tag, :tag) { Fabricate(:tag, name: "done") }
    fab!(:col_done) { board.columns.create!(title: "Done", position: 1, tag_id: done_tag.id) }
    fab!(:card) { Fabricate(:boards_card, board:, column: col_todo) }

    before do
      write_group.add(admin)
      board.update!(archived: true)
      sign_in(admin)
    end

    it "rejects creating, moving, editing, deleting, and clearing cards" do
      post "/boards/api/boards/#{board.id}/cards.json",
           params: {
             card: {
               column_id: col_todo.id,
               title: "New",
             },
           }
      expect(response.status).to eq(403)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              title: "Edited",
              column_id: col_done.id,
            },
          }
      expect(response.status).to eq(403)

      delete "/boards/api/boards/#{board.id}/cards/#{card.id}.json"
      expect(response.status).to eq(403)

      delete "/boards/api/boards/#{board.id}/columns/#{col_todo.id}/cards.json"
      expect(response.status).to eq(403)
      expect(board.cards.pluck(:id)).to eq([card.id])
    end
  end

  describe "archived column mutation protection" do
    fab!(:manage_group, :group)
    fab!(:board) do
      Fabricate(:boards_board, created_by: admin, additional_manage_groups: [manage_group])
    end
    fab!(:column) { board.columns.create!(title: "Old", position: 0) }

    before do
      board.update!(archived: true)
      sign_in(admin)
    end

    it "rejects creating, updating, and deleting columns" do
      post "/boards/api/boards/#{board.id}/columns.json", params: { column: { title: "New" } }
      expect(response.status).to eq(403)

      put "/boards/api/boards/#{board.id}/columns/#{column.id}.json",
          params: {
            column: {
              title: "Changed",
            },
          }
      expect(response.status).to eq(403)

      delete "/boards/api/boards/#{board.id}/columns/#{column.id}.json"
      expect(response.status).to eq(403)
      expect(board.columns.pluck(:id)).to eq([column.id])
    end
  end
end
