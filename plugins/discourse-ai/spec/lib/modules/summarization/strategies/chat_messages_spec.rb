# frozen_string_literal: true

RSpec.describe DiscourseAi::Summarization::Strategies::ChatMessages do
  subject(:chat_messages) { described_class.new(channel, 6) }

  fab!(:channel) { Fabricate(:category_channel, name: "Engineering", threading_enabled: true) }
  fab!(:original_message) do
    Fabricate(:chat_message, chat_channel: channel, message: "Deploy issue")
  end
  fab!(:thread) { Fabricate(:chat_thread, channel:, original_message:, title: "Staging fix") }
  fab!(:reply) do
    Fabricate(:chat_message, chat_channel: channel, thread:, message: "Found the lock timeout")
  end
  fab!(:other_message) do
    Fabricate(:chat_message, chat_channel: channel, message: "Release at 18:00")
  end

  before { enable_current_plugin }

  describe "#resource_url" do
    it "returns nil so chat summaries do not build topic links" do
      expect(chat_messages.resource_url).to be_nil
    end
  end

  describe "#targets_data" do
    it "includes the replies of a thread" do
      expect(chat_messages.targets_data.map { |item| item[:id] }).to contain_exactly(
        original_message.id,
        reply.id,
        other_message.id,
      )
    end

    it "excludes the replies of a thread whose original message was trashed" do
      original_message.trash!

      expect(chat_messages.targets_data.map { |item| item[:id] }).to contain_exactly(
        other_message.id,
      )
    end

    it "filters strictly by after_message_id when provided" do
      strategy = described_class.new(channel, after_message_id: original_message.id)

      expect(strategy.targets_data.map { |item| item[:id] }).to eq([reply.id, other_message.id])
    end

    it "excludes upload-only messages with blank text" do
      blank_message =
        Fabricate(:chat_message, chat_channel: channel, message: "", uploads: [Fabricate(:upload)])

      expect(chat_messages.targets_data.map { |item| item[:id] }).not_to include(blank_message.id)
    end

    it "uses display name when names are prioritized over usernames" do
      SiteSetting.enable_names = true
      SiteSetting.prioritize_username_in_ux = false
      other_message.user.update!(name: "Ada Lovelace")

      item = chat_messages.targets_data.find { |data| data[:id] == other_message.id }
      expect(item[:poster]).to eq("Ada Lovelace")
    end

    it "uses username when usernames are prioritized in UX" do
      SiteSetting.enable_names = true
      SiteSetting.prioritize_username_in_ux = true
      other_message.user.update!(name: "Ada Lovelace")

      item = chat_messages.targets_data.find { |data| data[:id] == other_message.id }
      expect(item[:poster]).to eq(other_message.user.username)
    end
  end

  describe "#as_llm_messages" do
    it "formats chat messages cleanly without topic post-number syntax" do
      messages = chat_messages.as_llm_messages(chat_messages.targets_data)
      content = messages.first[:content]

      expect(content).to include("These messages come from a chat channel called Engineering.")
      expect(content).to include("(in thread \"Staging fix\"): Found the lock timeout")
      expect(content).to include("Release at 18:00")
      expect(content).not_to include("said:")
    end
  end
end
