# frozen_string_literal: true

RSpec.describe "Assigned topic lists access" do
  before do
    SiteSetting.personal_message_enabled_groups = Group::AUTO_GROUPS[:trust_level_0]
    SiteSetting.assign_enabled = true
  end

  fab!(:user, :active_user)
  let(:admin) { Fabricate(:admin) }

  describe "only allow users from allowed groups" do
    include_context "with group that is allowed to assign"

    it "filters requests where current_user is not member of an allowed group" do
      sign_in(user)
      SiteSetting.assign_allowed_on_groups = ""

      get "/topics/group-topics-assigned/#{assign_allowed_group.name}.json"
      expect(response.status).to eq(403)

      get "/topics/messages-assigned/#{user.username_lower}.json"
      expect(response.status).to eq(403)
    end

    it "filters requests from users who can only assign in scoped categories" do
      SiteSetting.assign_allowed_on_groups = ""
      category = Fabricate(:category)
      scoped_group = Fabricate(:group, assignable_level: Group::ALIAS_LEVELS[:everyone])
      scoped_user = Fabricate(:user, groups: [scoped_group])
      allow_group_to_assign_in_category(category, scoped_group)

      sign_in(scoped_user)

      get "/topics/group-topics-assigned/#{scoped_group.name}.json"
      expect(response.status).to eq(403)

      get "/topics/messages-assigned/#{scoped_user.username_lower}.json"
      expect(response.status).to eq(403)
    end

    it "as an anon user" do
      get "/topics/group-topics-assigned/#{assign_allowed_group.name}.json"
      expect(response.status).to eq(403)

      get "/topics/messages-assigned/#{user.username_lower}.json"
      expect(response.status).to eq(403)
    end

    it "as an admin user" do
      sign_in(admin)
      get "/topics/group-topics-assigned/#{assign_allowed_group.name}.json"
      expect(response.status).to eq(200)

      get "/topics/messages-assigned/#{user.username_lower}.json"
      expect(response.status).to eq(200)
    end
  end
end
