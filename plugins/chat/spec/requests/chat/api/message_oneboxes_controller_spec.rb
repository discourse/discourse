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

  describe "#index" do
    it "previews a surviving reply without thread metadata after threading is disabled" do
      sign_in(reader)
      source_channel.update!(threading_enabled: true)
      thread =
        Fabricate(
          :chat_thread,
          channel: source_channel,
          original_message: source_message,
          title: "Hidden thread title",
        )
      reply = Fabricate(:chat_message, chat_channel: source_channel, thread:)

      source_message.trash!

      get "/chat/api/message-oneboxes", params: { links: [{ url: reply.url, block: true }] }

      expect(response.status).to eq(200)
      expect(response.parsed_body["oneboxes"]).to be_empty

      source_channel.update!(threading_enabled: false)
      url = "/chat/c/-/#{source_channel.id}/#{reply.id}"

      get "/chat/api/message-oneboxes", params: { links: [{ url:, block: true }] }

      expect(response.status).to eq(200)
      html = response.parsed_body["oneboxes"].sole["html"]
      expect(html).to include(reply.message)
      expect(html).not_to include(thread.title)
      quote = Nokogiri::HTML5.fragment(html)
      expect(quote.at_css(".chat-transcript-thread")).to be_nil
      expect(quote.at_css(".chat-transcript-datetime a")["href"]).to eq(url)
    end

    it "only includes embedded media in chat previews" do
      sign_in(reader)
      upload = Fabricate(:image_upload)
      source_message.update!(
        cooked: %(<p>Quoted message</p><img src="#{upload.url}">),
        uploads: [upload],
      )
      links = [{ url: source_message.url, block: true }]

      get "/chat/api/message-oneboxes", params: { links: }

      expect(response.status).to eq(200)
      preview = Nokogiri::HTML5.fragment(response.parsed_body["oneboxes"].sole["html"])
      expect(preview.at_css(".chat-transcript-messages").text.strip).to eq("Quoted message")
      expect(preview.css(".chat-transcript-messages img, .chat-transcript-images img")).to be_empty

      get "/chat/api/message-oneboxes", params: { links:, include_media: true }

      expect(response.status).to eq(200)
      preview = Nokogiri::HTML5.fragment(response.parsed_body["oneboxes"].sole["html"])
      expect(preview.css(".chat-transcript-messages img, .chat-transcript-images img").size).to eq(
        2,
      )
    end

    it "checks the source channel for each reader even when anonymous chat is enabled" do
      sign_in(reader)
      url = source_message.url

      get "/chat/api/message-oneboxes", params: { links: [{ url:, block: true }] }

      expect(response.status).to eq(200)
      expect(response.headers["Cache-Control"]).to include("no-store")
      preview = response.parsed_body["oneboxes"].sole
      expect(preview).to include(
        "url" => url,
        "title" => "#{reader.username} in ##{source_channel.name}",
      )
      expect(preview["html"]).to include(source_message.message)

      sign_in(other_reader)

      get "/chat/api/message-oneboxes", params: { links: [{ url:, block: true }] }

      expect(response.status).to eq(200)
      expect(response.parsed_body["oneboxes"]).to be_empty
    end

    it "previews readable messages in public read-only channels on login-required sites" do
      category = Fabricate(:category)
      category.set_permissions(everyone: :readonly)
      category.save!
      channel = Fabricate(:category_channel, chatable: category)
      message = Fabricate(:chat_message, chat_channel: channel)
      sign_in(reader)

      get "/chat/api/channels/#{channel.id}/messages"

      expect(response.status).to eq(200)
      expect(response.parsed_body["messages"].sole["id"]).to eq(message.id)

      get "/chat/api/message-oneboxes", params: { links: [{ url: message.url, block: true }] }

      expect(response.status).to eq(200)
      preview = response.parsed_body["oneboxes"].sole
      expect(preview).to include(
        "url" => message.url,
        "title" => "#{message.user.username} in ##{channel.name}",
      )
      expect(preview["html"]).to include(message.message)
    end

    it "only returns a title for inline requests and verifies the permalink" do
      sign_in(reader)
      url = source_message.url
      other_channel = Fabricate(:category_channel)
      wrong_channel_url = "/chat/c/-/#{other_channel.id}/#{source_message.id}"

      get "/chat/api/message-oneboxes",
          params: {
            links: [{ url:, block: false }, { url: wrong_channel_url, block: true }],
          }

      expect(response.status).to eq(200)
      expect(response.parsed_body["oneboxes"]).to eq(
        [{ "url" => url, "title" => "#{reader.username} in ##{source_channel.name}" }],
      )
    end

    it "leaves previews to the public handlers on sites with anonymous chat" do
      sign_in(reader)
      SiteSetting.login_required = false

      get "/chat/api/message-oneboxes",
          params: {
            links: [{ url: source_message.url, block: true }],
          }

      expect(response.status).to eq(404)
    end
  end

  it "returns a full composer preview only to a reader who can open the message" do
    url = source_message.full_url
    upload = Fabricate(:image_upload)
    source_message.update!(
      cooked: %(<p>#{source_message.message}</p><img src="#{upload.url}">),
      uploads: [upload],
    )
    sign_in(reader)

    get "/onebox.json", params: { url:, refresh: "false" }

    expect(response.status).to eq(200)
    expect(response.headers["Cache-Control"]).to include("no-store")
    expect(response.body).to include(source_message.message)
    expect(response.body).not_to include(upload.url)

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
