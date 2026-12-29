# frozen_string_literal: true

module Boards
  module BoardWriteLock
    private

    def lock_board(board:, guardian:)
      begin
        board.lock_for_card_changes!
      rescue ActiveRecord::RecordNotFound
        raise Discourse::NotFound
      end

      # The initial policy check may have cached grants before another writer changed them.
      context[:guardian] = User.uncached do
        user = User.find_by(id: guardian.user.id) if guardian.authenticated?
        user&.permission_acl
        Guardian.new(user, guardian.request)
      end
    end
  end
end
