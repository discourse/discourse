# frozen_string_literal: true

RSpec.describe "Silenced card writers" do
  fab!(:admin)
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
  fab!(:silenced_writer, :user)
  fab!(:card_author, :user)
  fab!(:victim_card) do
    board.cards.create!(
      card_type: :floater,
      title: "Original title",
      notes: "original notes",
      column_id: col_todo.id,
      position: 0,
      created_by_id: card_author.id,
    )
  end

  before do
    enable_current_plugin
    write_group.add(silenced_writer)
    silenced_writer.update!(silenced_till: 1.day.from_now)
    silenced_writer.reload
  end

  it "blocks a silenced board writer from creating and rewriting cards" do
    sign_in(silenced_writer)

    post "/boards/api/boards/#{board.id}/cards.json",
         params: {
           card: {
             column_id: col_todo.id,
             title: "Spam by silenced writer",
             notes: "buy at spam.example.com",
           },
         }
    expect(response.status).to eq(403)

    put "/boards/api/boards/#{board.id}/cards/#{victim_card.id}.json",
        params: {
          card: {
            title: "Rewritten by silenced writer",
          },
        }
    expect(response.status).to eq(403)

    expect(victim_card.reload.title).to eq("Original title")
    expect(victim_card.notes).to eq("original notes")
    expect(board.cards.where("title LIKE 'Spam%'")).to be_empty
  end
end
