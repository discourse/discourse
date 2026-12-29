# frozen_string_literal: true

RSpec.describe CategoryPostingReviewGroup do
  fab!(:category)

  subject { described_class.new(category: category, group: Group[:everyone], post_type: :topic) }

  it { is_expected.to validate_presence_of(:category) }
  it { is_expected.to validate_presence_of(:group) }

  describe ".user_in_group?" do
    it "matches a registered user when the group is logged_in_users" do
      user = Fabricate(:user)
      described_class.create!(category:, group: Group[:logged_in_users], post_type: :topic)

      expect(described_class.user_in_group?(category:, user:, post_type: :topic)).to eq(true)
    end
  end
end
