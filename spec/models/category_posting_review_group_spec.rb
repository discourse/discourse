# frozen_string_literal: true

RSpec.describe CategoryPostingReviewGroup do
  fab!(:category)

  subject { described_class.new(category: category, group: Group[:everyone], post_type: :topic) }

  it { is_expected.to validate_presence_of(:category) }
  it { is_expected.to validate_presence_of(:group) }

  describe ".user_in_group?" do
    before { described_class.create!(category:, group: Group[:logged_in_users], post_type: :topic) }

    it "matches a registered user when the group is logged_in_users" do
      user = Fabricate(:user)

      expect(described_class.user_in_group?(category:, user:, post_type: :topic)).to eq(true)
    end

    it "does not match a staged user when the group is logged_in_users" do
      user = Fabricate(:staged)

      expect(described_class.user_in_group?(category:, user:, post_type: :topic)).to eq(false)
    end
  end
end
