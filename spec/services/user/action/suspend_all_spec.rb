# frozen_string_literal: true

RSpec.describe User::Action::SuspendAll do
  subject(:action) { described_class.call(users: [user], actor: admin, params:) }

  fab!(:admin)
  fab!(:user)

  context "when params don't have a preset reason key" do
    let(:params) do
      Struct.new(:message, :post_id, :suspend_until, :reason, :reviewable_id).new(
        nil,
        nil,
        1.day.from_now,
        "Spam",
        nil,
      )
    end

    it "suspends the user with the given reason" do
      action
      expect(user.reload).to be_suspended
      expect(user.suspend_record.details).to eq("Spam")
    end
  end
end
