# frozen_string_literal: true

RSpec.describe Chat::Admin::IncomingWebhooksController do
  fab!(:admin)
  fab!(:user)
  fab!(:chat_channel1, :category_channel)
  fab!(:chat_channel2, :category_channel)

  before { SiteSetting.chat_enabled = true }

  describe "#index" do
    fab!(:existing1, :incoming_chat_webhook)
    fab!(:existing2, :incoming_chat_webhook)

    # parity: plugin-chat.incoming-webhooks.access.non-admin
    it "blocks non-admin" do
      sign_in(user)
      get "/admin/plugins/chat/hooks.json"
      expect(response.status).to eq(404)
    end

    # parity: plugin-chat.access.moderator
    it "denies moderators" do
      sign_in(Fabricate(:moderator))
      get "/admin/plugins/chat/hooks.json"
      expect(response.status).to eq(403)
    end

    # parity: plugin-chat.incoming-webhooks.list.json
    it "Returns chat_channels and incoming_chat_webhooks for admin" do
      sign_in(admin)
      get "/admin/plugins/chat/hooks.json"
      expect(response.status).to eq(200)
      expect(
        response.parsed_body["incoming_chat_webhooks"].map { |webhook| webhook["id"] },
      ).to match_array([existing1.id, existing2.id])
    end
  end

  describe "#new and #edit" do
    fab!(:webhook) { Fabricate(:incoming_chat_webhook, chat_channel: chat_channel1) }

    before { sign_in(admin) }

    # parity: plugin-chat.incoming-webhooks.new.json
    it "offers the public channels for a new webhook" do
      get "/admin/plugins/chat/hooks/new.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["chat_channels"].pluck("id")).to include(
        chat_channel1.id,
        chat_channel2.id,
      )
    end

    # parity: plugin-chat.incoming-webhooks.edit.json
    it "returns the webhook with the channels it can post to" do
      get "/admin/plugins/chat/hooks/#{webhook.id}/edit.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["webhook"]["id"]).to eq(webhook.id)
      expect(response.parsed_body["webhook"]["chat_channel"]["id"]).to eq(chat_channel1.id)
      expect(response.parsed_body["chat_channels"].pluck("id")).to include(chat_channel2.id)
    end

    # parity: plugin-chat.incoming-webhooks.edit.missing
    it "returns 404 for an unknown webhook" do
      get "/admin/plugins/chat/hooks/0/edit.json"

      expect(response.status).to eq(404)
    end
  end

  describe "#create" do
    let(:attrs) { { name: "Test1", chat_channel_id: chat_channel1.id } }

    # parity: plugin-chat.incoming-webhooks.create.access.non-admin
    it "blocks non-admin" do
      sign_in(user)
      post "/admin/plugins/chat/hooks.json", params: attrs
      expect(response.status).to eq(404)
    end

    # parity: plugin-chat.incoming-webhooks.create.name-required
    it "errors when name isn't present" do
      sign_in(admin)
      post "/admin/plugins/chat/hooks.json", params: { chat_channel_id: chat_channel1.id }
      expect(response.status).to eq(400)
    end

    # parity: plugin-chat.incoming-webhooks.create.channel-required
    it "errors when chat_channel ID isn't present" do
      sign_in(admin)
      post "/admin/plugins/chat/hooks.json", params: { name: "test1a" }
      expect(response.status).to eq(400)
    end

    # parity: plugin-chat.incoming-webhooks.create.channel-invalid
    it "errors when chat_channel isn't valid" do
      sign_in(admin)
      post "/admin/plugins/chat/hooks.json",
           params: {
             name: "test1a",
             chat_channel_id: Chat::Channel.last.id + 1,
           }
      expect(response.status).to eq(404)
    end

    # parity: plugin-chat.incoming-webhooks.create.invalid
    it "returns model errors for an overlong name" do
      sign_in(admin)

      expect do
        post "/admin/plugins/chat/hooks.json", params: attrs.merge(name: "a" * 101)
      end.not_to change { Chat::IncomingWebhook.count }

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"].first).to include("Name")
    end

    # parity: plugin-chat.incoming-webhooks.create.json
    it "creates a new incoming_chat_webhook record" do
      sign_in(admin)
      expect { post "/admin/plugins/chat/hooks.json", params: attrs }.to change {
        Chat::IncomingWebhook.count
      }.by(1)
      expect(response.parsed_body["name"]).to eq(attrs[:name])
      expect(response.parsed_body["chat_channel"]["id"]).to eq(attrs[:chat_channel_id])
      expect(response.parsed_body["url"]).not_to be_nil
    end
  end

  describe "#update" do
    fab!(:existing) { Fabricate(:incoming_chat_webhook, chat_channel: chat_channel1) }
    let(:attrs) do
      {
        name: "update test",
        chat_channel_id: chat_channel2.id,
        emoji: ":slight_smile:",
        description: "It does stuff!",
        username: "beep boop",
      }
    end

    # parity: plugin-chat.incoming-webhooks.update.access.non-admin
    it "errors for non-admin" do
      sign_in(user)
      put "/admin/plugins/chat/hooks/#{existing.id}.json", params: attrs
      expect(response.status).to eq(404)
    end

    # parity: plugin-chat.incoming-webhooks.update.invalid
    it "errors when name or chat_channel_id aren't present" do
      sign_in(admin)
      invalid_attrs = attrs

      invalid_attrs[:name] = nil
      put "/admin/plugins/chat/hooks/#{existing.id}.json", params: invalid_attrs
      expect(response.status).to eq(400)

      invalid_attrs[:name] = "woopsers"
      invalid_attrs[:chat_channel_id] = nil
      put "/admin/plugins/chat/hooks/#{existing.id}.json", params: invalid_attrs
      expect(response.status).to eq(400)
    end

    # parity: plugin-chat.incoming-webhooks.update.too-long
    it "returns model errors for an overlong description and keeps the record" do
      sign_in(admin)

      put "/admin/plugins/chat/hooks/#{existing.id}.json",
          params: attrs.merge(description: "a" * 501)

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"].first).to include("Description")
      expect(existing.reload.name).not_to eq(attrs[:name])
    end

    # parity: plugin-chat.incoming-webhooks.update.json
    it "updates existing incoming_chat_webhook records" do
      sign_in(admin)
      put "/admin/plugins/chat/hooks/#{existing.id}.json", params: attrs
      expect(response.status).to eq(200)
      existing.reload
      expect(existing.name).to eq(attrs[:name])
      expect(existing.description).to eq(attrs[:description])
      expect(existing.emoji).to eq(attrs[:emoji])
      expect(existing.chat_channel_id).to eq(attrs[:chat_channel_id])
      expect(existing.username).to eq(attrs[:username])
    end
  end

  describe "#delete" do
    fab!(:existing) { Fabricate(:incoming_chat_webhook, chat_channel: chat_channel1) }
    fab!(:webhook_event) { Fabricate(:chat_webhook_event, incoming_chat_webhook: existing) }

    # parity: plugin-chat.incoming-webhooks.delete.access.non-staff
    it "errors for non-staff" do
      sign_in(user)
      delete "/admin/plugins/chat/hooks/#{existing.id}.json"
      expect(response.status).to eq(404)
    end

    # parity: plugin-chat.incoming-webhooks.delete.json
    it "destroys incoming_chat_webhook records" do
      sign_in(admin)
      expect { delete "/admin/plugins/chat/hooks/#{existing.id}.json" }.to change {
        Chat::IncomingWebhook.count
      }.by(-1)
    end

    # parity: plugin-chat.incoming-webhooks.delete.events
    it "destroys webhook events records" do
      sign_in(admin)

      expect { delete "/admin/plugins/chat/hooks/#{existing.id}.json" }.to change {
        Chat::WebhookEvent.count
      }.by(-1)
    end
  end
end
