# frozen_string_literal: true

RSpec.describe Boards::FetchCard do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:board_id) }
    it { is_expected.to validate_presence_of(:card_id) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:read_group, :group)
    fab!(:current_user) { Fabricate(:user).tap { |user| read_group.add(user) } }
    fab!(:board) do
      Fabricate(:boards_board).tap do |board|
        Fabricate(
          :access_control_list_with_groups,
          target: board,
          permission: "view",
          groups: [read_group],
        )
      end
    end
    fab!(:card) { Fabricate(:boards_card, board:) }

    let(:params) { { board_id: board.id, card_id: card.id } }
    let(:dependencies) { { guardian: current_user.guardian } }

    before { enable_current_plugin }

    context "when contract is invalid" do
      let(:params) { { board_id: board.id } }

      it { is_expected.to fail_a_contract }
    end

    context "when card is not found" do
      let(:params) { { board_id: board.id, card_id: card.id + 1000 } }

      it { is_expected.to fail_to_find_a_model(:card) }
    end

    context "when card belongs to another board" do
      fab!(:other_card, :boards_card)

      let(:params) { { board_id: board.id, card_id: other_card.id } }

      it { is_expected.to fail_to_find_a_model(:card) }
    end

    context "when card is a topic card" do
      fab!(:topic_card) { Fabricate(:boards_topic_card, board:) }

      let(:params) { { board_id: board.id, card_id: topic_card.id } }

      it { is_expected.to fail_to_find_a_model(:card) }
    end

    context "when user cannot view the card" do
      fab!(:current_user, :user)

      it { is_expected.to fail_a_policy(:can_view_card) }
    end

    context "when everything is valid" do
      it { is_expected.to run_successfully }

      it "fetches the card" do
        expect(result.card).to eq(card)
      end
    end
  end
end
