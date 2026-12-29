# frozen_string_literal: true

RSpec.describe Boards::BoardWriteLock do
  self.use_transactional_tests = false

  let!(:writer) { Fabricate(:user) }
  let!(:owner) { Fabricate(:user) }
  let!(:board) { Fabricate(:boards_board, created_by: owner) }
  let!(:column) { Fabricate(:boards_column, board:) }
  let!(:topic) { Fabricate(:topic, user: writer) }
  let!(:grant) do
    Fabricate(:access_control_list_with_users, target: board, permission: "edit", users: [writer])
  end

  before { enable_current_plugin }

  after do
    Boards::CardHistory.where(board:).delete_all
    board.destroy!
    topic.destroy!
    writer.destroy!
    owner.destroy!
  end

  def with_waiting_writer(service, params)
    waiting_connection = Queue.new
    pending_write = nil

    Boards::Board.transaction do
      board.lock_for_card_changes!
      pending_write =
        Thread.new do
          Boards::Board.with_connection do |connection|
            waiting_connection << connection.select_value("SELECT pg_backend_pid()")
            service.call(params:, guardian: writer.guardian)
          end
        end

      writer_pid = waiting_connection.pop(timeout: 5)
      expect(writer_pid).to be_present
      Timeout.timeout(5) do
        until DB.query_single("SELECT unnest(pg_blocking_pids(:pid))", pid: writer_pid).any?
          sleep(0.01)
        end
      end

      yield
    end

    expect(pending_write.join(5)).to eq(pending_write)
    pending_write.value
  ensure
    pending_write&.kill&.join if pending_write&.alive?
  end

  it "rejects a writer whose edit grant is revoked while the writer waits" do
    result =
      with_waiting_writer(
        Boards::CreateCard,
        { board_id: board.id, column_id: column.id, title: "Pending card" },
      ) { grant.destroy! }

    expect(result).to fail_a_policy(:can_write)
    expect(board.cards).to be_empty
  end

  it "reuses a topic card committed while creation waits for the lock" do
    existing_card = nil
    result =
      with_waiting_writer(
        Boards::CreateCard,
        { board_id: board.id, column_id: column.id, topic_id: topic.id },
      ) { existing_card = Fabricate(:boards_topic_card, board:, column:, topic:) }

    expect(result).to run_successfully
    expect(result[:card]).to eq(existing_card)
    expect(board.cards.where(topic:)).to contain_exactly(existing_card)
    expect(Boards::CardHistory.where(board:)).to contain_exactly(
      have_attributes(card_id: existing_card.id, action: "card_created", acting_user: writer),
    )
  end

  it "adopts a topic card committed while promotion waits for the lock" do
    floater = Fabricate(:boards_card, board:, column:)
    existing_card = nil
    result =
      with_waiting_writer(
        Boards::UpdateCard,
        { board_id: board.id, id: floater.id, topic_id: topic.id },
      ) { existing_card = Fabricate(:boards_topic_card, board:, column:, topic:) }

    expect(result).to run_successfully
    expect(result[:card]).to eq(existing_card)
    expect(result[:adopted_floater_id]).to eq(floater.id)
    expect(board.cards.reload).to contain_exactly(existing_card)
  end
end
