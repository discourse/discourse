# frozen_string_literal: true

RSpec.describe "Topic access errors with detailed_404 disabled" do
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:moderator)
  fab!(:admin)
  fab!(:category)

  before { SiteSetting.personal_message_enabled_groups = Group::AUTO_GROUPS[:everyone] }

  it "returns not found for inaccessible and nonexistent topics on secondary topic endpoints" do
    SiteSetting.detailed_404 = false
    sign_in(user)

    private_message = Fabricate(:private_message_topic, user: admin, recipient: moderator)
    nonexistent_topic_id = Topic.maximum(:id) + 10_000
    requests = {
      "GET /t/:topic_id/wordpress.json" => ->(topic_id) do
        get "/t/#{topic_id}/wordpress.json", params: { best: 1 }
      end,
      "GET /t/:topic_id/post_ids.json" => ->(topic_id) { get "/t/#{topic_id}/post_ids.json" },
      "GET /t/:topic_id/posts.json" => ->(topic_id) { get "/t/#{topic_id}/posts.json" },
      "PUT /t/:id/archive-message.json" => ->(topic_id) do
        put "/t/#{topic_id}/archive-message.json"
      end,
      "PUT /t/:id/move-to-inbox.json" => ->(topic_id) { put "/t/#{topic_id}/move-to-inbox.json" },
      "PUT /t/:id/publish.json" => ->(topic_id) do
        put "/t/#{topic_id}/publish.json", params: { destination_category_id: category.id }
      end,
      "PUT /t/:topic_id/slow_mode.json" => ->(topic_id) do
        put "/t/#{topic_id}/slow_mode.json", params: { seconds: "3600" }
      end,
      "POST /t/:topic_id/notifications.json" => ->(topic_id) do
        post "/t/#{topic_id}/notifications.json",
             params: {
               notification_level: NotificationLevels.topic_levels[:watching],
             }
      end,
    }

    requests.each do |description, perform_request|
      perform_request.call(private_message.id)
      expect(response.status).to eq(404), description
      expect(response.parsed_body["error_type"]).to eq("not_found"), description

      perform_request.call(nonexistent_topic_id)
      expect(response.status).to eq(404), description
      expect(response.parsed_body["error_type"]).to eq("not_found"), description
    end
  end
end
