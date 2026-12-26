# frozen_string_literal: true

RSpec.describe Boards::Publisher do
  fab!(:admin)
  fab!(:write_group, :group)
  fab!(:read_group, :group)
  fab!(:direct_user, :user)

  before { enable_current_plugin }

  fab!(:board) do
    board =
      Boards::Board.create!(name: "Test Board", slug: "test-publisher", created_by_id: admin.id)
    Fabricate(
      :access_control_list_with_users_and_groups,
      target: board,
      permission: "edit",
      groups: [write_group],
      users: [direct_user],
    )
    Fabricate(
      :access_control_list_with_groups,
      target: board,
      permission: "view",
      groups: [read_group],
    )
    Fabricate(:access_control_list_with_users, target: board, permission: "owner", users: [admin])
    board
  end
  fab!(:column) { board.columns.create!(title: "To Do", position: 0) }
  fab!(:old_column) { board.columns.create!(title: "Backlog", position: 1) }
  fab!(:card) do
    board.cards.create!(
      card_type: :floater,
      title: "Test card",
      column_id: column.id,
      position: 0,
      created_by_id: admin.id,
    )
  end

  let(:card_data) { { id: card.id, column_id: column.id, title: "Test card" } }
  let(:channel) { "/boards/#{board.id}" }
  let(:test_client_id) { "abc123" }

  describe ".publish_board_updates_after_commit" do
    it "skips boards whose audience is empty at commit" do
      messages =
        MessageBus.track_publish(channel) do
          Boards::Board.transaction(requires_new: true) do
            described_class.publish_board_updates_after_commit([board.id])
            board.access_control_lists.delete_all
          end
        end

      expect(messages).to be_empty
    end

    it "skips boards archived before commit" do
      messages =
        MessageBus.track_publish(channel) do
          Boards::Board.transaction(requires_new: true) do
            described_class.publish_board_updates_after_commit([board.id])
            board.update!(archived: true)
          end
        end

      expect(messages).to be_empty
    end
  end

  describe ".publish_card_created!" do
    it "publishes a card_created message to group, direct user, and owner audiences" do
      messages =
        MessageBus.track_publish(channel) do
          described_class.publish_card_created!(board, card_data, client_id: test_client_id)
        end

      expect(messages.size).to eq(1)
      msg = messages.first
      expect(msg.data[:type]).to eq("card_created")
      expect(msg.data[:client_id]).to eq(test_client_id)
      expect(msg.data[:card]).to eq(card_data)
      expect(msg.group_ids).to contain_exactly(write_group.id, read_group.id)
      expect(msg.user_ids).to contain_exactly(direct_user.id, admin.id)
    end
  end

  describe "topic card events" do
    let(:topic_card_data) { card_data.merge(card_type: "topic", topic_id: 1) }

    it "publishes metadata-free board updates" do
      messages =
        MessageBus.track_publish(channel) do
          described_class.publish_card_created!(board, topic_card_data, client_id: test_client_id)
          described_class.publish_card_updated!(board, topic_card_data, client_id: test_client_id)
          described_class.publish_card_moved!(
            board,
            topic_card_data,
            acting_user: admin,
            client_id: test_client_id,
          )
        end

      expect(messages.map(&:data)).to eq(
        [
          { type: "board_updated", client_id: test_client_id },
          { type: "board_updated", client_id: test_client_id },
          { type: "board_updated", client_id: test_client_id },
        ],
      )
    end
  end

  describe ".publish_topic_memberships_changed!" do
    fab!(:topic)

    it "publishes a reload without board membership data" do
      messages =
        MessageBus.track_publish("/topic/#{topic.id}") do
          described_class.publish_topic_memberships_changed!(topic, client_id: test_client_id)
        end

      expect(messages.size).to eq(1)
      message = messages.first
      expect(message.data).to eq(reload_topic: true, client_id: test_client_id)
      expect(message.data).not_to have_key(:board_memberships)
    end

    it "optionally refreshes the post stream" do
      messages =
        MessageBus.track_publish("/topic/#{topic.id}") do
          described_class.publish_topic_memberships_changed!(
            topic,
            client_id: test_client_id,
            refresh_stream: true,
          )
        end

      expect(messages.first.data).to eq(
        reload_topic: true,
        client_id: test_client_id,
        refresh_stream: true,
      )
    end

    context "when the topic is in a private category" do
      fab!(:private_group, :group)
      fab!(:private_category) { Fabricate(:private_category, group: private_group) }
      fab!(:topic) { Fabricate(:topic, category: private_category) }

      it "restricts the reload to the topic's audience" do
        messages =
          MessageBus.track_publish("/topic/#{topic.id}") do
            described_class.publish_topic_memberships_changed!(topic, client_id: test_client_id)
          end

        expect(messages.first.group_ids).to contain_exactly(private_group.id)
      end
    end
  end

  describe ".publish_card_updated!" do
    it "publishes a card_updated message" do
      messages =
        MessageBus.track_publish(channel) do
          described_class.publish_card_updated!(board, card_data, client_id: test_client_id)
        end

      expect(messages.size).to eq(1)
      expect(messages.first.data[:type]).to eq("card_updated")
      expect(messages.first.data[:card]).to eq(card_data)
    end
  end

  describe ".publish_card_moved!" do
    it "publishes a card_moved message and workflow event with the acting user" do
      events = nil
      messages =
        MessageBus.track_publish(channel) do
          events =
            DiscourseEvent.track_events(:boards_card_moved) do
              described_class.publish_card_moved!(
                board,
                card_data,
                old_column.id,
                acting_user: admin,
                client_id: test_client_id,
              )
            end
        end

      expect(messages.size).to eq(1)
      expect(messages.first.data[:type]).to eq("card_moved")
      expect(messages.first.data[:card]).to eq(card_data)
      expect(events).to contain_exactly(
        event_name: :boards_card_moved,
        params: [
          board,
          card_data.merge(old_column_id: old_column.id),
          admin,
          { continue_on_error: true },
        ],
      )
    end

    it "delivers a move update and calls other listeners when one listener raises" do
      delivered = []
      bad_listener = proc { raise "broken move listener" }
      listener = proc { |_, payload| delivered << payload }
      DiscourseEvent.on(:boards_card_moved, &bad_listener)
      DiscourseEvent.on(:boards_card_moved, &listener)
      allow(Discourse).to receive(:warn_exception)

      messages =
        MessageBus.track_publish(channel) do
          Boards::Board.transaction(requires_new: true) do
            described_class.publish_card_moved!(
              board,
              card_data,
              old_column.id,
              acting_user: admin,
              client_id: test_client_id,
            )
            expect(delivered).to be_empty
          end
        end

      expect(delivered).to contain_exactly(card_data.merge(old_column_id: old_column.id))
      expect(messages).to contain_exactly(have_attributes(data: include(type: "card_moved")))
    ensure
      DiscourseEvent.off(:boards_card_moved, &bad_listener) if bad_listener
      DiscourseEvent.off(:boards_card_moved, &listener) if listener
    end

    it "discards the move update and event on outer rollback" do
      events = nil
      messages =
        MessageBus.track_publish(channel) do
          events =
            DiscourseEvent.track_events(:boards_card_moved) do
              Boards::Board.transaction(requires_new: true) do
                Boards::Board.transaction(requires_new: true) do
                  described_class.publish_card_moved!(
                    board,
                    card_data,
                    old_column.id,
                    acting_user: admin,
                    client_id: test_client_id,
                  )
                end
                raise ActiveRecord::Rollback
              end
            end
        end

      expect(events).to be_empty
      expect(messages).to be_empty
    end

    it "keeps the card_moved message but skips the workflow event when reordering" do
      events = nil
      messages =
        MessageBus.track_publish(channel) do
          events =
            DiscourseEvent.track_events(:boards_card_moved) do
              described_class.publish_card_moved!(
                board,
                card_data,
                acting_user: admin,
                client_id: test_client_id,
              )
            end
        end

      expect(messages).to contain_exactly(
        have_attributes(data: include(type: "card_moved", card: card_data)),
      )
      expect(events).to be_empty
    end
  end

  describe ".publish_card_deleted!" do
    it "publishes a card_deleted message with card_id" do
      messages =
        MessageBus.track_publish(channel) do
          described_class.publish_card_deleted!(
            board,
            card.id,
            topic: false,
            client_id: test_client_id,
          )
        end

      expect(messages.size).to eq(1)
      msg = messages.first
      expect(msg.data[:type]).to eq("card_deleted")
      expect(msg.data[:client_id]).to eq(test_client_id)
      expect(msg.data[:card_id]).to eq(card.id)
    end

    it "publishes a board update for a topic card" do
      messages =
        MessageBus.track_publish(channel) do
          described_class.publish_card_deleted!(
            board,
            card.id,
            topic: true,
            client_id: test_client_id,
          )
        end

      expect(messages.first.data).to eq(type: "board_updated", client_id: test_client_id)
    end
  end

  describe ".publish_board_updated!" do
    it "publishes a board_updated message" do
      messages =
        MessageBus.track_publish(channel) do
          described_class.publish_board_updated!(board, client_id: test_client_id)
        end

      expect(messages.size).to eq(1)
      msg = messages.first
      expect(msg.data[:type]).to eq("board_updated")
      expect(msg.data[:client_id]).to eq(test_client_id)
    end
  end

  context "with a public board" do
    fab!(:public_board) do
      board =
        Boards::Board.create!(
          name: "Public Board",
          slug: "test-publisher-public",
          created_by_id: admin.id,
        )
      Fabricate(
        :access_control_list_with_groups,
        target: board,
        permission: "view",
        groups: [Group.find(Group::AUTO_GROUPS[:anonymous_users])],
      )
      Fabricate(:access_control_list_with_users, target: board, permission: "owner", users: [admin])
      board
    end

    it "publishes without audience restrictions when anonymous users can read" do
      messages =
        MessageBus.track_publish("/boards/#{public_board.id}") do
          described_class.publish_board_updated!(public_board, client_id: test_client_id)
        end

      expect(messages.size).to eq(1)
      expect(messages.first.group_ids).to be_nil
      expect(messages.first.user_ids).to be_nil
    end
  end

  describe "publishing to an archived board" do
    subject(:result) do
      described_class.publish_card_created!(board, card_data, client_id: test_client_id)
      described_class.publish_card_updated!(board, card_data, client_id: test_client_id)
      described_class.publish_card_moved!(
        board,
        card_data,
        acting_user: admin,
        client_id: test_client_id,
      )
      described_class.publish_card_deleted!(board, card.id, topic: false, client_id: test_client_id)
      described_class.publish_column_cleared!(board, column.id, client_id: test_client_id)
      described_class.publish_columns_reordered!(board, [column.id], client_id: test_client_id)
      described_class.publish_board_updated!(board, client_id: test_client_id)
    end

    let(:messages) { MessageBus.track_publish(channel) { result } }

    it "suppresses every board event even when the caller has a stale board instance" do
      Boards::Board.find(board.id).update!(archived: true)

      expect(messages).to be_empty
    end
  end
end
