# frozen_string_literal: true

RSpec.describe "Staged user email visibility" do
  fab!(:moderator)
  fab!(:staged_user) { Fabricate(:staged, email: "staged-primary@example.com") }
  fab!(:secondary_email) do
    Fabricate(:secondary_email, user: staged_user, email: "staged-secondary@example.com")
  end
  fab!(:email_change_request) do
    Fabricate(:email_change_request, user: staged_user, new_email: "staged-unconfirmed@example.com")
  end

  before do
    SiteSetting.moderators_view_emails = false
    sign_in(moderator)
  end

  it "respects email visibility for staged users" do
    paths = ["/u/#{staged_user.username}.json", "/u/#{staged_user.username}/card.json"]

    paths.each do |path|
      get path

      expect(response).to have_http_status(:ok)
      user_json = response.parsed_body["user"]
      expect(user_json["email"]).to eq(nil)
      expect(user_json["secondary_emails"]).to eq(nil)
      expect(user_json["unconfirmed_emails"]).to eq(nil)
      expect(response.body).not_to include(staged_user.email)
      expect(response.body).not_to include(secondary_email.email)
      expect(response.body).not_to include(email_change_request.new_email)
    end

    SiteSetting.moderators_view_emails = true

    paths.each do |path|
      get path

      expect(response).to have_http_status(:ok)
      user_json = response.parsed_body["user"]
      expect(user_json["email"]).to eq(staged_user.email)
      expect(user_json["secondary_emails"]).to contain_exactly(secondary_email.email)
      expect(user_json["unconfirmed_emails"]).to contain_exactly(email_change_request.new_email)
    end
  end
end
