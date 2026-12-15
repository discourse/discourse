# frozen_string_literal: true

RSpec.describe Boards::MoveCardToColumn do
  describe described_class::Contract, type: :model do
    subject(:contract) { described_class.new(board_id: 1, column_id: 2, topic_id: 3) }

    it { is_expected.to validate_presence_of(:board_id) }
    it { is_expected.to validate_presence_of(:column_id) }
    it { is_expected.to allow_values(1, "1").for(:board_id) }
    it { is_expected.not_to allow_values(0, -1, "1.5", "1x").for(:board_id) }
    it { is_expected.not_to allow_value("2x").for(:column_id) }
    it { is_expected.not_to allow_value("3x").for(:topic_id) }

    it "requires a source ID" do
      contract.topic_id = nil

      expect(contract).not_to be_valid
      expect(contract.errors[:base]).to contain_exactly(
        I18n.t("boards.errors.move_card_source_required"),
      )
    end

    it "rejects a card ID together with a topic ID" do
      contract.card_id = 4

      expect(contract).not_to be_valid
      expect(contract.errors[:base]).to contain_exactly(
        I18n.t("boards.errors.move_card_source_required"),
      )
    end

    context "with a card ID as the source" do
      subject(:contract) { described_class.new(board_id: 1, column_id: 2, card_id: 3) }

      it { is_expected.to allow_value("3").for(:card_id) }
      it { is_expected.not_to allow_value("3x").for(:card_id) }
    end
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:acting_user, :admin)
    fab!(:board, :boards_board)
    fab!(:destination) { Fabricate(:boards_column, board:) }
    fab!(:topic, :topic_with_op)

    let(:params) { { board_id: board.id, column_id: destination.id, topic_id: topic.id } }
    let(:dependencies) { { guardian: acting_user.guardian } }
    let(:channel) { "/boards/#{board.id}" }
    let(:messages) { MessageBus.track_publish(channel) { result } }

    before { enable_current_plugin }

    context "without a valid source" do
      let(:params) { super().except(:topic_id) }

      it { is_expected.to fail_a_contract }
    end

    context "when the board is unreadable" do
      fab!(:acting_user, :user)

      it { is_expected.to fail_to_find_a_model(:board) }
    end

    context "when the actor has read access only" do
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

    context "when the destination column belongs to another board" do
      fab!(:other_column, :boards_column)

      let(:params) { super().merge(column_id: other_column.id) }

      it { is_expected.to fail_to_find_a_model(:column) }
    end

    context "when the requested card belongs to another board" do
      fab!(:other_card, :boards_card)

      let(:params) { super().except(:topic_id).merge(card_id: other_card.id) }

      it { is_expected.to fail_to_find_a_model(:requested_card) }
    end

    context "when the requested card points to an unlisted topic the actor cannot discover" do
      fab!(:acting_user, :user)
      fab!(:source) { Fabricate(:boards_column, board:) }
      fab!(:unlisted_topic) { Fabricate(:topic, visible: false) }
      fab!(:card) { Fabricate(:boards_topic_card, board:, column: source, topic: unlisted_topic) }

      let(:params) { super().except(:topic_id).merge(card_id: card.id) }

      before do
        Fabricate(
          :access_control_list_with_users,
          target: board,
          permission: "edit",
          users: [acting_user],
        )
      end

      it { is_expected.to fail_a_policy(:can_see_topic) }
    end

    context "when the requested card points to a deleted topic" do
      fab!(:source) { Fabricate(:boards_column, board:) }
      fab!(:card) { Fabricate(:boards_topic_card, board:, column: source, topic:) }

      let(:params) { super().except(:topic_id).merge(card_id: card.id) }

      before { topic.update_columns(deleted_at: Time.current) }

      it { is_expected.to fail_a_policy(:can_see_topic) }
    end

    context "when a board writer requests someone else's unlisted topic by ID" do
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

      it "rejects the topic without creating a card" do
        aggregate_failures do
          expect(result).to fail_a_policy(:can_see_topic)
          expect(board.cards.where(topic:)).to be_empty
        end
      end
    end

    context "when the topic ID refers to a private message the actor can read" do
      fab!(:acting_user, :user)
      fab!(:private_message) { Fabricate(:private_message_topic, user: acting_user) }

      let(:params) { super().merge(topic_id: private_message.id) }

      before do
        Fabricate(
          :access_control_list_with_users,
          target: board,
          permission: "edit",
          users: [acting_user],
        )
      end

      it "rejects the private message without creating a card" do
        aggregate_failures do
          expect(result).to fail_a_policy(:can_see_topic)
          expect(board.cards.where(topic: private_message)).to be_empty
        end
      end
    end

    context "when the topic has multiple source cards on the board" do
      fab!(:first_source) { Fabricate(:boards_column, board:) }
      fab!(:second_source) { Fabricate(:boards_column, board:) }
      fab!(:first_card) { Fabricate(:boards_topic_card, board:, column: first_source, topic:) }
      fab!(:second_card) { Fabricate(:boards_topic_card, board:, column: second_source, topic:) }

      it { is_expected.to fail_to_find_a_model(:source_card) }
    end

    context "when the actor cannot apply a required category fix" do
      fab!(:acting_user, :user)
      fab!(:private_category) { Fabricate(:private_category, group: Fabricate(:group)) }

      let(:params) { super().merge(constraint_fix: true) }

      before do
        Fabricate(
          :access_control_list_with_users,
          target: board,
          permission: "edit",
          users: [acting_user],
        )
        board.update!(category_ids: [private_category.id])
      end

      it { is_expected.to fail_a_policy(:can_fix_constraints) }
    end

    context "with a required category fix enabled" do
      fab!(:required_category, :category)

      let(:params) { super().merge(constraint_fix: true) }

      before { board.update!(category_ids: [required_category.id]) }

      it "places the topic after fixing its category" do
        expect(result).to run_successfully
        expect(topic.reload.category).to eq(required_category)
        expect(destination.cards.sole.topic).to eq(topic)
      end
    end

    context "when the column's configured category conflicts with the board's allowed category" do
      fab!(:configured_category, :category)
      fab!(:source) { Fabricate(:boards_column, board:) }
      fab!(:card) { Fabricate(:boards_topic_card, board:, column: source, topic:) }

      let(:params) { super().except(:topic_id).merge(card_id: card.id, constraint_fix: true) }

      before do
        board.update!(category_ids: [topic.category_id])
        destination.update!(move_to_category: configured_category)
      end

      it "moves the existing card and keeps the topic in its board-compatible category" do
        original_category_id = topic.category_id

        expect(result).to run_successfully
        expect(destination.cards.sole).to eq(card)
        expect(topic.reload.category_id).to eq(original_category_id)
      end

      context "when the topic predates its current category's required tags" do
        fab!(:acting_user, :trust_level_2)
        fab!(:current_category, :category)
        fab!(:topic) { Fabricate(:topic_with_op, category: current_category, user: acting_user) }
        fab!(:card) { Fabricate(:boards_topic_card, board:, column: source, topic:) }

        before do
          SiteSetting.tagging_enabled = true
          current_category.update!(minimum_required_tags: 1)
          Fabricate(
            :access_control_list_with_users,
            target: board,
            permission: "edit",
            users: [acting_user],
          )
        end

        it "moves the card while keeping the topic's category and tags" do
          expect(result).to run_successfully
          expect(destination.cards.sole).to eq(card)
          expect(topic.reload.category).to eq(current_category)
          expect(topic.tags).to be_empty
        end
      end

      context "when an editor cannot change the topic and its current category is offered second" do
        fab!(:acting_user, :trust_level_2)
        fab!(:current_category, :category)
        fab!(:other_category, :category)
        fab!(:topic) { Fabricate(:topic_with_op, category: current_category) }
        fab!(:card) { Fabricate(:boards_topic_card, board:, column: source, topic:) }

        before do
          Fabricate(
            :access_control_list_with_users,
            target: board,
            permission: "edit",
            users: [acting_user],
          )
          board.update!(category_ids: [other_category.id, current_category.id])
        end

        it "moves the card without changing the topic's allowed category" do
          expect(acting_user.guardian.can_edit?(topic)).to be(false)

          expect(result).to run_successfully
          expect(destination.cards.sole).to eq(card)
          expect(topic.reload.category).to eq(current_category)
        end
      end
    end

    context "when the first category offered for a category-only fix requires more tags" do
      fab!(:acting_user, :trust_level_2)
      fab!(:existing_tag, :tag)
      fab!(:topic) { Fabricate(:topic_with_op, user: acting_user, tags: [existing_tag]) }
      fab!(:first_category) { Fabricate(:category, minimum_required_tags: 2) }
      fab!(:second_category, :category)
      fab!(:source) { Fabricate(:boards_column, board:) }
      fab!(:card) { Fabricate(:boards_topic_card, board:, column: source, topic:) }

      let(:params) { super().except(:topic_id).merge(card_id: card.id, constraint_fix: true) }

      before do
        SiteSetting.tagging_enabled = true
        Fabricate(
          :access_control_list_with_users,
          target: board,
          permission: "edit",
          users: [acting_user],
        )
        board.update!(category_ids: [first_category.id, second_category.id])
      end

      it "moves the topic to the next category using its existing tags" do
        expect(result).to run_successfully
        expect(destination.cards.sole).to eq(card)
        expect(topic.reload.category).to eq(second_category)
        expect(topic.tags).to contain_exactly(existing_tag)
      end
    end

    context "when the first category offered for a category-only fix filters out the column tag" do
      fab!(:restricted_tag, :tag)
      fab!(:column_tag, :tag)
      fab!(:first_category) do
        Fabricate(:category, allowed_tags: [restricted_tag.name], allow_global_tags: false)
      end
      fab!(:second_category, :category)
      fab!(:source) { Fabricate(:boards_column, board:) }
      fab!(:card) { Fabricate(:boards_topic_card, board:, column: source, topic:) }

      let(:params) { super().except(:topic_id).merge(card_id: card.id, constraint_fix: true) }

      before do
        SiteSetting.tagging_enabled = true
        board.update!(category_ids: [first_category.id, second_category.id])
        destination.update!(tag: column_tag)
      end

      it "picks the category that retains the column tag when an admin makes the move" do
        expect(result).to run_successfully
        expect(destination.cards.sole).to eq(card)
        expect(topic.reload.category).to eq(second_category)
        expect(topic.tags).to contain_exactly(column_tag)
      end
    end

    context "when a category repair keeps the required tag of a sibling column" do
      fab!(:target_category, :category)
      fab!(:parent_tag, :tag)
      fab!(:child_tag, :tag)
      fab!(:parent_column) { Fabricate(:boards_column, board:, tag: parent_tag) }

      let(:params) { super().merge(constraint_fix: true) }

      before do
        SiteSetting.tagging_enabled = true
        Fabricate(:tag_group, tags: [child_tag], parent_tag_id: parent_tag.id)
        board.update!(category_ids: [target_category.id], tag_ids: [parent_tag.id])
        destination.update!(tag: child_tag)
      end

      it "repairs the category while placing the topic with both tags" do
        expect(result).to run_successfully
        expect(destination.cards.sole.topic).to eq(topic)
        expect(topic.reload.category).to eq(target_category)
        expect(topic.tags).to contain_exactly(parent_tag, child_tag)
      end
    end

    context "when the destination tag has mutually exclusive implicit parents" do
      fab!(:first_parent) { Fabricate(:tag, name: "first-parent") }
      fab!(:second_parent) { Fabricate(:tag, name: "second-parent") }
      fab!(:child_tag, :tag)
      fab!(:source) { Fabricate(:boards_column, board:) }
      fab!(:card) { Fabricate(:boards_topic_card, board:, column: source, topic:) }

      let(:params) { super().except(:topic_id).merge(card_id: card.id, constraint_fix: true) }

      before do
        SiteSetting.tagging_enabled = true
        Fabricate(:tag_group, tags: [first_parent, second_parent], one_per_topic: true)
        Fabricate(:tag_group, tags: [child_tag], parent_tag_id: first_parent.id)
        Fabricate(:tag_group, tags: [child_tag], parent_tag_id: second_parent.id)
        board.update!(tag_ids: [first_parent.id, second_parent.id])
        destination.update!(tag: child_tag)
      end

      it "moves the existing card after selecting one parent explicitly" do
        expect(result).to run_successfully
        expect(destination.cards.sole).to eq(card)
        expect(topic.reload.tags).to contain_exactly(child_tag, first_parent)
      end

      context "when the board's only allowed parent also tags a sibling column" do
        fab!(:source_tag, :tag)
        fab!(:parent_column) { Fabricate(:boards_column, board:, tag: first_parent) }
        fab!(:parent_card) { Fabricate(:boards_topic_card, board:, column: parent_column, topic:) }

        before do
          source.update!(tag: source_tag)
          topic.update!(tags: [source_tag, first_parent])
          board.update!(tag_ids: [first_parent.id])
        end

        it "retains the required parent and preserves both cards" do
          expect(result).to run_successfully

          Boards::TopicSync.backfill_board(board)

          expect(destination.cards.sole).to eq(card)
          expect(parent_column.cards.sole).to eq(parent_card)
          expect(topic.reload.tags).to contain_exactly(child_tag, first_parent)
        end
      end

      context "when repair replaces a sibling column's parent tag with the board's allowed parent" do
        fab!(:source_tag, :tag)
        fab!(:parent_column) { Fabricate(:boards_column, board:, tag: first_parent) }
        fab!(:parent_card) { Fabricate(:boards_topic_card, board:, column: parent_column, topic:) }

        before do
          source.update!(tag: source_tag)
          topic.update!(tags: [source_tag, first_parent])
          board.update!(tag_ids: [second_parent.id])
        end

        it "moves the original card and removes the card for the replaced parent" do
          expect(parent_column.cards).to contain_exactly(parent_card)
          expect(result).to run_successfully
          expect(topic.reload.tags).to contain_exactly(child_tag, second_parent)

          Boards::TopicSync.backfill_board(board)

          expect(destination.cards.sole).to eq(card)
          expect(parent_column.cards.reload).to be_empty
        end
      end
    end

    context "when a board tag must replace a sibling column tag in the same group" do
      fab!(:queued_tag) { Fabricate(:tag, name: "queued") }
      fab!(:reviewed_tag) { Fabricate(:tag, name: "reviewed") }
      fab!(:unrelated_tag, :tag)
      fab!(:status_group) do
        Fabricate(:tag_group, tags: [queued_tag, reviewed_tag], one_per_topic: true)
      end
      fab!(:source) { Fabricate(:boards_column, board:, tag: queued_tag) }
      fab!(:card) { Fabricate(:boards_topic_card, board:, column: source, topic:) }
      fab!(:destination_card) { Fabricate(:boards_card, board:, column: destination) }

      let(:params) { super().except(:topic_id).merge(card_id: card.id, constraint_fix: true) }

      before do
        SiteSetting.tagging_enabled = true
        topic.update!(tags: [queued_tag, unrelated_tag])
        board.update!(tag_ids: [queued_tag.id, reviewed_tag.id])
      end

      it "moves the existing card and swaps the status tags in a single update" do
        events = DiscourseEvent.track_events(:topic_tags_changed) { result }

        expect(result).to run_successfully
        expect(result[:card]).to eq(card)
        expect(destination.cards.order(:position)).to eq([destination_card, card])
        expect(topic.reload.tags).to contain_exactly(reviewed_tag, unrelated_tag)
        expect(events).to contain_exactly(
          a_hash_including(
            params: [
              topic,
              {
                old_tag_names: contain_exactly(queued_tag.name, unrelated_tag.name),
                new_tag_names: contain_exactly(reviewed_tag.name, unrelated_tag.name),
                user: acting_user,
              },
            ],
          ),
        )
      end
    end

    context "when the first allowed category cannot satisfy the board's tag constraint" do
      fab!(:required_tag, :tag)
      fab!(:other_tag, :tag)
      fab!(:first_category) { Fabricate(:category, allowed_tags: [other_tag.name]) }
      fab!(:second_category) { Fabricate(:category, allowed_tags: [required_tag.name]) }

      let(:params) { super().merge(constraint_fix: true) }

      before do
        SiteSetting.tagging_enabled = true
        board.update!(
          category_ids: [first_category.id, second_category.id],
          tag_ids: [required_tag.id],
        )
      end

      it "places the topic in the first category compatible with the required tag" do
        expect(result).to run_successfully
        expect(destination.cards.sole.topic).to eq(topic)
        expect(topic.reload.category).to eq(second_category)
        expect(topic.tags).to contain_exactly(required_tag)
      end
    end

    context "when the source column's tag is required by the topic's category" do
      fab!(:acting_user, :trust_level_2)
      fab!(:queued_tag) { Fabricate(:tag, name: "queued") }
      fab!(:ineligible_tag) { Fabricate(:tag, name: "first-replacement") }
      fab!(:eligible_tag) { Fabricate(:tag, name: "valid-replacement") }
      fab!(:required_group) { Fabricate(:tag_group, tags: [queued_tag, eligible_tag]) }
      fab!(:category) do
        Fabricate(
          :category,
          category_required_tag_groups: [
            CategoryRequiredTagGroup.new(tag_group: required_group, min_count: 1),
          ],
        )
      end
      fab!(:topic) { Fabricate(:topic_with_op, user: acting_user, category:, tags: [queued_tag]) }
      fab!(:source) { Fabricate(:boards_column, board:, tag: queued_tag) }
      fab!(:card) { Fabricate(:boards_topic_card, board:, column: source, topic:) }

      let(:params) { super().except(:topic_id).merge(card_id: card.id, constraint_fix: true) }

      before do
        SiteSetting.tagging_enabled = true
        Fabricate(
          :access_control_list_with_users,
          target: board,
          permission: "edit",
          users: [acting_user],
        )
        board.update!(tag_ids: [queued_tag.id, ineligible_tag.id, eligible_tag.id])
      end

      it "chooses a replacement that still satisfies the category and moves the same card" do
        expect(result).to run_successfully
        expect(destination.cards.sole).to eq(card)
        expect(topic.reload.tags).to contain_exactly(eligible_tag)
      end

      it "moves the card when the replacement tag's mandatory parent satisfies the category" do
        child_tag = Fabricate(:tag)
        Fabricate(:tag_group, parent_tag_id: eligible_tag.id, tags: [child_tag])
        board.update!(tag_ids: [queued_tag.id, child_tag.id])

        expect(result).to run_successfully
        expect(destination.cards.sole).to eq(card)
        expect(topic.reload.category).to eq(category)
        expect(topic.tags).to contain_exactly(child_tag, eligible_tag)
      end
    end

    context "when tag repair preserves an existing implicit parent outside the category's allowed tags" do
      fab!(:acting_user, :trust_level_2)
      fab!(:child_tag, :tag)
      fab!(:parent_tag, :tag)
      fab!(:repair_tag, :tag)
      fab!(:child_group) { Fabricate(:tag_group, parent_tag_id: parent_tag.id, tags: [child_tag]) }
      fab!(:category) do
        Fabricate(
          :category,
          allowed_tag_groups: [child_group.name],
          allowed_tags: [repair_tag.name],
          allow_global_tags: false,
        )
      end
      fab!(:topic) { Fabricate(:topic_with_op, user: acting_user, category:) }
      fab!(:source) { Fabricate(:boards_column, board:) }
      fab!(:card) { Fabricate(:boards_topic_card, board:, column: source, topic:) }

      let(:params) { super().except(:topic_id).merge(card_id: card.id, constraint_fix: true) }

      before do
        SiteSetting.tagging_enabled = true
        Fabricate(
          :access_control_list_with_users,
          target: board,
          permission: "edit",
          users: [acting_user],
        )
        DiscourseTagging.tag_topic_by_names(topic, acting_user.guardian, [child_tag.name])
        board.update!(category_ids: [category.id], tag_ids: [repair_tag.id])
      end

      it "moves the card and adds the repair tag without losing the parent or changing category" do
        expect(topic.reload.tags).to contain_exactly(child_tag, parent_tag)

        expect(result).to run_successfully
        expect(destination.cards.sole).to eq(card)
        expect(topic.reload.category).to eq(category)
        expect(topic.tags).to contain_exactly(child_tag, parent_tag, repair_tag)
      end
    end

    context "when the required destination category requires the board repair tag" do
      fab!(:acting_user, :trust_level_2)
      fab!(:topic) { Fabricate(:topic_with_op, user: acting_user) }
      fab!(:required_tag, :tag)
      fab!(:required_group) { Fabricate(:tag_group, tags: [required_tag]) }
      fab!(:required_category) do
        Fabricate(
          :category,
          category_required_tag_groups: [
            CategoryRequiredTagGroup.new(tag_group: required_group, min_count: 1),
          ],
        )
      end
      fab!(:source) { Fabricate(:boards_column, board:) }
      fab!(:card) { Fabricate(:boards_topic_card, board:, column: source, topic:) }

      let(:params) { super().except(:topic_id).merge(card_id: card.id, constraint_fix: true) }

      before do
        SiteSetting.tagging_enabled = true
        Fabricate(
          :access_control_list_with_users,
          target: board,
          permission: "edit",
          users: [acting_user],
        )
        board.update!(category_ids: [required_category.id], tag_ids: [required_tag.id])
      end

      it "applies the category change with its required tag and moves the same card" do
        expect(result).to run_successfully
        expect(destination.cards.sole).to eq(card)
        expect(topic.reload.category).to eq(required_category)
        expect(topic.tags).to contain_exactly(required_tag)
      end

      it "applies the category change when the repair tag's parent is required" do
        child_tag = Fabricate(:tag)
        Fabricate(:tag_group, parent_tag_id: required_tag.id, tags: [child_tag])
        board.update!(tag_ids: [child_tag.id])

        expect(result).to run_successfully
        expect(destination.cards.sole).to eq(card)
        expect(topic.reload.category).to eq(required_category)
        expect(topic.tags).to contain_exactly(child_tag, required_tag)
      end

      it "repairs only the category when the column tag's parent satisfies it" do
        child_tag = Fabricate(:tag)
        Fabricate(:tag_group, parent_tag_id: required_tag.id, tags: [child_tag])
        board.update!(tag_ids: [child_tag.id])
        destination.update!(tag: child_tag)

        expect(result).to run_successfully
        expect(destination.cards.sole).to eq(card)
        expect(topic.reload.category).to eq(required_category)
        expect(topic.tags).to contain_exactly(child_tag, required_tag)
      end

      it "repairs the category when the column tag's read-only parent satisfies the board" do
        child_tag = Fabricate(:tag)
        required_group.update!(permissions: { "everyone" => :readonly, "staff" => :full })
        Fabricate(:tag_group, parent_tag_id: required_tag.id, tags: [child_tag])
        destination.update!(tag: child_tag)

        expect(result).to run_successfully
        expect(destination.cards.sole).to eq(card)
        expect(topic.reload.category).to eq(required_category)
        expect(topic.tags).to contain_exactly(child_tag, required_tag)
      end
    end

    context "when the destination and repair tags would exceed the topic tag limit" do
      fab!(:destination_tag) { Fabricate(:tag, name: "first-column-tag") }
      fab!(:repair_tag) { Fabricate(:tag, name: "second-board-tag") }
      fab!(:unrelated_tag) { Fabricate(:tag, name: "unrelated-existing-tag") }
      fab!(:source_tag, :tag)
      fab!(:source) { Fabricate(:boards_column, board:, tag: source_tag) }
      fab!(:card) { Fabricate(:boards_topic_card, board:, column: source, topic:) }

      let(:params) { super().except(:topic_id).merge(card_id: card.id, constraint_fix: true) }

      before do
        SiteSetting.tagging_enabled = true
        SiteSetting.max_tags_per_topic = 2
        topic.update!(tags: [source_tag, unrelated_tag])
        destination.update!(tag: destination_tag)
        board.update!(tag_ids: [source_tag.id, repair_tag.id])
      end

      it "rejects the move and preserves the card's column and the topic's existing tags" do
        aggregate_failures do
          expect(result).to fail_to_find_a_model(:card)
          expect(card.reload.column).to eq(source)
          expect(topic.reload.tags).to contain_exactly(source_tag, unrelated_tag)
          expect(Boards::CardHistory.where(card:)).to be_empty
        end
      end

      context "when a later repair tag fits the limit" do
        fab!(:dependent_tag) { Fabricate(:tag, name: "a-dependent") }
        fab!(:eligible_tag) { Fabricate(:tag, name: "b-eligible") }

        before do
          SiteSetting.max_tags_per_topic = 3
          Fabricate(:tag_group, parent_tag_id: source_tag.id, tags: [dependent_tag])
          board.update!(tag_ids: [dependent_tag.id, eligible_tag.id])
        end

        it "chooses the repair tag that fits after resolving the destination tags" do
          expect(result).to run_successfully
          expect(destination.cards.sole).to eq(card)
          expect(topic.reload.tags).to contain_exactly(unrelated_tag, destination_tag, eligible_tag)
        end
      end
    end

    context "when the configured destination category requires the column tag" do
      fab!(:acting_user, :trust_level_2)
      fab!(:topic) { Fabricate(:topic_with_op, user: acting_user) }
      fab!(:destination_tag, :tag)
      fab!(:required_group) { Fabricate(:tag_group, tags: [destination_tag]) }
      fab!(:destination_category) do
        Fabricate(
          :category,
          category_required_tag_groups: [
            CategoryRequiredTagGroup.new(tag_group: required_group, min_count: 1),
          ],
        )
      end
      fab!(:source) { Fabricate(:boards_column, board:) }
      fab!(:card) { Fabricate(:boards_topic_card, board:, column: source, topic:) }

      let(:params) { super().except(:topic_id).merge(card_id: card.id) }

      before do
        SiteSetting.tagging_enabled = true
        Fabricate(
          :access_control_list_with_users,
          target: board,
          permission: "edit",
          users: [acting_user],
        )
        destination.update!(move_to_category: destination_category, tag: destination_tag)
      end

      it "applies both column settings and preserves the card" do
        expect(result).to run_successfully
        expect(destination.cards.sole).to eq(card)
        expect(topic.reload.category).to eq(destination_category)
        expect(topic.tags).to contain_exactly(destination_tag)
      end

      it "applies both settings when the column tag's parent satisfies the category" do
        child_tag = Fabricate(:tag)
        Fabricate(:tag_group, parent_tag_id: destination_tag.id, tags: [child_tag])
        destination.update!(tag: child_tag)

        expect(result).to run_successfully
        expect(destination.cards.sole).to eq(card)
        expect(topic.reload.category).to eq(destination_category)
        expect(topic.tags).to contain_exactly(child_tag, destination_tag)
      end

      it "moves the card without repair when the column tag's parent satisfies the board" do
        child_tag = Fabricate(:tag)
        Fabricate(:tag_group, parent_tag_id: destination_tag.id, tags: [child_tag])
        board.update!(tag_ids: [destination_tag.id])
        destination.update!(tag: child_tag)

        expect(result).to run_successfully
        expect(destination.cards.sole).to eq(card)
        expect(topic.reload.category).to eq(destination_category)
        expect(topic.tags).to contain_exactly(child_tag, destination_tag)
      end

      it "allows the tag writer to add a read-only mandatory parent" do
        child_tag = Fabricate(:tag)
        required_group.update!(permissions: { "everyone" => :readonly, "staff" => :full })
        Fabricate(:tag_group, parent_tag_id: destination_tag.id, tags: [child_tag])
        destination.update!(tag: child_tag)

        expect(result).to run_successfully
        expect(destination.cards.sole).to eq(card)
        expect(topic.reload.category).to eq(destination_category)
        expect(topic.tags).to contain_exactly(child_tag, destination_tag)
      end

      it "adds the column tag's mandatory parent in a category that disallows global tags" do
        child_tag = Fabricate(:tag)
        child_group = Fabricate(:tag_group, parent_tag_id: destination_tag.id, tags: [child_tag])
        restricted_category =
          Fabricate(
            :category,
            allowed_tag_groups: [child_group.name],
            allow_global_tags: false,
            minimum_required_tags: 2,
          )
        destination.update!(move_to_category: restricted_category, tag: child_tag)

        expect(result).to run_successfully
        expect(destination.cards.sole).to eq(card)
        expect(topic.reload.category).to eq(restricted_category)
        expect(topic.tags).to contain_exactly(child_tag, destination_tag)
      end

      it "rolls back the placement when the category requires a different tag" do
        original_category_id = topic.category_id
        required_group.update!(tags: [Fabricate(:tag)])

        aggregate_failures do
          expect(result).to fail_to_find_a_model(:card)
          expect(card.reload.column).to eq(source)
          expect(topic.reload.category_id).to eq(original_category_id)
          expect(topic.tags).to be_empty
          expect(Boards::CardHistory.where(card:)).to be_empty
        end
      end
    end

    context "when placement changes the topic to a category hidden from the actor" do
      fab!(:private_category) { Fabricate(:private_category, group: Fabricate(:group)) }

      before do
        SiteSetting.suppress_secured_categories_from_admin = true
        destination.update!(move_to_category: private_category)
      end

      it "rejects the placement and rolls back the category change" do
        original_category_id = topic.category_id

        expect(result).to fail_a_policy(:can_see_topic)
        expect(topic.reload.category_id).to eq(original_category_id)
        expect(destination.cards).to be_empty
      end
    end

    context "when the actor cannot edit a topic that needs its sibling column tag removed" do
      fab!(:acting_user, :user)
      fab!(:sibling_tag, :tag)
      fab!(:sibling_column) { Fabricate(:boards_column, board:, tag: sibling_tag) }

      before do
        SiteSetting.tagging_enabled = true
        Fabricate(
          :access_control_list_with_users,
          target: board,
          permission: "edit",
          users: [acting_user],
        )
        topic.tags << sibling_tag
      end

      it "rolls back the new card when column tag reconciliation fails" do
        expect(result).to fail_to_find_a_model(:card)
        expect(result["result.model.card"]).to have_attributes(
          exception: an_instance_of(Discourse::InvalidAccess),
        )
        expect(destination.cards).to be_empty
        expect(topic.reload.tags).to contain_exactly(sibling_tag)
      end
    end

    context "when a topic the board editor cannot edit already has the destination tag" do
      fab!(:acting_user, :user)
      fab!(:destination_tag, :tag)

      before do
        SiteSetting.tagging_enabled = true
        Fabricate(
          :access_control_list_with_users,
          target: board,
          permission: "edit",
          users: [acting_user],
        )
        topic.update!(tags: [destination_tag])
        destination.update!(tag: destination_tag)
      end

      it "creates a card without changing the topic's tags" do
        expect(result).to run_successfully
        expect(destination.cards.sole.topic).to eq(topic)
        expect(topic.reload.tags).to contain_exactly(destination_tag)
      end
    end

    context "when a topic the board editor cannot edit already has both required tags" do
      fab!(:acting_user, :user)
      fab!(:parent_tag, :tag)
      fab!(:child_tag, :tag)
      fab!(:topic) { Fabricate(:topic_with_op, tags: [parent_tag, child_tag]) }
      fab!(:parent_column) { Fabricate(:boards_column, board:, tag: parent_tag) }

      before do
        SiteSetting.tagging_enabled = true
        Fabricate(:tag_group, tags: [child_tag], parent_tag_id: parent_tag.id)
        Fabricate(
          :access_control_list_with_users,
          target: board,
          permission: "edit",
          users: [acting_user],
        )
        board.update!(category_ids: [topic.category_id])
        destination.update!(tag: child_tag)
      end

      it "creates a card without modifying the topic" do
        expect(board.cards.where(topic:)).to be_empty
        expect(result).to run_successfully
        expect(destination.cards.sole.topic).to eq(topic)
        expect(topic.reload.tags).to contain_exactly(parent_tag, child_tag)
      end
    end

    context "when the destination closes a topic the board editor cannot edit" do
      fab!(:acting_user, :user)

      before do
        Fabricate(
          :access_control_list_with_users,
          target: board,
          permission: "edit",
          users: [acting_user],
        )
        destination.update!(move_to_status: "closed")
      end

      it "rejects the placement and leaves the topic open" do
        aggregate_failures do
          expect(result).to fail_to_find_a_model(:card)
          expect(result["result.model.card"]).to have_attributes(
            exception: an_instance_of(Discourse::InvalidAccess),
          )
          expect(board.cards.where(topic:)).to be_empty
          expect(topic.reload).not_to be_closed
        end
      end

      context "when the topic is already closed" do
        fab!(:topic) { Fabricate(:topic_with_op, closed: true) }

        it "creates a card without editing the topic" do
          expect(acting_user.guardian.can_edit?(topic)).to be(false)

          expect { expect(result).to run_successfully }.not_to change { topic.reload.attributes }

          expect(destination.cards.sole.topic).to eq(topic)
          expect(topic).to be_closed
        end
      end
    end

    context "when a topic the board editor cannot edit is already assigned to the destination assignee" do
      fab!(:acting_user, :user)
      fab!(:assignee, :moderator)

      let(:assignment) { Fabricate(:topic_assignment, topic:, assigned_to: assignee) }

      before do
        skip("requires discourse-assign") unless defined?(Assignment)

        SiteSetting.assign_enabled = true
        Fabricate(
          :access_control_list_with_users,
          target: board,
          permission: "edit",
          users: [acting_user],
        )
        destination.update!(move_to_assigned: assignee.username)
      end

      it "creates a card and keeps the same active assignment" do
        expect(acting_user.guardian.can_edit?(topic)).to be(false)
        expect(assignment).to be_active

        expect { expect(result).to run_successfully }.not_to change { topic.reload.attributes }

        expect(destination.cards.sole.topic).to eq(topic)
        expect(topic.assignment).to eq(assignment)
        expect(assignment.reload).to be_active
      end
    end

    context "when the destination assignee has an inactive assignment with a status" do
      fab!(:assignee, :moderator)
      fab!(:source) { Fabricate(:boards_column, board:) }
      fab!(:card) { Fabricate(:boards_topic_card, board:, column: source, topic:) }

      let(:params) { super().except(:topic_id).merge(card_id: card.id) }
      let(:assignment) do
        Fabricate(
          :topic_assignment,
          topic:,
          assigned_to: assignee,
          active: false,
          status: "In Progress",
          note: "Review the follow-up",
        )
      end

      before do
        skip("requires discourse-assign") unless defined?(Assignment)

        SiteSetting.assign_enabled = true
        SiteSetting.enable_assign_status = true
        destination.update!(move_to_assigned: assignee.username)
      end

      it "moves the card and leaves the topic actively assigned to the configured assignee" do
        expect(assignment).not_to be_active

        expect(result).to run_successfully
        expect(destination.cards.sole).to eq(card)
        expect(topic.reload.assignment).to have_attributes(assigned_to: assignee, active: true)
      end

      context "when the destination reopens the topic and changes its category" do
        fab!(:target_category, :category)

        before do
          SiteSetting.reassign_on_open = true
          topic.update!(closed: true)
          destination.update!(move_to_status: "open", move_to_category: target_category)
        end

        it "restores the original assignment with its note and status" do
          expect(assignment).not_to be_active

          expect(result).to run_successfully
          expect(destination.cards.sole).to eq(card)
          expect(topic.reload.category).to eq(target_category)
          expect(topic).not_to be_closed
          expect(topic.assignment).to have_attributes(
            id: assignment.id,
            assigned_to: assignee,
            active: true,
            status: "In Progress",
            note: "Review the follow-up",
          )
        end

        it "rolls back the reopen when the destination category is hidden from the assignee" do
          original_category = topic.category
          private_category = Fabricate(:private_category, group: Fabricate(:group))
          destination.update!(move_to_category: private_category)
          expect(assignee.guardian.can_see_category?(private_category)).to be(false)
          expect(assignment).not_to be_active

          expect(result).to fail_to_find_a_model(:card)
          expect(result["result.model.card"].exception.message).to eq(
            I18n.t("boards.errors.column_assignment_not_applied"),
          )
          expect(card.reload.column).to eq(source)
          expect(topic.reload.category).to eq(original_category)
          expect(topic).to be_closed
          expect(topic.assignment).to have_attributes(
            id: assignment.id,
            assigned_to: assignee,
            active: false,
            status: "In Progress",
            note: "Review the follow-up",
          )
        end
      end
    end

    context "when the destination tag could not be applied" do
      fab!(:destination_tag, :tag)
      fab!(:source) { Fabricate(:boards_column, board:) }
      fab!(:card) { Fabricate(:boards_topic_card, board:, column: source, topic:) }

      let(:params) { super().except(:topic_id).merge(card_id: card.id) }

      before do
        destination.update!(tag: destination_tag)
        SiteSetting.tagging_enabled = false
      end

      it "rolls back the card move and its history" do
        expect(result).to fail_to_find_a_model(:card)
        expect(result["result.model.card"]).to have_attributes(
          exception:
            an_instance_of(Discourse::InvalidParameters).and(
              have_attributes(message: I18n.t("boards.errors.column_tags_not_applied")),
            ),
        )
        expect(card.reload.column).to eq(source)
        expect(Boards::CardHistory.where(card:)).to be_empty
      end
    end

    context "when the destination configures an assignee during category repair" do
      fab!(:private_category) { Fabricate(:private_category, group: Fabricate(:group)) }
      fab!(:assignment_group, :group)
      fab!(:assignee, :user)
      fab!(:source) { Fabricate(:boards_column, board:) }
      fab!(:card) { Fabricate(:boards_topic_card, board:, column: source, topic:) }

      let(:params) { super().except(:topic_id).merge(card_id: card.id, constraint_fix: true) }

      before do
        skip("requires discourse-assign") unless defined?(Assignment)

        SiteSetting.assign_enabled = true
        SiteSetting.assign_allowed_on_groups = assignment_group.id
        assignment_group.add(assignee)
        board.update!(category_ids: [private_category.id])
        destination.update!(move_to_assigned: assignee.username)
      end

      it "rolls back the card placement and category repair when the assignee cannot see it" do
        original_category = topic.category

        aggregate_failures do
          expect(result).to fail_to_find_a_model(:card)
          expect(result["result.model.card"]).to have_attributes(
            exception:
              an_instance_of(Discourse::InvalidParameters).and(
                have_attributes(message: I18n.t("boards.errors.column_assignment_not_applied")),
              ),
          )
          expect(card.reload.column).to eq(source)
          expect(topic.reload.category).to eq(original_category)
          expect(Assignment.where(target: topic)).to be_empty
          expect(Boards::CardHistory.where(card:)).to be_empty
        end
      end

      context "when the assignee already has an active assignment" do
        let(:assignment) { Fabricate(:topic_assignment, topic:, assigned_to: assignee) }

        it "rechecks access to the new category and preserves the original assignment" do
          original_category = topic.category
          expect(assignment).to be_active

          expect(result).to fail_to_find_a_model(:card)
          expect(result["result.model.card"].exception.message).to eq(
            I18n.t("boards.errors.column_assignment_not_applied"),
          )
          expect(card.reload.column).to eq(source)
          expect(topic.reload.category).to eq(original_category)
          expect(topic.assignment).to eq(assignment)
          expect(assignment.reload).to be_active
        end
      end

      context "when another allowed category is visible to the destination assignee" do
        fab!(:alternative_category, :category)

        before { board.update!(category_ids: [private_category.id, alternative_category.id]) }

        it "moves the existing card to the visible category and assigns the topic" do
          expect(result).to run_successfully
          expect(destination.cards.sole).to eq(card)
          expect(topic.reload.category).to eq(alternative_category)
          expect(topic.assignment).to have_attributes(assigned_to: assignee, active: true)
        end
      end

      context "when the assigned card is already in the destination" do
        fab!(:card) { Fabricate(:boards_topic_card, board:, column: destination, topic:) }

        let(:assignment) { Fabricate(:topic_assignment, topic:, assigned_to: assignee) }

        before { destination.update!(move_to_category: private_category) }

        it "rejects the category repair and preserves the existing card and assignment" do
          original_category = topic.category
          original_position = card.position
          expect(assignment).to be_active

          aggregate_failures do
            expect(result).to fail_with_exception(Discourse::InvalidParameters)
            expect(topic.reload.category).to eq(original_category)
            expect(destination.cards.sole).to eq(card)
            expect(card.reload.position).to eq(original_position)
            expect(topic.assignment).to eq(assignment)
            expect(assignment.reload).to be_active
            expect(Boards::CardHistory.where(card:)).to be_empty
          end
        end

        it "preserves assignment details when the assignee can access the repaired category" do
          SiteSetting.enable_assign_status = true
          private_category.groups.sole.add(assignee)
          existing_assignment =
            Fabricate(
              :topic_assignment,
              topic:,
              assigned_to: assignee,
              status: "In Progress",
              note: "Review the follow-up",
            )
          original_position = card.position

          expect(result).to run_successfully
          expect(topic.reload.category).to eq(private_category)
          expect(destination.cards.sole).to eq(card)
          expect(card.reload.position).to eq(original_position)
          expect(topic.assignment).to have_attributes(
            id: existing_assignment.id,
            assigned_to: assignee,
            active: true,
            status: "In Progress",
            note: "Review the follow-up",
          )
        end
      end
    end

    context "when a category revision would auto-assign a topic in an unassigning column" do
      fab!(:topic) do
        Fabricate(:post, user: acting_user, raw: "I've added this to my list for next week.").topic
      end
      fab!(:target_category, :category)
      fab!(:source) { Fabricate(:boards_column, board:) }
      fab!(:card) { Fabricate(:boards_topic_card, board:, column: source, topic:) }

      let(:params) { super().except(:topic_id).merge(card_id: card.id) }

      before do
        skip("requires discourse-assign") unless defined?(Assignment)

        SiteSetting.assign_enabled = true
        SiteSetting.assigns_by_staff_mention = true
        SiteSetting.assign_self_regex = "\\bmy list\\b"
        destination.update!(move_to_category: target_category, move_to_assigned: "nobody")
      end

      it "moves the card to the new category and leaves the topic unassigned" do
        expect(Assignment.active.where(topic:)).to be_empty

        expect(result).to run_successfully
        expect(destination.cards.sole).to eq(card)
        expect(topic.reload.category).to eq(target_category)
        expect(Assignment.active.where(topic:)).to be_empty
      end
    end

    context "when reopening a topic with an inactive reply assignment in an unassigning column" do
      fab!(:topic) { Fabricate(:topic_with_op, closed: true) }
      fab!(:reply) { Fabricate(:post, topic:) }
      fab!(:source) { Fabricate(:boards_column, board:) }
      fab!(:card) { Fabricate(:boards_topic_card, board:, column: source, topic:) }

      let(:params) { super().except(:topic_id).merge(card_id: card.id) }
      let(:assignment) do
        Fabricate(:post_assignment, post: reply, assigned_to: acting_user, active: false)
      end

      before do
        skip("requires discourse-assign") unless defined?(Assignment)

        SiteSetting.assign_enabled = true
        SiteSetting.reassign_on_open = true
        destination.update!(move_to_status: "open", move_to_assigned: "nobody")
      end

      it "opens the topic and moves the same card without restoring assignments" do
        expect(assignment).not_to be_active

        expect_not_enqueued_with(
          job: :assign_notification,
          args: {
            assignment_id: assignment.id,
          },
        ) { expect(result).to run_successfully }

        expect(destination.cards.sole).to eq(card)
        expect(topic.reload).not_to be_closed
        expect(Assignment.where(topic:)).to be_empty
      end

      it "removes an inactive reply assignment to a deleted group" do
        group = Fabricate(:group)
        orphaned_assignment =
          Fabricate(:post_assignment, post: reply, assigned_to: group, active: false)
        group.destroy!
        expect(orphaned_assignment.reload.assigned_to).to be_nil

        expect(result).to run_successfully
        expect(destination.cards.sole).to eq(card)
        expect(topic.reload).not_to be_closed
        expect(Assignment.where(topic:)).to be_empty
      end
    end

    context "when a move hides the topic inside a caller transaction" do
      fab!(:private_category) { Fabricate(:private_category, group: Fabricate(:group)) }
      fab!(:source) { Fabricate(:boards_column, board:) }
      fab!(:card) { Fabricate(:boards_topic_card, board:, column: source, topic:) }

      let(:params) { super().except(:topic_id).merge(card_id: card.id) }

      before do
        SiteSetting.suppress_secured_categories_from_admin = true
        destination.update!(move_to_category: private_category)
      end

      it "rolls back the failed move while letting the caller commit its changes" do
        original_category = topic.category

        Boards::Board.transaction(requires_new: true) do
          expect(result).to fail_a_policy(:can_see_topic)
          board.update!(name: "Renamed by the caller")
        end

        aggregate_failures do
          expect(card.reload.column).to eq(source)
          expect(topic.reload.category).to eq(original_category)
          expect(Boards::CardHistory.where(card:)).to be_empty
          expect(board.reload.name).to eq("Renamed by the caller")
        end
      end
    end

    context "when a topic card already in the destination fails board constraints" do
      fab!(:required_category, :category)
      fab!(:card) { Fabricate(:boards_topic_card, board:, column: destination, topic:) }

      before { board.update!(category_ids: [required_category.id]) }

      it { is_expected.to fail_a_step(:verify_board_constraints) }
    end

    context "when a wiki editor can fix an existing destination card's tags" do
      fab!(:acting_user, :trust_level_2)
      fab!(:edit_group, :group)
      fab!(:required_tag, :tag)
      fab!(:card) { Fabricate(:boards_topic_card, board:, column: destination, topic:) }

      let(:params) { super().except(:topic_id).merge(card_id: card.id, constraint_fix: true) }

      before do
        SiteSetting.tagging_enabled = true
        SiteSetting.edit_wiki_post_allowed_groups = edit_group.id
        SiteSetting.tag_topic_allowed_groups = edit_group.id
        edit_group.add(acting_user)
        Fabricate(
          :access_control_list_with_groups,
          target: board,
          permission: "edit",
          groups: [edit_group],
        )
        topic.first_post.update!(wiki: true)
        board.update!(tag_ids: [required_tag.id])
      end

      it "applies the required tag and preserves the existing card" do
        expect(acting_user.guardian.can_edit_tags?(topic)).to be(true)
        expect(acting_user.guardian.can_edit?(topic)).to be(false)

        expect(result).to run_successfully
        expect(destination.cards.sole).to eq(card)
        expect(topic.reload.tags).to contain_exactly(required_tag)
      end
    end

    context "when repairing a card already in its configured category column" do
      fab!(:configured_category, :category)
      fab!(:card) { Fabricate(:boards_topic_card, board:, column: destination, topic:) }

      let(:params) { super().except(:topic_id).merge(card_id: card.id, constraint_fix: true) }

      before do
        board.update!(category_ids: [configured_category.id])
        destination.update!(move_to_category: configured_category)
      end

      it "repairs the topic's category while preserving the existing card" do
        original_position = card.position

        expect(result).to run_successfully
        expect(destination.cards.sole).to eq(card)
        expect(card.reload.position).to eq(original_position)
        expect(topic.reload.category).to eq(configured_category)
      end
    end

    context "when repairing a card already in the destination would hide its topic" do
      fab!(:private_category) { Fabricate(:private_category, group: Fabricate(:group)) }
      fab!(:required_tag, :tag)
      fab!(:card) { Fabricate(:boards_topic_card, board:, column: destination, topic:) }

      let(:params) { super().except(:topic_id).merge(card_id: card.id, constraint_fix: true) }

      before do
        SiteSetting.tagging_enabled = true
        SiteSetting.suppress_secured_categories_from_admin = true
        board.update!(category_ids: [private_category.id], tag_ids: [required_tag.id])
        destination.update!(move_to_category: private_category)
      end

      it "rejects the repair and preserves the topic category and existing card" do
        original_category_id = topic.category_id
        original_position = card.position

        aggregate_failures do
          expect(result).to fail_a_policy(:can_see_topic)
          expect(topic.reload.category_id).to eq(original_category_id)
          expect(topic.tags).to be_empty
          expect(destination.cards.sole).to eq(card)
          expect(card.reload.position).to eq(original_position)
          expect(Boards::CardHistory.where(card:)).to be_empty
        end
      end
    end

    context "when an unlisted topic already has the destination column's tag" do
      fab!(:column_tag, :tag)

      before do
        SiteSetting.tagging_enabled = true
        topic.update!(visible: false, tags: [column_tag])
        board.update!(category_ids: [topic.category_id], tag_ids: [column_tag.id])
        destination.update!(tag: column_tag)
      end

      it "rejects placement even when the actor can see the topic" do
        expect(result).to fail_a_step(:verify_column_visibility)
        expect(board.cards.where(topic:)).to be_empty
      end
    end

    context "when an unlisted topic is added to an untagged column" do
      before { topic.update!(visible: false) }

      it "allows the placement" do
        expect(result).to run_successfully
        expect(destination.cards.sole.topic).to eq(topic)
      end
    end

    context "when an untagged column's topic needs a sibling column's parent tag" do
      fab!(:acting_user, :moderator)
      fab!(:parent_tag, :tag)
      fab!(:child_tag, :tag)
      fab!(:parent_column) { Fabricate(:boards_column, board:, tag: parent_tag) }
      fab!(:source) { Fabricate(:boards_column, board:) }
      fab!(:card) { Fabricate(:boards_topic_card, board:, column: source, topic:) }

      let(:params) { super().except(:topic_id).merge(card_id: card.id) }

      before do
        SiteSetting.tagging_enabled = true
        Fabricate(:tag_group, parent_tag_id: parent_tag.id, tags: [child_tag])
        Fabricate(
          :access_control_list_with_users,
          target: board,
          permission: "edit",
          users: [acting_user],
        )
        topic.update!(visible: false, tags: [child_tag, parent_tag])
        board.update!(category_ids: [topic.category_id])
      end

      it "preserves the unlisted topic's required tags and moved card through sync and backfill" do
        expect(result).to run_successfully
        expect(card.reload.column).to eq(destination)
        expect(topic.reload).not_to be_visible
        expect(topic.tags).to contain_exactly(child_tag, parent_tag)

        Boards::TopicSync.sync_topic(topic)
        Boards::TopicSync.backfill_board(board)

        expect(board.cards.where(topic:)).to contain_exactly(
          have_attributes(id: card.id, column: destination),
        )
      end

      context "with constraint repair enabled on a board filtered by the parent tag" do
        fab!(:target_category, :category)

        let(:params) { super().merge(constraint_fix: true) }

        before { board.update!(category_ids: [target_category.id], tag_ids: [parent_tag.id]) }

        it "repairs the category and keeps the parent tag while moving the original card" do
          expect(result).to run_successfully
          expect(destination.cards.sole).to eq(card)
          expect(topic.reload.category).to eq(target_category)
          expect(topic.tags).to contain_exactly(child_tag, parent_tag)
        end
      end

      context "when a listed topic falls outside the tagged sibling's cap on an unconstrained board" do
        fab!(:newer_topic) { Fabricate(:topic, tags: [parent_tag], bumped_at: 1.day.ago) }
        fab!(:newer_card) do
          Fabricate(:boards_topic_card, board:, column: parent_column, topic: newer_topic)
        end

        before do
          board.update!(category_ids: [])
          topic.update!(visible: true, bumped_at: 2.days.ago)
        end

        it "keeps the moved card in the untagged column and preserves the required tags" do
          stub_const(Boards::TopicSync, :MAX_CARDS_PER_COLUMN, 1) do
            expect(result).to run_successfully
            expect(card.reload.column).to eq(destination)
            expect(topic.reload.tags).to contain_exactly(child_tag, parent_tag)

            Boards::TopicSync.backfill_board(board)

            expect(destination.cards.sole).to eq(card)
            expect(parent_column.cards.sole).to eq(newer_card)
          end
        end
      end
    end

    context "when newer matching topics fill the tagged destination's retention limit" do
      fab!(:column_tag, :tag)
      fab!(:first_newer_topic) do
        Fabricate(:topic, category: topic.category, tags: [column_tag], bumped_at: 2.days.ago)
      end
      fab!(:second_newer_topic) do
        Fabricate(:topic, category: topic.category, tags: [column_tag], bumped_at: 1.day.ago)
      end
      fab!(:first_card) do
        Fabricate(:boards_topic_card, board:, column: destination, topic: first_newer_topic)
      end
      fab!(:second_card) do
        Fabricate(:boards_topic_card, board:, column: destination, topic: second_newer_topic)
      end

      before do
        SiteSetting.tagging_enabled = true
        topic.update!(bumped_at: 3.days.ago, tags: [column_tag])
        board.update!(category_ids: [topic.category_id])
        destination.update!(tag: column_tag)
      end

      it "rejects the older topic and retains the newer cards" do
        stub_const(Boards::TopicSync, :MAX_CARDS_PER_COLUMN, 2) { result }

        aggregate_failures do
          expect(result).to fail_a_step(:verify_column_retention)
          expect(destination.cards).to contain_exactly(first_card, second_card)
        end
      end
    end

    context "when a newer topic moves into a full tagged column" do
      fab!(:column_tag, :tag)
      fab!(:older_topic) do
        Fabricate(:topic, category: topic.category, tags: [column_tag], bumped_at: 2.days.ago)
      end
      fab!(:older_card) do
        Fabricate(:boards_topic_card, board:, column: destination, topic: older_topic)
      end

      before do
        SiteSetting.tagging_enabled = true
        topic.update!(bumped_at: 1.day.ago)
        board.update!(category_ids: [topic.category_id])
        destination.update!(tag: column_tag)
      end

      it "evicts the older card without waiting for a board refresh" do
        stub_const(Boards::TopicSync, :MAX_CARDS_PER_COLUMN, 1) { result }

        expect(result).to run_successfully
        expect(destination.cards).to contain_exactly(result[:card])
      end
    end

    context "when a rejected move would make a private topic public and assign it" do
      fab!(:private_category) { Fabricate(:private_category, group: Fabricate(:group)) }
      fab!(:public_category, :category)
      fab!(:column_tag, :tag)
      fab!(:assignment_group, :group)
      fab!(:assignee, :user)
      fab!(:topic) { Fabricate(:topic_with_op, category: private_category, bumped_at: 2.days.ago) }
      fab!(:newer_topic) do
        Fabricate(:topic, category: public_category, tags: [column_tag], bumped_at: 1.day.ago)
      end
      fab!(:newer_card) do
        Fabricate(:boards_topic_card, board:, column: destination, topic: newer_topic)
      end

      let(:messages) do
        MessageBus.track_publish do
          stub_const(Boards::TopicSync, :MAX_CARDS_PER_COLUMN, 1) { result }
        end
      end

      before do
        skip("requires discourse-assign") unless defined?(Assignment)

        SiteSetting.tagging_enabled = true
        SiteSetting.assign_enabled = true
        SiteSetting.assign_allowed_on_groups = assignment_group.id
        SiteSetting.assign_mailer = AssignMailer.levels[:always]
        assignment_group.add(assignee)
        board.update!(category_ids: [public_category.id])
        destination.update!(
          tag: column_tag,
          move_to_category: public_category,
          move_to_assigned: assignee.username,
        )
      end

      it "rolls back the move and assignment without notifying anyone" do
        aggregate_failures do
          expect { messages }.not_to change { ActionMailer::Base.deliveries.size }

          expect(result).to fail_a_step(:verify_column_retention)
          expect(topic.reload.category).to eq(private_category)
          expect(topic.tags).to be_empty
          expect(assignee.guardian.can_see?(topic)).to be(false)
          expect(Assignment.where(target: topic)).to be_empty
          expect(Notification.where(user: assignee, topic:)).to be_empty
          expect(messages.map(&:channel)).not_to include(
            "/staff/topic-assignment",
            "/topic/#{topic.id}",
          )
          expect(destination.cards).to contain_exactly(newer_card)
        end
      end

      context "when the destination closes an assigned topic instead" do
        let(:assignment) { Fabricate(:topic_assignment, topic:, assigned_to: acting_user) }

        before do
          SiteSetting.unassign_on_close = true
          destination.update!(move_to_assigned: nil, move_to_status: "closed")
        end

        it "preserves the active assignment and publishes no topic message on rollback" do
          expect(assignment).to be_active
          topic_channel = "/topic/#{topic.id}"
          topic_message_count = messages.count { |message| message.channel == topic_channel }

          aggregate_failures do
            expect(result).to fail_a_step(:verify_column_retention)
            expect(topic.reload.category).to eq(private_category)
            expect(topic).not_to be_closed
            expect(topic.assignment).to eq(assignment)
            expect(assignment.reload).to be_active
            expect(topic_message_count).to eq(0)
            expect(destination.cards).to contain_exactly(newer_card)
          end
        end
      end
    end

    context "when the topic is new to the board" do
      it "creates the topic card and records its creation" do
        expect(result).to run_successfully
        card = destination.cards.sole
        expect(result[:card]).to eq(card)
        expect(card.topic).to eq(topic)
        expect(result[:changed]).to eq(true)
        expect(Boards::CardHistory.where(card:).sole).to have_attributes(
          action: "card_created",
          acting_user:,
        )
      end

      it "publishes the creation to the board's audience" do
        expect(messages).to contain_exactly(
          have_attributes(
            data: {
              type: "board_updated",
              client_id: nil,
            },
            user_ids: include(board.created_by_id),
          ),
        )
      end
    end

    context "when the topic already has a card in another column" do
      fab!(:source) { Fabricate(:boards_column, board:) }
      fab!(:card) { Fabricate(:boards_topic_card, board:, column: source, topic:) }

      it "moves the same card and publishes the old and new columns" do
        events = DiscourseEvent.track_events(:boards_card_moved) { result }

        expect(result).to run_successfully
        expect(result[:card]).to eq(card.reload)
        expect(card.column).to eq(destination)
        expect(events.sole.fetch(:params).first(3)).to match(
          [
            board,
            a_hash_including(id: card.id, old_column_id: source.id, column_id: destination.id),
            acting_user,
          ],
        )
      end

      it "returns a successful move when realtime delivery fails after commit" do
        allow(Boards::Publisher).to receive(:publish_card_moved!).and_raise(
          IOError,
          "simulated delivery error",
        )
        original_title = topic.title

        logs = track_log_messages { expect(result).to run_successfully }

        expect(logs.warnings).to include(a_string_including("simulated delivery error"))
        expect(result[:card]).to eq(card)
        expect(card.reload).to have_attributes(column: destination, topic:)
        expect(topic.reload.title).to eq(original_title)
      end
    end

    context "when the requested card is already in the destination column" do
      fab!(:card) { Fabricate(:boards_card, board:, column: destination) }

      let(:params) { super().except(:topic_id).merge(card_id: card.id) }

      it "reports an unchanged placement without publishing to the board" do
        expect(messages).to be_empty
        expect(result).to run_successfully
        expect(result[:card]).to eq(card)
        expect(result[:changed]).to eq(false)
      end
    end
  end
end
