# frozen_string_literal: true

RSpec.describe "Logoff support" do
  it "can log off users cleanly" do
    user = Fabricate(:user)
    sign_in(user)

    UserAuthToken.destroy_all

    # we need a route that will call current user
    post "/drafts.json", params: {}
    expect(response.headers["Discourse-Logged-Out"]).to eq("1")
  end
end
