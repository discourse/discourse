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

    context "when a board editor was silenced after their guardian was created" do
      fab!(:acting_user, :user)

      before do
        Fabricate(
          :access_control_list_with_users,
          target: board,
          permission: "edit",
          users: [acting_user],
        )
      end

      it "rejects the move after checking the actor again under the lock" do
        expect(dependencies[:guardian].can_write_board?(board)).to be(true)
        User.find(acting_user.id).update_columns(silenced_till: 1.day.from_now)

        expect(result).to fail_a_policy(:can_write_board)
        expect(destination.cards).to be_empty
      end
    end

    context "when the destination belongs to another board" do
      fab!(:other_column, :boards_column)

      let(:params) { super().merge(column_id: other_column.id) }

      it { is_expected.to fail_to_find_a_model(:column) }
    end

    context "when the requested card belongs to another board" do
      fab!(:other_card, :boards_card)

      let(:params) { super().except(:topic_id).merge(card_id: other_card.id) }

      it { is_expected.to fail_to_find_a_model(:requested_card) }
    end

    context "when the requested card points to a deleted topic" do
      fab!(:card) { Fabricate(:boards_topic_card, column: source, topic:) }

      let(:params) { super().except(:topic_id).merge(card_id: card.id) }

      before { topic.update_columns(deleted_at: Time.current) }

      it { is_expected.to fail_to_find_a_model(:topic) }
    end

    context "when the requested topic is a private message the actor can read" do
      fab!(:private_message) { Fabricate(:private_message_topic, user: acting_user) }

      let(:params) { super().merge(topic_id: private_message.id) }

      it { is_expected.to fail_to_find_a_model(:topic) }
    end

    context "when a board editor requests another user's unlisted topic" do
      fab!(:acting_user, :user)

      before do
        topic.update!(visible: false)
        Fabricate(
          :access_control_list_with_users,
          target: board,
          permission: "edit",
          users: [acting_user],
        )
      end

      it { is_expected.to fail_a_policy(:can_discover_topic) }
    end

    context "when several cards match the topic and none is in the destination" do
      fab!(:card) { Fabricate(:boards_topic_card, column: source, topic:) }
      fab!(:other_card) { Fabricate(:boards_topic_card, board:, topic:) }

      it "rejects the ambiguous move" do
        expect(result).to fail_to_find_a_model(:source_card)
        expect(destination.cards).to be_empty
        expect(board.cards.where(topic:)).to contain_exactly(card, other_card)
      end

      it "moves the selected card when given its ID" do
        params.delete(:topic_id)
        params[:card_id] = card.id

        expect(result).to run_successfully
        expect(result[:card]).to eq(card)
        expect(destination.cards).to contain_exactly(card)
      end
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

      it { is_expected.to fail_a_policy(:can_fix_constraints) }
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

    it "returns the topic with its public assignment post after moving an existing card" do
      skip("requires discourse-assign") unless defined?(Assignment)

      assignee = Fabricate(:user)
      group = Fabricate(:group)
      group.add(assignee)
      SiteSetting.assign_enabled = true
      SiteSetting.assign_allowed_on_groups = group.id
      SiteSetting.assigns_public = true
      destination.update!(move_to_assigned: assignee.username)
      card = Fabricate(:boards_topic_card, column: source, topic:)

      post_number = topic.highest_post_number + 1

      expect(result).to run_successfully
      expect(result[:card]).to eq(card)
      expect(topic.reload.posts.find_by(post_number:)).to have_attributes(
        action_code: "assigned",
        post_type: Post.types[:small_action],
      )
      expect(result[:card].topic.highest_post_number).to eq(topic.highest_post_number)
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
        expect(result).to fail_with_exception(Discourse::InvalidParameters)
        expect(result["result.try.default"].exception.message).to include(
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
      fab!(:other_board_card) { Fabricate(:boards_topic_card, topic:) }

      it "creates a card even if the topic has a card on another board" do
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
      fab!(:other_card) { Fabricate(:boards_topic_card, column: source, topic:) }

      let(:params) { super().merge(constraint_fix: true) }

      it "prefers the destination card and reports an unchanged placement without broadcasting" do
        expect(messages).to be_empty
        expect(result).to run_successfully
        expect(result[:card]).to eq(card)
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

    context "when a tagged destination still contains a card outside the retention limit" do
      fab!(:tag)
      fab!(:topic) { Fabricate(:topic_with_op, tags: [tag], bumped_at: 1.day.ago) }
      fab!(:older_topic) { Fabricate(:topic_with_op, tags: [tag], bumped_at: 2.days.ago) }
      fab!(:card) { Fabricate(:boards_topic_card, column: destination, topic:) }
      fab!(:older_card) { Fabricate(:boards_topic_card, column: destination, topic: older_topic) }

      let(:messages) do
        MessageBus.track_publish do
          stub_const(Boards::TopicSync, :MAX_CARDS_PER_COLUMN, 1) { result }
        end
      end

      before { destination.update!(tag:) }

      it "replays a valid placement without pruning the older card or publishing any messages" do
        expect(messages).to be_empty
        expect(result).to run_successfully
        expect(result[:changed]).to be(false)
        expect(destination.cards).to contain_exactly(card, older_card)
      end

      it "rejects a replay of the stale placement without publishing any messages" do
        params[:topic_id] = older_topic.id

        expect(messages).to be_empty
        expect(result).to fail_with_exception(Discourse::InvalidParameters)
        expect(destination.cards).to contain_exactly(card, older_card)
      end
    end

    context "when a floater is already in the destination" do
      fab!(:card) { Fabricate(:boards_card, column: destination) }
      fab!(:tag)

      let(:params) { super().except(:topic_id).merge(card_id: card.id) }

      before { destination.update!(tag:) }

      it "adds the column tag without moving the card" do
        position = card.position

        events = DiscourseEvent.track_events(:boards_card_moved) { result }

        expect(result).to run_successfully
        expect(result[:changed]).to be(true)
        expect(result[:card]).to eq(card)
        expect(card.reload).to have_attributes(position:, tag_ids: [tag.id])
        expect(events).to be_empty
      end

      it "reports an unchanged placement when the floater already has the column tag" do
        card.update!(tag_ids: [tag.id])

        expect(messages).to be_empty
        expect(result).to run_successfully
        expect(result[:changed]).to be(false)
      end
    end

    context "when moving a floater inside a caller transaction" do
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

      it "keeps the card payload off the board channel when the caller clears access grants" do
        published =
          MessageBus.track_publish(channel) do
            Boards::Card.transaction(requires_new: true) do
              expect(result).to run_successfully
              board.access_control_lists.delete_all
            end
          end

        expect(card.reload.column).to eq(destination)
        expect(published).to be_empty
      end
    end
  end
end
