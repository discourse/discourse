# frozen_string_literal: true

RSpec.describe Boards::MoveCardToColumn do
  describe described_class::Contract, type: :model do
    subject(:params) { described_class.new(board_id: 1, column_id: 2, topic_id: 3) }

    it { is_expected.to validate_presence_of(:board_id) }
    it { is_expected.to validate_presence_of(:column_id) }
    it { is_expected.to allow_values(1, "1").for(:topic_id) }
    it { is_expected.not_to allow_values(0, -1, 3.5, "3x", true).for(:topic_id) }

    it "requires one source ID" do
      params.topic_id = nil

      expect(params).not_to be_valid
      expect(params.errors[:base]).to contain_exactly(
        I18n.t("boards.errors.move_card_source_required"),
      )
    end

    it "rejects a card ID together with a topic ID" do
      params.card_id = 4

      expect(params).not_to be_valid
      expect(params.errors[:base]).to contain_exactly(
        I18n.t("boards.errors.move_card_source_required"),
      )
    end
  end

  describe described_class::Source do
    subject(:result) { described_class.call(column:, params:, guardian: acting_user.guardian) }

    fab!(:acting_user, :user)
    fab!(:board, :boards_board)
    fab!(:column) { Fabricate(:boards_column, board:) }
    fab!(:topic)

    let(:params) do
      Boards::MoveCardToColumn::Contract.new(board_id: board.id, column_id: column.id, topic_id:)
    end
    let(:topic_id) { topic.id }

    before { enable_current_plugin }

    it "returns no source card when the topic has no cards on the board" do
      Fabricate(:boards_topic_card, topic:)

      expect(result).to eq(card: nil, topic:)
    end

    it "selects the only card on the board when it is in another column" do
      source_card = Fabricate(:boards_topic_card, board:, topic:)

      expect(result).to eq(card: source_card, topic:)
    end

    it "prefers a card in the destination even when the topic has other cards" do
      Fabricate(:boards_topic_card, board:, topic:)
      destination_card = Fabricate(:boards_topic_card, column:, topic:)

      expect(result).to eq(card: destination_card, topic:)
    end

    it "rejects an ambiguous topic when no card is in the destination" do
      Fabricate(:boards_topic_card, board:, topic:)
      Fabricate(:boards_topic_card, board:, topic:)

      expect { result }.to raise_error(
        Discourse::InvalidParameters,
        I18n.t("boards.errors.ambiguous_topic_card"),
      )
    end

    it "rejects another user's unlisted topic" do
      topic.update!(visible: false)

      expect { result }.to raise_error(Discourse::NotFound)
    end

    context "when the requested topic is a private message the actor can read" do
      fab!(:private_message) { Fabricate(:private_message_topic, user: acting_user) }

      let(:topic_id) { private_message.id }

      it "rejects the source" do
        expect { result }.to raise_error(Discourse::NotFound)
      end
    end

    context "with a card ID" do
      fab!(:card) { Fabricate(:boards_card, board:) }

      let(:params) do
        Boards::MoveCardToColumn::Contract.new(board_id: board.id, column_id: column.id, card_id:)
      end
      let(:card_id) { card.id }

      it "selects a floater by its ID" do
        expect(result).to eq(card:, topic: nil)
      end

      it "rejects a card from another board" do
        params.card_id = Fabricate(:boards_card).id

        expect { result }.to raise_error(ActiveRecord::RecordNotFound)
      end

      it "rejects a card pointing to a deleted topic" do
        params.card_id = Fabricate(:boards_topic_card, board:, topic:).id
        topic.update_columns(deleted_at: Time.current)

        expect { result }.to raise_error(Discourse::NotFound)
      end
    end
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:acting_user, :admin)
    fab!(:board, :boards_board)
    fab!(:source) { Fabricate(:boards_column, board:) }
    fab!(:destination) { Fabricate(:boards_column, board:) }
    fab!(:topic, :topic_with_op)

    let(:params) { { board_id: board.id, column_id: destination.id, topic_id: topic.id } }
    let(:dependencies) { { guardian: acting_user.guardian } }
    let(:channel) { "/boards/#{board.id}" }
    let(:messages) { MessageBus.track_publish(channel) { result } }

    before do
      enable_current_plugin
      SiteSetting.tagging_enabled = true
    end

    context "without a source" do
      let(:params) { super().except(:topic_id) }

      it { is_expected.to fail_a_contract }
    end

    context "when the board is missing" do
      let(:params) { super().merge(board_id: Boards::Board.maximum(:id) + 1) }

      it { is_expected.to fail_to_find_a_model(:board) }
    end

    context "when the actor can only read the board" do
      fab!(:acting_user, :user)

      before do
        Fabricate(
          :access_control_list_with_users,
          target: board,
          permission: "view",
          users: [acting_user],
        )
      end

      it { is_expected.to fail_a_policy(:can_write_board) }
    end

    context "when the destination belongs to another board" do
      fab!(:other_column, :boards_column)

      let(:params) { super().merge(column_id: other_column.id) }

      it { is_expected.to fail_to_find_a_model(:column) }
    end

    context "when the topic has been deleted" do
      fab!(:topic, :deleted_topic)

      it { is_expected.to fail_to_find_a_model(:source) }
    end

    context "when an administrator moves an unlisted topic to a tagged column" do
      before do
        topic.update!(visible: false)
        destination.update!(tag: Fabricate(:tag))
      end

      it "rejects the placement even though the administrator can read the topic" do
        expect(result).to fail_a_step(:verify_column_visibility)
        expect(destination.cards).to be_empty
        expect(topic.reload.tags).to be_empty
      end
    end

    context "when a repair would require a tag the destination removes" do
      let(:params) { super().merge(constraint_fix: true) }

      before do
        source.update!(tag: Fabricate(:tag))
        board.update!(tag_ids: [source.tag_id])
      end

      it { is_expected.to fail_to_find_a_model(:constraint_fix) }
    end

    context "when an older card is evicted from a full tagged column" do
      fab!(:card) { Fabricate(:boards_topic_card, column: source, topic:) }

      it "keeps the moved card and refreshes the board once" do
        tag = Fabricate(:tag)
        older_topic = Fabricate(:topic, tags: [tag], bumped_at: 2.days.ago)
        Fabricate(:boards_topic_card, column: destination, topic: older_topic)
        destination.update!(tag:)
        topic.update!(bumped_at: 1.day.ago)
        board.update!(category_ids: [topic.category_id])

        stub_const(Boards::TopicSync, :MAX_CARDS_PER_COLUMN, 1) { messages }

        expect(result).to run_successfully
        expect(destination.cards).to contain_exactly(card)
        expect(messages.sole.data).to include(type: "board_updated")
      end
    end

    context "when a rejected move would make a private topic public and assign it" do
      fab!(:private_category) { Fabricate(:private_category, group: Fabricate(:group)) }
      fab!(:public_category, :category)
      fab!(:assignee, :user)
      fab!(:topic) { Fabricate(:topic_with_op, category: private_category, bumped_at: 2.days.ago) }
      fab!(:card) { Fabricate(:boards_topic_card, column: source, topic:) }
      fab!(:tag)
      fab!(:newer_topic) do
        Fabricate(:topic, category: public_category, tags: [tag], bumped_at: 1.day.ago)
      end
      fab!(:retained_card) do
        Fabricate(:boards_topic_card, column: destination, topic: newer_topic)
      end

      let(:messages) do
        MessageBus.track_publish do
          Boards::Board.transaction(requires_new: true) do
            stub_const(Boards::TopicSync, :MAX_CARDS_PER_COLUMN, 1) { result }
            board.update!(name: "Renamed by the caller")
          end
        end
      end

      before do
        skip("requires discourse-assign") unless defined?(Assignment)

        group = Fabricate(:group)
        group.add(assignee)
        SiteSetting.assign_enabled = true
        SiteSetting.assign_allowed_on_groups = group.id
        SiteSetting.assign_mailer = AssignMailer.levels[:always]
        destination.update!(
          move_to_category: public_category,
          move_to_assigned: assignee.username,
          tag:,
        )
      end

      it "rolls back the move and assignment without notifying anyone when the caller commits" do
        expect { messages }.not_to change { ActionMailer::Base.deliveries.size }
        expect(result).to fail_to_find_a_model(:card)
        expect(result["result.model.card"].exception.message).to include(
          I18n.t("boards.errors.topic_outside_column_retention_limit"),
        )
        expect(board.reload.name).to eq("Renamed by the caller")
        expect(topic.reload.category).to eq(private_category)
        expect(topic.tags).to be_empty
        expect(card.reload.column).to eq(source)
        expect(Boards::CardHistory.where(card:)).to be_empty
        expect(destination.cards).to contain_exactly(retained_card)
        expect(Assignment.where(target: topic)).to be_empty
        expect(Notification.where(user: assignee, topic:)).to be_empty
        expect(Jobs::SendAssignmentEmail.jobs).to be_empty
        expect(
          messages.map(&:channel) & [channel, "/topic/#{topic.id}", "/staff/topic-assignment"],
        ).to be_empty
      end
    end

    context "when the board requires a tag whose parent is required in the new category" do
      fab!(:parent, :tag)
      fab!(:child, :tag)
      fab!(:card) { Fabricate(:boards_topic_card, column: source, topic:) }

      let(:params) { super().except(:topic_id).merge(card_id: card.id, constraint_fix: true) }

      before do
        Fabricate(:tag_group, parent_tag_id: parent.id, tags: [child])
        group = Fabricate(:tag_group, tags: [parent])
        category =
          Fabricate(
            :category,
            category_required_tag_groups: [
              CategoryRequiredTagGroup.new(tag_group: group, min_count: 1),
            ],
          )
        board.update!(category_ids: [category.id], tag_ids: [child.id])
      end

      it "repairs both constraints while keeping the same card" do
        expect(result).to run_successfully
        expect(destination.cards.sole).to eq(card)
        expect(topic.reload.category_id).to eq(board.category_ids.sole)
        expect(topic.tags).to contain_exactly(child, parent)
        expect(Boards::CardHistory.where(card:).sole).to have_attributes(
          action: "card_moved",
          acting_user:,
        )
      end
    end

    context "when the topic has no card on the board" do
      it "records the creation and refreshes the board for its owners" do
        expect(messages.sole.user_ids).to include(board.created_by_id)
        expect(result).to run_successfully
        expect(result[:changed]).to be(true)
        expect(result[:card]).to eq(destination.cards.sole)
        expect(Boards::CardHistory.where(card: result[:card]).sole).to have_attributes(
          action: "card_created",
          acting_user:,
        )
      end
    end

    context "when the card is already in the destination" do
      fab!(:card) { Fabricate(:boards_topic_card, column: destination, topic:) }

      let(:params) { super().merge(constraint_fix: true) }

      it "reports an unchanged placement without broadcasting" do
        expect(messages).to be_empty
        expect(result).to run_successfully
        expect(result[:changed]).to be(false)
        expect(Boards::CardHistory.where(card:)).to be_empty
      end

      it "repairs the topic in place without reordering the card or firing a move" do
        category = Fabricate(:category)
        board.update!(category_ids: [category.id])
        position = card.position

        events = DiscourseEvent.track_events(:boards_card_moved) { result }

        expect(result).to run_successfully
        expect(result[:changed]).to be(true)
        expect(topic.reload.category).to eq(category)
        expect(card.reload.position).to eq(position)
        expect(events).to be_empty
      end
    end

    context "when the card moves again before the caller commits" do
      fab!(:card) { Fabricate(:boards_card, column: source) }

      let(:params) { super().except(:topic_id).merge(card_id: card.id) }

      it "skips the event for the superseded move" do
        events =
          DiscourseEvent.track_events(:boards_card_moved) do
            Boards::Card.transaction(requires_new: true) do
              expect(result).to run_successfully
              card.reload.update!(column: source)
            end
          end

        expect(events).to be_empty
      end
    end
  end
end
