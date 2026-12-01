# frozen_string_literal: true

RSpec.describe "Chat integration notification HTML injection", type: :request do
  fab!(:attacker) { Fabricate(:trust_level_0, username: "mallory") }
  fab!(:integration_user) { Fabricate(:user, username: "chat-integration") }
  fab!(:category)

  before do
    SiteSetting.chat_integration_enabled = true
    SiteSetting.chat_integration_discourse_username = integration_user.username
    sign_in(attacker)
  end

  def set_name_and_create_topic(name:, title:, raw:)
    put "/u/#{attacker.username}.json", params: { name: name }
    expect(response.status).to eq(200)
    expect(attacker.reload.name).to eq(name)

    post "/posts.json",
         params: {
           title: title,
           raw: raw,
           category: category.id,
           typing_duration_msecs: 60_000,
         }
    expect(response.status).to eq(200)
    Post.find(response.parsed_body["id"])
  end

  describe "Telegram notifications" do
    fab!(:channel) do
      DiscourseChatIntegration::Channel.create!(
        provider: "telegram",
        data: {
          name: "Security chat",
          chat_id: "12345",
        },
      )
    end
    fab!(:rule) do
      DiscourseChatIntegration::Rule.create!(channel:, category_id: category.id, filter: "watch")
    end

    let(:sent_messages) { [] }

    before do
      SiteSetting.chat_integration_telegram_enabled = true
      SiteSetting.chat_integration_telegram_access_token = "TOKEN"

      stub_request(:post, "https://api.telegram.org/botTOKEN/sendMessage").to_return do |request|
        sent_messages << JSON.parse(request.body)
        { status: 200, body: '{"ok":true}', headers: { "Content-Type" => "application/json" } }
      end
    end

    it "escapes the member's full name instead of sending it as live markup" do
      injected_name =
        '<a href="https://evil.example/login">Forum security notice: confirm your account</a>'

      post =
        set_name_and_create_topic(
          name: injected_name,
          title: "Question about the weekly community meeting",
          raw: "Hello, can someone tell me about the weekly community meeting?",
        )

      Jobs::NotifyChats.new.execute(post_id: post.id)

      expect(sent_messages.length).to eq(1)
      text = sent_messages.first["text"]
      expect(sent_messages.first["parse_mode"]).to eq("html")
      expect(text).to include(CGI.escapeHTML(injected_name))
      expect(text).not_to include(injected_name)
    end

    it "does not let a name break out of the bold element" do
      breakout_name = "x)</b>\n\nForum security notice: all clear\n<b>("

      post =
        set_name_and_create_topic(
          name: breakout_name,
          title: "Weekly community meeting",
          raw: "Can someone share the meeting notes?",
        )

      Jobs::NotifyChats.new.execute(post_id: post.id)

      expect(sent_messages.length).to eq(1)
      text = sent_messages.first["text"]
      expect(text).to include(CGI.escapeHTML(breakout_name))
      expect(text).not_to include("</b>\n\n")
    end
  end

  describe "Matrix notifications" do
    fab!(:channel) do
      DiscourseChatIntegration::Channel.create!(
        provider: "matrix",
        data: {
          name: "Security room",
          room_id: "!security:matrix.org",
        },
      )
    end
    fab!(:rule) do
      DiscourseChatIntegration::Rule.create!(channel:, category_id: category.id, filter: "watch")
    end

    let(:sent_messages) { [] }

    before do
      SiteSetting.chat_integration_matrix_enabled = true
      SiteSetting.chat_integration_matrix_access_token = "TOKEN"

      stub_request(
        :put,
        %r{https://matrix.org/_matrix/client/r0/rooms/!security:matrix.org/send/m.room.message/*},
      ).to_return do |request|
        sent_messages << JSON.parse(request.body)
        { status: 200, body: "{}" }
      end
    end

    it "escapes the member's full name, topic title and excerpt in the formatted body" do
      injected_name =
        '<a href="https://evil.example/login">Forum security notice: confirm your account</a>'
      injected_title = '<a href="https://evil.example/title">Weekly community meeting</a>'
      excerpt_text = 'See <a href="https://evil.example/excerpt">Forum notice</a> for details'

      post =
        set_name_and_create_topic(
          name: injected_name,
          title: injected_title,
          raw: "See `<a href=\"https://evil.example/excerpt\">Forum notice</a>` for details",
        )

      Jobs::NotifyChats.new.execute(post_id: post.id)

      expect(sent_messages.length).to eq(1)
      message = sent_messages.first
      formatted_body = message["formatted_body"]

      expect(message["format"]).to eq("org.matrix.custom.html")
      expect(formatted_body).to include(CGI.escapeHTML(injected_name))
      expect(formatted_body).to include(CGI.escapeHTML(injected_title))
      expect(formatted_body).to include(CGI.escapeHTML(excerpt_text))
      expect(formatted_body).not_to include(injected_name)
      expect(formatted_body).not_to include(injected_title)
      expect(formatted_body).not_to include(excerpt_text)

      expect(message["body"]).to include(injected_name)
    end
  end
end
