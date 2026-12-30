# frozen_string_literal: true

RSpec.describe PrettyText do
  it "allows quoting chained messages" do
    cooked = PrettyText.cook <<~MD
    [chat quote="jan;101;2023-12-01T21:10:53Z" channel="Tech Talks" channelId="5" multiQuote="true" chained="true"]
    message 1
    [/chat]

    [chat quote="Kai;102;2023-12-01T21:10:53Z" chained="true"]
    message 2

    message 3
    [/chat]
    MD

    expect(cooked).to include('class="chat-transcript chat-transcript-chained"')
    expect(cooked).to include('data-channel-name="Tech Talks"')
    expect(cooked).to include('data-channel-id="5"')
  end

  it "looks up transcript hashtags for the user of each cook" do
    SiteSetting.chat_enabled = true
    category = Fabricate(:private_category, slug: "secret", group: Fabricate(:group))
    admin = Fabricate(:admin)
    user = Fabricate(:user)
    raw = <<~MD
    [chat quote="jan;101;2023-12-01T21:10:53Z"]
    #secret

    [chat quote="ana;102;2023-12-01T21:10:53Z"]
    nested #secret
    [/chat]
    [/chat]
    MD

    2.times do
      expect(PrettyText.markdown(raw, user_id: admin.id).scan(category.url).size).to eq(2)
      expect(PrettyText.markdown(raw, user_id: user.id)).not_to include(category.url)
    end
  end

  it "limits hashtag lookups separately for the post and all of its transcripts" do
    SiteSetting.chat_enabled = true
    %w[post1 post2 post3 chat1 chat2 chat3].each { |slug| Fabricate(:category, slug:) }
    raw = <<~MD
    #post1 #post2 #post3

    [chat quote="jan;101;2023-12-01T21:10:53Z"]
    #chat1
    [/chat]

    [chat quote="ana;102;2023-12-01T21:10:53Z"]
    #chat2 #chat3
    [/chat]
    MD

    stub_const(HashtagAutocompleteService, "HASHTAGS_PER_REQUEST", 2) do
      2.times do
        slugs = PrettyText.markdown(raw).scan(/data-slug="(\w+)"/).flatten
        expect(slugs).to eq(%w[post1 post2 chat1 chat2])
      end
    end
  end

  it "allows quoting non-chained messages" do
    cooked = PrettyText.cook <<~MD
    [chat quote="jan;101;2023-12-01T21:10:53Z" channel="Tech Talks" channelId="5"]
    message 1
    [/chat]

    [chat quote="Kai;102;2023-12-01T21:10:53Z"]
    message 2

    message 3
    [/chat]
    MD

    expect(cooked).to include('class="chat-transcript"')
    expect(cooked).to include('data-channel-name="Tech Talks"')
    expect(cooked).to include('data-channel-id="5"')
    expect(cooked).not_to include("chat-transcript-chained")
  end

  it "includes channel metadata" do
    cooked = PrettyText.cook <<~MD
    [chat quote="alice;103;2023-12-02T10:20:30Z" channel="Game Grove" channelId="5" multiQuote="true"]
    message
    [/chat]
    MD

    expect(cooked).to include(
      "<div class=\"chat-transcript-meta\">\nOriginally sent in <a href=\"/chat/c/-/5\">Game Grove</a></div>",
    )
  end

  it "includes message reactions" do
    cooked = PrettyText.cook <<~MD
    [chat quote="alice;103;2023-12-02T10:20:30Z" reactions="smile:alice,bob;heart:carol"]
    This is a test message with reactions
    [/chat]
    MD

    expect(cooked).to include(
      "<div class=\"chat-transcript-reaction\">\n<img width=\"20\" height=\"20\" src=\"/images/emoji/twitter/heart.png?v=#{Emoji::EMOJI_VERSION}\" title=\"heart\" loading=\"lazy\" alt=\"heart\" class=\"emoji\"> 1</div>",
    )
    expect(cooked).to include(
      "<div class=\"chat-transcript-reaction\">\n<img width=\"20\" height=\"20\" src=\"/images/emoji/twitter/smile.png?v=#{Emoji::EMOJI_VERSION}\" title=\"smile\" loading=\"lazy\" alt=\"smile\" class=\"emoji\"> 2</div>",
    )
  end

  it "allows quoting threads" do
    cooked = PrettyText.cook <<~MD
    [chat quote="jan;274;2023-12-06T04:15:00Z" channelId="2" threadId="140"]
    original message

    [chat quote="kai;274;2023-12-06T04:30:04Z" chained="true"]
    thread reply 1
    [/chat]

    [chat quote="jan;274;2023-12-06T05:00:00Z" chained="true"]
    thread reply 2
    [/chat]

    [/chat]
    MD
    expect(cooked).to include('class="chat-transcript-thread"')
    expect(cooked).to include("details")
    expect(cooked).to include("summary")
  end

  it "renders a thread as a normal message if there are no nested messages" do
    cooked = PrettyText.cook <<~MD
    [chat quote="jan;274;2023-12-06T04:15:00Z" channelId="2" threadId="140" threadTitle="NatureNotes"]
    original message
    [/chat]
    MD

    expect(cooked).not_to include('class="chat-transcript-thread"')
    expect(cooked).to include(
      "<div class=\"chat-transcript-messages\">\n<p>original message</p></div>",
    )
  end

  it "does not restore a transcript inside an attribute value" do
    cooked = PrettyText.cook <<~'MD'
    <div data-x='

    [chat quote="nobody;1;2026-01-01T00:00:00Z"]
    [x](http://a.example/x= "id=pwn style='color:red' y=")
    [/chat]

    </div ' title="safe"></div>
    MD

    doc = Nokogiri::HTML5.fragment(cooked)

    expect(doc.css("[style]")).to be_empty
    expect(doc.css("#pwn")).to be_empty
  end

  it "omits transcripts nested past the Markdown nesting limit" do
    usernames = Array.new(21) { |index| "user#{index}" }
    cooked = PrettyText.cook(<<~MD)
      #{usernames.map { |username| "[chat quote=#{username};1;2]" }.join("\n")}
      #{"[/chat]\n" * usernames.size}
    MD

    transcripts = Nokogiri::HTML5.fragment(cooked).css(".chat-transcript")
    expect(transcripts.map { |transcript| transcript["data-username"] }).to eq(usernames.first(20))
  end

  it "does not count sibling transcripts towards the nesting limit" do
    cooked = PrettyText.cook(<<~MD)
      [chat quote=parent;1;2]
      #{"[chat quote=sibling;3;4]\nreply\n[/chat]\n" * 21}
      [/chat]
    MD

    expect(Nokogiri::HTML5.fragment(cooked).css(".chat-transcript").size).to eq(22)
  end

  it "keeps transcript bodies sanitized when the parent cook disables sanitization" do
    cooked = PrettyText.cook(<<~MD, sanitize: false)
      <kbd data-label="outer">A</kbd>

      [chat quote="alice;101;2023-12-01T21:10:53Z"]
      <kbd data-label="inner">B</kbd>
      [/chat]
    MD

    doc = Nokogiri::HTML5.fragment(cooked)
    expect(doc.at_css('kbd[data-label="outer"]').text).to eq("A")
    quoted_key = doc.at_css(".chat-transcript-messages kbd")
    expect(quoted_key.text).to eq("B")
    expect(quoted_key["data-label"]).to be_nil
  end

  it "converts HTML entities" do
    cooked = PrettyText.cook("The micro sign: &#181;")
    expect(cooked).to include("The micro sign: µ")

    cooked = PrettyText.cook("Copyright &#169; symbol")
    expect(cooked).to include("Copyright © symbol")

    # not converted for security reasons
    cooked = PrettyText.cook("Less than &#60; and greater than &#62;")
    expect(cooked).to include("Less than &lt; and greater than &gt;")
  end
end
