# frozen_string_literal: true

RSpec.describe "group member email selector" do
  fab!(:user)
  fab!(:other_user, :user)
  let(:group) { Fabricate(:group, users: [user]) }

  it "refuses the email selector from a group owner who may not view emails" do
    group.add_owner(user)
    sign_in(user)

    [other_user.email, "missing@example.com"].each do |email|
      put "/groups/#{group.id}/members.json", params: { user_emails: email }
      expect(response.status).to eq(403)
      expect(response.body).not_to include(email, other_user.username)

      delete "/groups/#{group.id}/members.json", params: { user_emails: email }
      expect(response.status).to eq(403)
      expect(response.body).not_to include(email, other_user.username)
    end

    expect(group.users).to contain_exactly(user)
  end
end
