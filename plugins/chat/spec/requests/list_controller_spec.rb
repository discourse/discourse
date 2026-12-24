# frozen_string_literal: true

RSpec.describe ListController do
  describe "#latest" do
    describe "crawler footer" do
      before do
        SiteSetting.chat_enabled = true
        SiteSetting.chat_allowed_groups =
          "#{Group::AUTO_GROUPS[:everyone]}|#{Group::AUTO_GROUPS[:anonymous_users]}"
      end

      it "links to chat when anonymous users can view chat" do
        get "/latest", headers: { "HTTP_USER_AGENT" => "Googlebot" }

        expect(response.body).to include(%(href='/chat' itemprop="url"))

        SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
        get "/latest", headers: { "HTTP_USER_AGENT" => "Googlebot" }

        expect(response.body).not_to include(%(href='/chat' itemprop="url"))
      end
    end
  end
end
