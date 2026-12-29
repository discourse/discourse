# frozen_string_literal: true

module Boards
  class FetchCard
    include Service::Base

    params do
      attribute :board_id, :integer
      attribute :card_id, :integer

      validates :board_id, presence: true
      validates :card_id, presence: true
    end

    model :card
    policy :can_view_card

    private

    def fetch_card(params:)
      Card.floater.find_by(board_id: params.board_id, id: params.card_id)
    end

    def can_view_card(guardian:, card:)
      guardian.can_view_card?(card)
    end
  end
end
