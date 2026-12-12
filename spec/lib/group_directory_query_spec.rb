# frozen_string_literal: true

RSpec.describe GroupDirectoryQuery do
  fab!(:group)
  fab!(:user)

  it "returns the membership data selected with the user even if the membership then disappears" do
    group.add(user)
    membership = group.group_users.find_by!(user:)
    remove_after_select = ->(*, payload) do
      if payload[:name] == "User Load" && payload[:sql].include?('JOIN "group_users"')
        membership.delete
      end
    end

    page =
      ActiveSupport::Notifications.subscribed(remove_after_select, "sql.active_record") do
        described_class.member_page(group, guardian: user.guardian, offset: 0, limit: 1)
      end

    expect(membership).to be_destroyed
    expect(page.members).to contain_exactly(
      have_attributes(user:, owner: membership.owner, added_at: membership.created_at),
    )
  end
end
