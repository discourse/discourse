# frozen_string_literal: true

RSpec.describe DiscourseChatIntegration::Provider::MatrixProvider do
  let(:post) { Fabricate(:post) }

  describe ".trigger_notifications" do
    before do
      SiteSetting.chat_integration_matrix_enabled = true
      SiteSetting.chat_integration_matrix_access_token = "abcd"
    end

    let(:chan1) do
      DiscourseChatIntegration::Channel.create!(
        provider: "matrix",
        data: {
          name: "Awesome Channel",
          room_id: "!blah_blah_7",
        },
      )
    end

    it "sends the message" do
      stub1 =
        stub_request(
          :put,
          %r{https://matrix.org/_matrix/client/r0/rooms/!blah_blah_7/send/m.room.message/*},
        ).to_return(status: 200)
      described_class.trigger_notification(post, chan1, nil)
      expect(stub1).to have_been_requested.once
    end

    it "handles errors correctly" do
      stub1 =
        stub_request(
          :put,
          %r{https://matrix.org/_matrix/client/r0/rooms/!blah_blah_7/send/m.room.message/*},
        ).to_return(status: 400, body: '{"errmsg":"M_UNKNOWN"}')
      expect(stub1).to have_been_requested.times(0)
      expect { described_class.trigger_notification(post, chan1, nil) }.to raise_exception(
        DiscourseChatIntegration::ProviderError,
      )
      expect(stub1).to have_been_requested.once
    end
  end

  describe ".generate_matrix_message" do
    it "escapes the display name, title and excerpt in the HTML body" do
      post.user.update!(name: "Tom <Ops> & co")
      post.topic.update!(title: "Why does 1 < 2 hold for AT&T")
      post.update!(raw: "See `<b>bold</b>` & more")

      message = described_class.generate_matrix_message(post)

      expect(message[:formatted_body]).to include("Tom &lt;Ops&gt; &amp; co")
      expect(message[:formatted_body]).to include("Why does 1 &lt; 2 hold for AT&amp;T")
      expect(message[:formatted_body]).to include("See &lt;b&gt;bold&lt;/b&gt; &amp; more")
      expect(message[:body]).to include("Tom <Ops> & co")
    end

    it "renders category hashtags in the excerpt as plain text" do
      Fabricate(:category, slug: "support")
      post.update!(raw: "Ask in #support")

      message = described_class.generate_matrix_message(post)

      expect(message[:formatted_body]).to include("Ask in #support")
    end
  end

  describe ".get_channel_by_name" do
    it "returns the right channel" do
      expected =
        DiscourseChatIntegration::Channel.create!(
          provider: "matrix",
          data: {
            name: "Awesome Channel",
            room_id: "!blah:matrix.org",
          },
        )
      expect(described_class.get_channel_by_name("Awesome Channel")).to eq(expected)
    end
  end
end
