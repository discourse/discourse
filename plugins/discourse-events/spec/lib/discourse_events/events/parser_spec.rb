# frozen_string_literal: true

describe DiscourseEvents::Events::Parser do
  subject(:parser) { DiscourseEvents::Events::Parser }

  let(:user) { Fabricate(:user) }

  def build_post(user, raw)
    Post.new(user:, raw:)
  end

  it "works with no event" do
    events = parser.extract_events(build_post(user, "this could be a nice event"))
    expect(events.length).to eq(0)
  end

  it "finds one event" do
    events = parser.extract_events(build_post(user, '[event start="foo" end="bar"]\n[/event]'))
    expect(events.length).to eq(1)
  end

  it "finds an event whose tag is not lowercase" do
    events = parser.extract_events(build_post(user, '[EVENT start="2020"]\n[/EVENT]'))
    expect(events.length).to eq(1)
  end

  it "finds multiple events" do
    post_event = build_post user, <<~TXT
      [event start="2020"]
      [/event]

      [event start="2021"]
      [/event]
    TXT

    events = parser.extract_events(post_event)
    expect(events.length).to eq(2)
  end

  it "parses options" do
    events = parser.extract_events(build_post(user, '[event start="foo" end="bar"]\n[/event]'))
    expect(events[0][:start]).to eq("foo")
    expect(events[0][:end]).to eq("bar")
  end

  it "parses showLocalTime" do
    events =
      parser.extract_events(build_post(user, '[event start="foo" showLocalTime="true"]\n[/event]'))
    expect(events[0][:"show-local-time"]).to eq("true")
  end

  it "parses recurrenceUntil" do
    events =
      parser.extract_events(
        build_post(user, '[event start="foo" recurrenceUntil="2025-06-21 23:59"]\n[/event]'),
      )
    expect(events[0][:"recurrence-until"]).to eq("2025-06-21 23:59")
  end

  it "parses recurringTopicMode" do
    events =
      parser.extract_events(
        build_post(user, '[event start="foo" recurringTopicMode="reuse_topic"]\n[/event]'),
      )
    expect(events[0][:"recurring-topic-mode"]).to eq("reuse_topic")
  end

  it "parses recurringTopicModeResetOnSuccessor" do
    events =
      parser.extract_events(
        build_post(
          user,
          '[event start="foo" recurringTopicMode="create_next_topic" recurringTopicModeResetOnSuccessor="true"]\n[/event]',
        ),
      )
    expect(events[0][:"recurring-topic-mode-reset-on-successor"]).to eq("true")
  end

  it "works with escaped string" do
    events =
      parser.extract_events(
        build_post(user, "I am going to get that fixed.\n\n[event start=\"bar\"]\n[/event]"),
      )
    expect(events[0][:start]).to eq("bar")
  end

  it "parses options where value has spaces" do
    events = parser.extract_events(build_post(user, '[event start="foo" name="bar baz"]\n[/event]'))
    expect(events[0][:name]).to eq("bar baz")
  end

  it "doesn’t parse invalid options" do
    events =
      parser.extract_events(
        build_post(
          user,
          "I am going to get that fixed.\n\n[event start=\"foo\" something=\"bar\"]\n[/event]",
        ),
      )
    expect(events[0][:something]).to be(nil)

    events =
      parser.extract_events(
        build_post(user, "I am going to get that fixed.\n\n[event something=\"bar\"]\n[/event]"),
      )
    expect(events).to eq([])
  end

  it "doesn’t parse an event in codeblock" do
    post_event = build_post user, <<-TXT
      Example event:
      ```
      [event start=\"bar\"]\n[/event]
      ```
    TXT

    events = parser.extract_events(post_event)

    expect(events).to eq([])
  end

  it "doesn’t parse in blockquote" do
    post_event = build_post user, <<-TXT
      [event start="2020"][/event]
    TXT

    events = parser.extract_events(post_event)
    expect(events).to eq([])
  end

  it "doesn’t escape event name" do
    events =
      parser.extract_events(
        build_post(user, '[event start="foo" name="bar <script> baz"]\n[/event]'),
      )
    expect(events[0][:name]).to eq("bar <script> baz")
  end

  it "doesn't escape urls" do
    post_event = build_post user, <<~TXT
        [event start="2020" url="https://example.com/?q=foo&all=true" image="upload://6c4fsAgNM6Npo7raNCPqVm2whzz.jpeg"]
        [/event]
      TXT

    events = parser.extract_events(post_event)
    expect(events[0][:url]).to eq("https://example.com/?q=foo&all=true")
    expect(events[0][:image]).to eq("upload://6c4fsAgNM6Npo7raNCPqVm2whzz.jpeg")
  end

  if defined?(Live::Room)
    context "with a room hashtag as the event URL" do
      fab!(:user)
      fab!(:room) { Fabricate(:live_room, name: "Watercooler", creator: user, public: false) }

      before { SiteSetting.live_enabled = true }

      def event_url(value, editor: nil)
        post = build_post(user, <<~RAW)
          [event start="2026-01-13 11:00" url="#{value}"]
          [/event]
        RAW
        post.last_editor_id = editor.id if editor
        parser.extract_events(post).first[:url]
      end

      it "requires the room suffix when a tag has the same name" do
        set_subfolder "/forum"
        Fabricate(:tag, name: "watercooler")

        expect(event_url("#watercooler")).to eq("#watercooler")
        expect(event_url("#Watercooler")).to eq("#Watercooler")
        expect(event_url("#watercooler::room")).to eq("#{Discourse.base_url}/live/r/watercooler")
      end

      it "resolves an unambiguous room hashtag" do
        expect(event_url("#watercooler")).to eq("#{Discourse.base_url}/live/r/watercooler")
      end

      it "leaves a private room visible only to the original author unresolved on edit" do
        editor = Fabricate(:user)

        expect(event_url("#watercooler::room", editor: editor)).to eq("#watercooler::room")
      end
    end
  end

  it "doesn't escape location" do
    post_event = build_post user, <<~TXT
        [event start="2020" location="Joe & Sons (downtown)"]
        [/event]
      TXT

    events = parser.extract_events(post_event)
    expect(events[0][:location]).to eq("Joe & Sons (downtown)")
  end

  it "decodes entities in location so escaped legacy raws self-heal" do
    post_event = build_post user, <<~TXT
        [event start="2020" location="Joe &amp; Sons"]
        [/event]
      TXT

    events = parser.extract_events(post_event)
    expect(events[0][:location]).to eq("Joe & Sons")
  end

  it "extracts description as inline markdown" do
    post_event = build_post user, <<~TXT
      [event start="2020"]
      Check out https://example.com for details
      [/event]
    TXT

    events = parser.extract_events(post_event)
    expect(events[0][:description]).to eq("Check out https://example.com for details")
  end

  it "preserves markdown links, emoji and mentions in the description" do
    post_event = build_post user, <<~TXT
      [event start="2020"]
      See [the agenda](https://agenda.example.com) :tada: with @system
      [/event]
    TXT

    events = parser.extract_events(post_event)
    expect(events[0][:description]).to eq(
      "See [the agenda](https://agenda.example.com) :tada: with @system",
    )
  end

  describe ".cook_inline" do
    it "keeps plain text as plain text" do
      expect(parser.cook_inline("Conference Room A")).to eq("Conference Room A")
    end

    it "renders markdown links" do
      expect(parser.cook_inline("[RSVP](https://zoom.example.com/j/123)")).to eq(
        '<a href="https://zoom.example.com/j/123" rel="noopener nofollow ugc">RSVP</a>',
      )
    end

    it "supports urls with balanced parentheses" do
      result = parser.cook_inline("[Map](https://en.wikipedia.org/wiki/Sting_(musician))")

      expect(Nokogiri::HTML5.fragment(result).at_css("a")["href"]).to eq(
        "https://en.wikipedia.org/wiki/Sting_(musician)",
      )
    end

    it "links bare urls without onebox markup" do
      result = parser.cook_inline("https://www.youtube.com/watch?v=abc")

      link = Nokogiri::HTML5.fragment(result).at_css("a")
      expect(link["href"]).to eq("https://www.youtube.com/watch?v=abc")
      expect(link["class"]).to be_blank
    end

    it "links scheme-less urls" do
      result = parser.cook_inline("zoom.us/j/123")

      expect(Nokogiri::HTML5.fragment(result).at_css("a")["href"]).to eq("http://zoom.us/j/123")
    end

    it "does not render markdown beyond links and emoji" do
      expect(parser.cook_inline("**Room 4** # not a heading")).to eq("**Room 4** # not a heading")
    end

    it "renders emoji" do
      expect(parser.cook_inline("Party :tada:")).to include("images/emoji")
    end

    it "renders newlines as line breaks" do
      expect(parser.cook_inline("line one\nline two")).to eq("line one<br>\nline two")
    end

    it "escapes html" do
      result = parser.cook_inline("<script>alert(1)</script> & <b>Room</b>")

      expect(result).not_to include("<script>")
      expect(result).not_to include("<b>")
      expect(result).to include("&amp;")
    end

    it "rejects non-http link destinations" do
      expect(parser.cook_inline("[click](javascript:alert(1))")).not_to include("href")
    end

    it "omits nofollow for posts that do not require it" do
      staff_user = Fabricate(:admin)
      post = Fabricate(:post, user: staff_user)

      expect(parser.cook_inline("See https://example.com", post: post)).to eq(
        'See <a href="https://example.com">https://example.com</a>',
      )
    end
  end

  describe ".inline_text" do
    it "flattens markdown links to their label" do
      expect(parser.inline_text("[RSVP](https://zoom.example.com) at Joe & Sons :tada:")).to eq(
        "RSVP at Joe & Sons :tada:",
      )
    end
  end

  context "with custom fields" do
    before { SiteSetting.discourse_post_event_allowed_custom_fields = "foo-bar|bar" }

    it "parses allowed custom fields" do
      post_event = build_post user, <<~TXT
        [event start="2020" fooBar="1" bar="2"]
        [/event]
      TXT

      events = parser.extract_events(post_event)
      expect(events[0][:"foo-bar"]).to eq("1")
      expect(events[0][:bar]).to eq("2")
    end

    it "keeps a built-in attribute's value when a custom field shares its name" do
      # Saved before the attribute became built-in; the setting now rejects it.
      SiteSetting.stubs(:discourse_post_event_allowed_custom_fields).returns("recording")
      post_event = build_post user, <<~TXT
        [event start="2020" recording="https://example.com/watch?v=1&t=2"]
        [/event]
      TXT

      events = parser.extract_events(post_event)
      expect(events[0][:recording]).to eq("https://example.com/watch?v=1&t=2")
    end

    it "doesn’t parse not allowed custom fields" do
      post_event = build_post user, <<~TXT
        [event start="2020" baz="1"]
        [/event]
      TXT

      events = parser.extract_events(post_event)
      expect(events[0][:baz]).to eq(nil)
    end
  end

  context "with mixed-case custom fields" do
    before do
      SiteSetting.discourse_post_event_allowed_custom_fields =
        "field_aa|fieldbb|field_CC|fieldDD|my.field"
    end

    it "parses fields regardless of case or separators" do
      post_event = build_post user, <<~TXT
        [event start="2020" fieldAa="1" fieldbb="2" fieldCc="3" fielddd="4" myField="5"]
        [/event]
      TXT

      event = parser.extract_events(post_event)[0]

      expect(event[:field_aa]).to eq("1")
      expect(event[:fieldbb]).to eq("2")
      expect(event[:field_CC]).to eq("3")
      expect(event[:fieldDD]).to eq("4")
      expect(event[:"my.field"]).to eq("5")
    end
  end

  describe ".valid_url?" do
    it "accepts URIs, with or without a scheme" do
      expect(described_class.valid_url?("https://zoom.us/j/1")).to eq(true)
      expect(described_class.valid_url?("meet.google.com/phv-rbyy-gsh")).to eq(true)
      expect(described_class.valid_url?("mailto:someone@example.com")).to eq(true)
      expect(described_class.valid_url?("https://münchen.example/fest")).to eq(true)
    end

    it "accepts a blank value so the field can be cleared" do
      expect(described_class.valid_url?(nil)).to eq(true)
      expect(described_class.valid_url?("  ")).to eq(true)
    end

    it "rejects anything that would resolve nowhere" do
      expect(described_class.valid_url?("Room 5")).to eq(false)
      expect(described_class.valid_url?("[RSVP](https://zoom.us/j/1)")).to eq(false)
      expect(described_class.valid_url?("https://example.com/\r\nX-INJECTED:evil")).to eq(false)
    end
  end

  describe ".valid_web_url?" do
    it "accepts http(s) links, with or without a scheme" do
      expect(described_class.valid_web_url?("https://youtu.be/abc")).to eq(true)
      expect(described_class.valid_web_url?("vimeo.com/123")).to eq(true)
      expect(described_class.valid_web_url?(nil)).to eq(true)
    end

    it "rejects other schemes" do
      expect(described_class.valid_web_url?("mailto:someone@example.com")).to eq(false)
      expect(described_class.valid_web_url?("javascript:alert(1)")).to eq(false)
      expect(described_class.valid_web_url?("Room 5")).to eq(false)
    end
  end

  describe ".url_restates_location?" do
    it "ignores scheme and a trailing slash" do
      expect(described_class.url_restates_location?("https://zoom.us/j/1/", "zoom.us/j/1")).to eq(
        true,
      )
    end

    it "sees through a markdown link, since location is cooked" do
      expect(
        described_class.url_restates_location?(
          "https://zoom.us/j/55",
          "[RSVP](https://zoom.us/j/55)",
        ),
      ).to eq(true)
    end

    it "keeps a venue and a separate registration page apart" do
      expect(
        described_class.url_restates_location?("https://ti.to/x", "Discourse HQ, Denver"),
      ).to eq(false)
      expect(
        described_class.url_restates_location?(
          "https://meet.google.com/cuo",
          "meet.google.com/phv",
        ),
      ).to eq(false)
    end

    it "is false when either side is blank" do
      expect(described_class.url_restates_location?("https://zoom.us/j/1", nil)).to eq(false)
      expect(described_class.url_restates_location?(nil, "zoom.us/j/1")).to eq(false)
    end
  end

  describe ".cook_location" do
    def present(location)
      described_class.cook_location(location)
    end

    it "upgrades an inferred scheme to https and keeps it off screen" do
      expect(present("meet.google.com/abc")).to eq(
        '<a href="https://meet.google.com/abc" rel="noopener nofollow ugc">meet.google.com/abc</a>',
      )
    end

    it "hides a scheme the author did write" do
      expect(present("https://zoom.us/j/1")).to include(">zoom.us/j/1</a>")
      expect(present("https://zoom.us/j/1")).to include('href="https://zoom.us/j/1"')
    end

    it "does not silently upgrade an explicit http link" do
      expect(present("http://intranet.example/room")).to include(
        'href="http://intranet.example/room"',
      )
      expect(present("http://intranet.example/room")).to include(">intranet.example/room</a>")
    end

    it "leaves custom link text and plain text alone" do
      expect(present("[RSVP](https://zoom.us/j/55)")).to include(">RSVP</a>")
      expect(present("Room 5")).to eq("Room 5")
    end
  end

  describe ".extract_events" do
    it "keeps restricted category hashtags raw in parsed events on public topics" do
      SiteSetting.discourse_events_enabled = true
      SiteSetting.discourse_post_event_enabled = true
      admin = Fabricate(:admin)
      public_category = Fabricate(:category)
      restricted_category = Fabricate(:private_category, group: Fabricate(:group))

      post = create_post(user: admin, category: public_category, raw: <<~MD)
        [event start="2026-12-30 10:00"]
        Review ##{restricted_category.slug}
        [/event]
      MD

      events = described_class.extract_events(post)
      expect(events.first[:description]).not_to include(restricted_category.name)
      expect(events.first[:description]).to include("##{restricted_category.slug}")
    end
  end
end
