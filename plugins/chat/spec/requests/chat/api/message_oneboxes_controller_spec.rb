# frozen_string_literal: true

RSpec.describe Chat::Api::MessageOneboxesController do
  fab!(:reader, :user)
  fab!(:other_reader, :user)
  fab!(:source_group, :group)
  fab!(:source_channel) { Fabricate(:private_category_channel, group: source_group) }
  fab!(:source_message) { Fabricate(:chat_message, chat_channel: source_channel, user: reader) }

  before do
    SiteSetting.chat_enabled = true
    SiteSetting.login_required = true
    SiteSetting.chat_allowed_groups =
      "#{Group::AUTO_GROUPS[:everyone]}|#{Group::AUTO_GROUPS[:anonymous_users]}"
    SiteSetting.enable_public_channels = true
    source_group.add(reader)
  end

  describe "#create" do
    it "checks the source channel for each reader even when anonymous chat is enabled" do
      sign_in(reader)
      url = source_message.url

      post "/chat/api/message-oneboxes", params: { links: [{ url:, block: true }] }, as: :json

      expect(response.status).to eq(200)
      expect(response.headers["Cache-Control"]).to include("no-store")
      preview = response.parsed_body["oneboxes"].sole
      expect(preview).to include(
        "url" => url,
        "title" => "#{reader.username} in ##{source_channel.name}",
      )
      expect(preview["html"]).to include(source_message.message)

      sign_in(other_reader)

      post "/chat/api/message-oneboxes", params: { links: [{ url:, block: true }] }, as: :json

      expect(response.status).to eq(200)
      expect(response.parsed_body["oneboxes"]).to be_empty
    end

    it "only returns a title for inline requests and verifies the permalink" do
      sign_in(reader)
      url = source_message.url
      other_channel = Fabricate(:category_channel)
      wrong_channel_url = "/chat/c/-/#{other_channel.id}/#{source_message.id}"

      post "/chat/api/message-oneboxes",
           params: {
             links: [{ url:, block: false }, { url: wrong_channel_url, block: true }],
           },
           as: :json

      expect(response.status).to eq(200)
      expect(response.parsed_body["oneboxes"]).to eq(
        [{ "url" => url, "title" => "#{reader.username} in ##{source_channel.name}" }],
      )
    end

    it "leaves previews to the public handlers on sites with anonymous chat" do
      sign_in(reader)
      SiteSetting.login_required = false

      post "/chat/api/message-oneboxes",
           params: {
             links: [{ url: source_message.url, block: true }],
           },
           as: :json

      expect(response.status).to eq(404)
    end
  end

  it "returns a full composer preview only to a reader who can open the message" do
    url = source_message.full_url
    sign_in(reader)

    get "/onebox.json", params: { url:, refresh: "false" }

    expect(response.status).to eq(200)
    expect(response.headers["Cache-Control"]).to include("no-store")
    expect(response.body).to include(source_message.message)

    sign_in(other_reader)

    get "/onebox.json", params: { url:, refresh: "false" }

    expect(response.status).to eq(200)
    expect(response.body).not_to include(source_message.message)
  end

  it "returns an inline composer preview only to a reader who can open the message" do
    url = source_message.full_url
    sign_in(reader)

    get "/inline-onebox.json", params: { urls: [url] }

    expect(response.status).to eq(200)
    expect(response.headers["Cache-Control"]).to include("no-store")
    expect(response.parsed_body["inline-oneboxes"]).to eq(
      [{ "url" => url, "title" => "#{reader.username} in ##{source_channel.name}" }],
    )

    sign_in(other_reader)

    get "/inline-onebox.json", params: { urls: [url] }

    expect(response.status).to eq(200)
    expect(response.parsed_body["inline-oneboxes"]).to be_empty
  end

  it "stores link placeholders in cooked chat messages and posts" do
    url = source_message.full_url
    raw = "See #{url} for context.\n\n#{url}"
    chat_message = Fabricate(:chat_message, message: raw)
    message_processor = Chat::MessageProcessor.new(chat_message)
    message_processor.run!

    topic_post = Fabricate(:post, raw:)
    post_processor = CookedPostProcessor.new(topic_post)
    post_processor.post_process

    [Nokogiri::HTML5.fragment(message_processor.html), post_processor.doc].each do |cooked|
      expect(URI.join(url, cooked.at_css("a[data-internal-chat-link=inline]")["href"]).to_s).to eq(
        url,
      )
      expect(
        URI.join(url, cooked.at_css("div[data-internal-chat-link=block] > a")["href"]).to_s,
      ).to eq(url)
      expect(cooked.at_css(".chat-transcript")).to be_nil
    end
  end
end
