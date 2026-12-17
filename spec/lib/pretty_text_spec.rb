# frozen_string_literal: true

require "pretty_text"

RSpec.describe PrettyText do
  fab!(:user)
  fab!(:post)

  before { SiteSetting.enable_markdown_typographer = false }

  def n(html)
    html.strip
  end

  def cook(*args)
    PrettyText.cook(*args)
  end

  let(:wrapped_image) do
    "<div class=\"lightbox-wrapper\"><a href=\"//localhost:3000/uploads/default/4399/33691397e78b4d75.png\" class=\"lightbox\" title=\"Screen Shot 2014-04-14 at 9.47.10 PM.png\"><img src=\"//localhost:3000/uploads/default/_optimized/bd9/b20/bbbcd6a0c0_655x500.png\" width=\"655\" height=\"500\"><div class=\"meta\">\n<span class=\"filename\">Screen Shot 2014-04-14 at 9.47.10 PM.png</span><span class=\"informations\">966x737 1.47 MB</span><span class=\"expand\"></span>\n</div></a></div>"
  end

  describe "Quoting" do
    context "with avatar" do
      let(:default_avatar) do
        "//test.localhost/uploads/default/avatars/42d/57c/46ce7ee487/{size}.png"
      end

      before { User.stubs(:default_template).returns(default_avatar) }

      it "correctly extracts usernames from the new quote format" do
        topic = Fabricate(:topic, title: "this is a test topic :slight_smile:")
        expected = <<~HTML
          <aside class="quote no-group" data-username="codinghorror" data-display-name="Jeff" data-post="2" data-topic="#{topic.id}">
          <div class="title">
          <div class="quote-controls"></div>
          <a href="http://test.localhost/t/this-is-a-test-topic/#{topic.id}/2">This is a test topic <img width="20" height="20" src="/images/emoji/twitter/slight_smile.png?v=#{Emoji::EMOJI_VERSION}" title="slight_smile" loading="lazy" alt="slight_smile" class="emoji"></a></div>
          <blockquote>
          <p>ddd</p>
          </blockquote>
          </aside>
        HTML

        expect(
          cook(
            "[quote=\"Jeff, post:2, topic:#{topic.id}, username:codinghorror\"]\nddd\n[/quote]",
            topic_id: 1,
          ),
        ).to eq(n(expected))
      end

      it "do off topic quoting with emoji unescape" do
        topic = Fabricate(:topic, title: "this is a test topic :slight_smile:")
        expected = <<~HTML
          <aside class="quote no-group" data-username="EvilTrout" data-post="2" data-topic="#{topic.id}">
          <div class="title">
          <div class="quote-controls"></div>
          <a href="http://test.localhost/t/this-is-a-test-topic/#{topic.id}/2">This is a test topic <img width="20" height="20" src="/images/emoji/twitter/slight_smile.png?v=#{Emoji::EMOJI_VERSION}" title="slight_smile" loading="lazy" alt="slight_smile" class="emoji"></a></div>
          <blockquote>
          <p>ddd</p>
          </blockquote>
          </aside>
        HTML

        expect(
          cook("[quote=\"EvilTrout, post:2, topic:#{topic.id}\"]\nddd\n[/quote]", topic_id: 1),
        ).to eq(n(expected))
      end

      context "with emojis" do
        let(:md) { <<~MD }
          > This is a quote with a regular emoji :upside_down_face:

          > This is a quote with an emoji shortcut :)

          > This is a quote with a Unicode emoji 😎
          MD

        it "does not unescape emojis when emojis are disabled" do
          SiteSetting.enable_emoji = false

          html = <<~HTML
            <blockquote>
            <p>This is a quote with a regular emoji :upside_down_face:</p>
            </blockquote>
            <blockquote>
            <p>This is a quote with an emoji shortcut :)</p>
            </blockquote>
            <blockquote>
            <p>This is a quote with a Unicode emoji 😎</p>
            </blockquote>
          HTML

          expect(cook(md)).to eq(html.strip)
        end

        it "does not convert emoji shortcuts when emoji shortcuts are disabled" do
          SiteSetting.enable_emoji_shortcuts = false

          html = <<~HTML
            <blockquote>
            <p>This is a quote with a regular emoji <img src="/images/emoji/twitter/upside_down_face.png?v=#{Emoji::EMOJI_VERSION}" title=":upside_down_face:" class="emoji" alt=":upside_down_face:" loading="lazy" width="20" height="20"></p>
            </blockquote>
            <blockquote>
            <p>This is a quote with an emoji shortcut :)</p>
            </blockquote>
            <blockquote>
            <p>This is a quote with a Unicode emoji <img src="/images/emoji/twitter/smiling_face_with_sunglasses.png?v=#{Emoji::EMOJI_VERSION}" title=":smiling_face_with_sunglasses:" class="emoji" alt=":smiling_face_with_sunglasses:" loading="lazy" width="20" height="20"></p>
            </blockquote>
          HTML

          expect(cook(md)).to eq(html.strip)
        end

        it "unescapes all emojis" do
          html = <<~HTML
            <blockquote>
            <p>This is a quote with a regular emoji <img src="/images/emoji/twitter/upside_down_face.png?v=#{Emoji::EMOJI_VERSION}" title=":upside_down_face:" class="emoji" alt=":upside_down_face:" loading="lazy" width="20" height="20"></p>
            </blockquote>
            <blockquote>
            <p>This is a quote with an emoji shortcut <img src="/images/emoji/twitter/slight_smile.png?v=#{Emoji::EMOJI_VERSION}" title=":slight_smile:" class="emoji" alt=":slight_smile:" loading="lazy" width="20" height="20"></p>
            </blockquote>
            <blockquote>
            <p>This is a quote with a Unicode emoji <img src="/images/emoji/twitter/smiling_face_with_sunglasses.png?v=#{Emoji::EMOJI_VERSION}" title=":smiling_face_with_sunglasses:" class="emoji" alt=":smiling_face_with_sunglasses:" loading="lazy" width="20" height="20"></p>
            </blockquote>
          HTML

          expect(cook(md)).to eq(html.strip)
        end

        it "adds an only-emoji class when a line has only one emoji" do
          md = <<~MD
            ☹️
            foo 😀
            foo 😀 bar
            :smile_cat:
            :smile_cat: :smile_cat:
            :smile_cat: :smile_cat: :smile_cat: :smile_cat:
            baz? :smile_cat:
            😀
            😉 foo
            😉 😉
             😉 😉
            😉 😉 😉
            😉😉😉
            😉 😉 😉
            😉d😉 😉
            😉 😉 😉d
            😉😉😉😉
          MD

          html = <<~HTML
            <p><img src="/images/emoji/twitter/frowning.png?v=#{Emoji::EMOJI_VERSION}" title=":frowning:" class="emoji only-emoji" alt=":frowning:" loading="lazy" width="20" height="20"><br>
            foo <img src="/images/emoji/twitter/grinning_face.png?v=#{Emoji::EMOJI_VERSION}" title=":grinning_face:" class="emoji" alt=":grinning_face:" loading="lazy" width="20" height="20"><br>
            foo <img src="/images/emoji/twitter/grinning_face.png?v=#{Emoji::EMOJI_VERSION}" title=":grinning_face:" class="emoji" alt=":grinning_face:" loading="lazy" width="20" height="20"> bar<br>
            <img src="/images/emoji/twitter/smile_cat.png?v=#{Emoji::EMOJI_VERSION}" title=":smile_cat:" class="emoji only-emoji" alt=":smile_cat:" loading="lazy" width="20" height="20"><br>
            <img src="/images/emoji/twitter/smile_cat.png?v=#{Emoji::EMOJI_VERSION}" title=":smile_cat:" class="emoji only-emoji" alt=":smile_cat:" loading="lazy" width="20" height="20"> <img src="/images/emoji/twitter/smile_cat.png?v=#{Emoji::EMOJI_VERSION}" title=":smile_cat:" class="emoji only-emoji" alt=":smile_cat:" loading="lazy" width="20" height="20"><br>
            <img src="/images/emoji/twitter/smile_cat.png?v=#{Emoji::EMOJI_VERSION}" title=":smile_cat:" class="emoji" alt=":smile_cat:" loading="lazy" width="20" height="20"> <img src="/images/emoji/twitter/smile_cat.png?v=#{Emoji::EMOJI_VERSION}" title=":smile_cat:" class="emoji" alt=":smile_cat:" loading="lazy" width="20" height="20"> <img src="/images/emoji/twitter/smile_cat.png?v=#{Emoji::EMOJI_VERSION}" title=":smile_cat:" class="emoji" alt=":smile_cat:" loading="lazy" width="20" height="20"> <img src="/images/emoji/twitter/smile_cat.png?v=#{Emoji::EMOJI_VERSION}" title=":smile_cat:" class="emoji" alt=":smile_cat:" loading="lazy" width="20" height="20"><br>
            baz? <img src="/images/emoji/twitter/smile_cat.png?v=#{Emoji::EMOJI_VERSION}" title=":smile_cat:" class="emoji" alt=":smile_cat:" loading="lazy" width="20" height="20"><br>
            <img src="/images/emoji/twitter/grinning_face.png?v=#{Emoji::EMOJI_VERSION}" title=":grinning_face:" class="emoji only-emoji" alt=":grinning_face:" loading="lazy" width="20" height="20"><br>
            <img src="/images/emoji/twitter/wink.png?v=#{Emoji::EMOJI_VERSION}" title=":wink:" class="emoji" alt=":wink:" loading="lazy" width="20" height="20"> foo<br>
            <img src="/images/emoji/twitter/wink.png?v=#{Emoji::EMOJI_VERSION}" title=":wink:" class="emoji only-emoji" alt=":wink:" loading="lazy" width="20" height="20"> <img src="/images/emoji/twitter/wink.png?v=#{Emoji::EMOJI_VERSION}" title=":wink:" class="emoji only-emoji" alt=":wink:" loading="lazy" width="20" height="20"><br>
            <img src="/images/emoji/twitter/wink.png?v=#{Emoji::EMOJI_VERSION}" title=":wink:" class="emoji only-emoji" alt=":wink:" loading="lazy" width="20" height="20"> <img src="/images/emoji/twitter/wink.png?v=#{Emoji::EMOJI_VERSION}" title=":wink:" class="emoji only-emoji" alt=":wink:" loading="lazy" width="20" height="20"><br>
            <img src="/images/emoji/twitter/wink.png?v=#{Emoji::EMOJI_VERSION}" title=":wink:" class="emoji only-emoji" alt=":wink:" loading="lazy" width="20" height="20"> <img src="/images/emoji/twitter/wink.png?v=#{Emoji::EMOJI_VERSION}" title=":wink:" class="emoji only-emoji" alt=":wink:" loading="lazy" width="20" height="20"> <img src="/images/emoji/twitter/wink.png?v=#{Emoji::EMOJI_VERSION}" title=":wink:" class="emoji only-emoji" alt=":wink:" loading="lazy" width="20" height="20"><br>
            <img src="/images/emoji/twitter/wink.png?v=#{Emoji::EMOJI_VERSION}" title=":wink:" class="emoji only-emoji" alt=":wink:" loading="lazy" width="20" height="20"><img src="/images/emoji/twitter/wink.png?v=#{Emoji::EMOJI_VERSION}" title=":wink:" class="emoji only-emoji" alt=":wink:" loading="lazy" width="20" height="20"><img src="/images/emoji/twitter/wink.png?v=#{Emoji::EMOJI_VERSION}" title=":wink:" class="emoji only-emoji" alt=":wink:" loading="lazy" width="20" height="20"><br>
            <img src="/images/emoji/twitter/wink.png?v=#{Emoji::EMOJI_VERSION}" title=":wink:" class="emoji only-emoji" alt=":wink:" loading="lazy" width="20" height="20"> <img src="/images/emoji/twitter/wink.png?v=#{Emoji::EMOJI_VERSION}" title=":wink:" class="emoji only-emoji" alt=":wink:" loading="lazy" width="20" height="20"> <img src="/images/emoji/twitter/wink.png?v=#{Emoji::EMOJI_VERSION}" title=":wink:" class="emoji only-emoji" alt=":wink:" loading="lazy" width="20" height="20"><br>
            <img src="/images/emoji/twitter/wink.png?v=#{Emoji::EMOJI_VERSION}" title=":wink:" class="emoji" alt=":wink:" loading="lazy" width="20" height="20">d​<img src="/images/emoji/twitter/wink.png?v=#{Emoji::EMOJI_VERSION}" title=":wink:" class="emoji" alt=":wink:" loading="lazy" width="20" height="20"> <img src="/images/emoji/twitter/wink.png?v=#{Emoji::EMOJI_VERSION}" title=":wink:" class="emoji" alt=":wink:" loading="lazy" width="20" height="20"><br>
            <img src="/images/emoji/twitter/wink.png?v=#{Emoji::EMOJI_VERSION}" title=":wink:" class="emoji" alt=":wink:" loading="lazy" width="20" height="20"> <img src="/images/emoji/twitter/wink.png?v=#{Emoji::EMOJI_VERSION}" title=":wink:" class="emoji" alt=":wink:" loading="lazy" width="20" height="20"> <img src="/images/emoji/twitter/wink.png?v=#{Emoji::EMOJI_VERSION}" title=":wink:" class="emoji" alt=":wink:" loading="lazy" width="20" height="20">d<br>
            <img src="/images/emoji/twitter/wink.png?v=#{Emoji::EMOJI_VERSION}" title=":wink:" class="emoji" alt=":wink:" loading="lazy" width="20" height="20"><img src="/images/emoji/twitter/wink.png?v=#{Emoji::EMOJI_VERSION}" title=":wink:" class="emoji" alt=":wink:" loading="lazy" width="20" height="20"><img src="/images/emoji/twitter/wink.png?v=#{Emoji::EMOJI_VERSION}" title=":wink:" class="emoji" alt=":wink:" loading="lazy" width="20" height="20"><img src="/images/emoji/twitter/wink.png?v=#{Emoji::EMOJI_VERSION}" title=":wink:" class="emoji" alt=":wink:" loading="lazy" width="20" height="20"></p>
          HTML

          expect(cook(md)).to eq(html.strip)
        end

        it "does use emoji CDN when enabled" do
          SiteSetting.external_emoji_url = "https://emoji.cdn.com"

          html = <<~HTML
            <blockquote>
            <p>This is a quote with a regular emoji <img src="https://emoji.cdn.com/twitter/upside_down_face.png?v=#{Emoji::EMOJI_VERSION}" title=":upside_down_face:" class="emoji" alt=":upside_down_face:" loading="lazy" width="20" height="20"></p>
            </blockquote>
            <blockquote>
            <p>This is a quote with an emoji shortcut <img src="https://emoji.cdn.com/twitter/slight_smile.png?v=#{Emoji::EMOJI_VERSION}" title=":slight_smile:" class="emoji" alt=":slight_smile:" loading="lazy" width="20" height="20"></p>
            </blockquote>
            <blockquote>
            <p>This is a quote with a Unicode emoji <img src="https://emoji.cdn.com/twitter/smiling_face_with_sunglasses.png?v=#{Emoji::EMOJI_VERSION}" title=":smiling_face_with_sunglasses:" class="emoji" alt=":smiling_face_with_sunglasses:" loading="lazy" width="20" height="20"></p>
            </blockquote>
          HTML

          expect(cook(md)).to eq(html.strip)
        end

        it "does use emoji CDN when others CDNs are also enabled" do
          set_cdn_url("https://cdn.com")
          setup_s3
          SiteSetting.s3_cdn_url = "https://s3.cdn.com"
          SiteSetting.external_emoji_url = "https://emoji.cdn.com"

          html = <<~HTML
            <blockquote>
            <p>This is a quote with a regular emoji <img src="https://emoji.cdn.com/twitter/upside_down_face.png?v=#{Emoji::EMOJI_VERSION}" title=":upside_down_face:" class="emoji" alt=":upside_down_face:" loading="lazy" width="20" height="20"></p>
            </blockquote>
            <blockquote>
            <p>This is a quote with an emoji shortcut <img src="https://emoji.cdn.com/twitter/slight_smile.png?v=#{Emoji::EMOJI_VERSION}" title=":slight_smile:" class="emoji" alt=":slight_smile:" loading="lazy" width="20" height="20"></p>
            </blockquote>
            <blockquote>
            <p>This is a quote with a Unicode emoji <img src="https://emoji.cdn.com/twitter/smiling_face_with_sunglasses.png?v=#{Emoji::EMOJI_VERSION}" title=":smiling_face_with_sunglasses:" class="emoji" alt=":smiling_face_with_sunglasses:" loading="lazy" width="20" height="20"></p>
            </blockquote>
          HTML

          expect(cook(md)).to eq(html.strip)
        end
      end

      it "do off topic quoting of posts from secure categories" do
        category = Fabricate(:category, read_restricted: true)
        topic = Fabricate(:topic, title: "this is topic with secret category", category: category)

        expected = <<~HTML
          <aside class="quote no-group" data-username="maja" data-post="3" data-topic="#{topic.id}">
          <div class="title">
          <div class="quote-controls"></div>
          <a href="/t/#{topic.id}/3">#{I18n.t("on_another_topic")}</a></div>
          <blockquote>
          <p>I have nothing to say.</p>
          </blockquote>
          </aside>
        HTML

        expect(
          cook(
            "[quote=\"maja, post:3, topic:#{topic.id}\"]\nI have nothing to say.\n[/quote]",
            topic_id: 1,
          ),
        ).to eq(n(expected))
      end

      it "do off topic quoting with the force_quote_link opt and no topic_id opt provided" do
        topic = Fabricate(:topic, title: "This is an off-topic topic")

        expected = <<~HTML
          <aside class="quote no-group" data-username="maja" data-post="3" data-topic="#{topic.id}">
          <div class="title">
          <div class="quote-controls"></div>
          <a href="http://test.localhost/t/this-is-an-off-topic-topic/#{topic.id}/3">#{topic.title}</a></div>
          <blockquote>
          <p>I have nothing to say.</p>
          </blockquote>
          </aside>
        HTML

        cooked =
          cook(
            "[quote=\"maja, post:3, topic:#{topic.id}\"]\nI have nothing to say.\n[/quote]",
            force_quote_link: true,
          )
        expect(cooked).to eq(n(expected))
      end

      it "indifferent about missing quotations" do
        md = <<~MD
          [quote=#{user.username}, post:123, topic:456, full:true]

          ddd

          [/quote]
        MD
        html = <<~HTML
          <aside class="quote no-group" data-username="#{user.username}" data-post="123" data-topic="456" data-full="true">
          <div class="title">
          <div class="quote-controls"></div>
          <img alt="" width="24" height="24" src="//test.localhost/uploads/default/avatars/42d/57c/46ce7ee487/48.png" class="avatar"> #{user.username}:</div>
          <blockquote>
          <p>ddd</p>
          </blockquote>
          </aside>
        HTML

        expect(PrettyText.cook(md)).to eq(html.strip)
      end

      it "indifferent about curlies and no curlies" do
        md = <<~MD
          [quote=“#{user.username}, post:123, topic:456, full:true”]

          ddd

          [/quote]
        MD
        html = <<~HTML
          <aside class="quote no-group" data-username="#{user.username}" data-post="123" data-topic="456" data-full="true">
          <div class="title">
          <div class="quote-controls"></div>
          <img alt="" width="24" height="24" src="//test.localhost/uploads/default/avatars/42d/57c/46ce7ee487/48.png" class="avatar"> #{user.username}:</div>
          <blockquote>
          <p>ddd</p>
          </blockquote>
          </aside>
        HTML

        expect(PrettyText.cook(md)).to eq(html.strip)
      end

      it "trims spaces on quote params" do
        md = <<~MD
          [quote="#{user.username}, post:555, topic: 666"]
          ddd
          [/quote]
        MD

        html = <<~HTML
          <aside class="quote no-group" data-username="#{user.username}" data-post="555" data-topic="666">
          <div class="title">
          <div class="quote-controls"></div>
          <img alt="" width="24" height="24" src="//test.localhost/uploads/default/avatars/42d/57c/46ce7ee487/48.png" class="avatar"> #{user.username}:</div>
          <blockquote>
          <p>ddd</p>
          </blockquote>
          </aside>
        HTML

        expect(PrettyText.cook(md)).to eq(html.strip)
      end
    end

    context "with primary user group" do
      let(:default_avatar) do
        "//test.localhost/uploads/default/avatars/42d/57c/46ce7ee487/{size}.png"
      end

      fab!(:group)
      fab!(:user) { Fabricate(:user, primary_group: group) }

      before { User.stubs(:default_template).returns(default_avatar) }

      it "adds primary group class to referenced users quote" do
        topic = Fabricate(:topic, title: "this is a test topic")
        expected = <<~HTML
          <aside class="quote group-#{group.name}" data-username="#{user.username}" data-post="2" data-topic="#{topic.id}">
          <div class="title">
          <div class="quote-controls"></div>
          <img alt="" width="24" height="24" src="//test.localhost/uploads/default/avatars/42d/57c/46ce7ee487/48.png" class="avatar"><a href="http://test.localhost/t/this-is-a-test-topic/#{topic.id}/2">This is a test topic</a></div>
          <blockquote>
          <p>ddd</p>
          </blockquote>
          </aside>
        HTML

        expect(
          cook(
            "[quote=\"#{user.username}, post:2, topic:#{topic.id}\"]\nddd\n[/quote]",
            topic_id: 1,
          ),
        ).to eq(n(expected))
      end
    end

    it "can handle inline block bbcode" do
      cooked = PrettyText.cook("[quote]te **s** t[/quote]")

      html = <<~HTML
        <aside class="quote no-group">
        <blockquote>
        <p>te <strong>s</strong> t</p>
        </blockquote>
        </aside>
      HTML

      expect(cooked).to eq(html.strip)
    end

    it "does not treat inline block bbcode followed by another tag as a block" do
      expect(PrettyText.cook("[quote]te **s** t[/quote][x]")).not_to include("aside")
    end

    it "handles bbcode edge cases" do
      expect(PrettyText.cook "[constructor]\ntest").to eq("<p>[constructor]<br>\ntest</p>")
    end

    it "can handle quote edge cases" do
      expect(PrettyText.cook("[quote]abc\ntest\n[/quote]")).not_to include("aside")
      expect(PrettyText.cook("[quote]  \ntest\n[/quote]  ")).to include("aside")
      expect(PrettyText.cook("a\n[quote]\ntest\n[/quote]\n\n\na")).to include("aside")
      expect(PrettyText.cook("- a\n[quote]\ntest\n[/quote]\n\n\na")).to include("aside")
      expect(PrettyText.cook("[quote]\ntest")).not_to include("aside")
      expect(PrettyText.cook("[quote]\ntest\n[/quote]z")).not_to include("aside")

      nested = <<~MD
        [quote]
        a
        [quote]
        b
        [/quote]
        c
        [/quote]
      MD

      cooked = PrettyText.cook(nested)
      expect(cooked.scan("aside").length).to eq(4)
      expect(cooked.scan("quote]").length).to eq(0)
    end

    context "with letter avatar" do
      context "with subfolder" do
        it "has correct avatar url" do
          set_subfolder "/forum"
          md = <<~MD
            [quote="#{user.username}, post:123, topic:456, full:true"]
            ddd
            [/quote]
          MD
          expect(PrettyText.cook(md)).to include("/forum/letter_avatar_proxy")
        end
      end
    end
  end

  describe "Mentions" do
    it "can handle mentions after abbr" do
      expect(PrettyText.cook("test <abbr>test</abbr>\n\n@bob")).to eq(
        "<p>test <abbr>test</abbr></p>\n<p><span class=\"mention\">@bob</span></p>",
      )
    end

    it "handles 3 mentions in a row" do
      expect(
        PrettyText.cook("@hello @hello @hello"),
      ).to match_html "<p><span class=\"mention\">@hello</span> <span class=\"mention\">@hello</span> <span class=\"mention\">@hello</span></p>"
    end

    it "can handle mention edge cases" do
      expect(PrettyText.cook("hi\n@s")).to eq("<p>hi<br>\n<span class=\"mention\">@s</span></p>")
      expect(PrettyText.cook("hi\n@ss")).to eq("<p>hi<br>\n<span class=\"mention\">@ss</span></p>")
      expect(PrettyText.cook("hi\n@s.")).to eq("<p>hi<br>\n<span class=\"mention\">@s</span>.</p>")
      expect(PrettyText.cook("hi\n@s.s")).to eq(
        "<p>hi<br>\n<span class=\"mention\">@s.s</span></p>",
      )
      expect(PrettyText.cook("hi\n@.s.s")).to eq("<p>hi<br>\n@.s.s</p>")
    end

    it "handles user and group mentions correctly" do
      %w[User user2].each { |username| Fabricate(:user, username: username) }

      Fabricate(:group, name: "Group", mentionable_level: Group::ALIAS_LEVELS[:everyone])
      Fabricate(
        :group,
        name: "Group2",
        mentionable_level: Group::ALIAS_LEVELS[:members_mods_and_admins],
      )

      [
        [
          "hi @uSer! @user2 hi",
          '<p>hi <a class="mention" href="/u/user">@uSer</a>! <a class="mention" href="/u/user2">@user2</a> hi</p>',
        ],
        [
          "hi\n@user. @GROUP @somemention @group2",
          %Q|<p>hi<br>\n<a class="mention" href="/u/user">@user</a>. <a class="mention-group notify" href="/groups/group">@GROUP</a> <span class="mention">@somemention</span> <a class="mention-group" href="/groups/group2">@group2</a></p>|,
        ],
      ].each { |input, expected| expect(PrettyText.cook(input)).to eq(expected) }
    end

    context "with subfolder" do
      it "handles user and group mentions correctly" do
        set_subfolder "/forum"

        Fabricate(:user, username: "user1")
        Fabricate(:group, name: "groupA", mentionable_level: Group::ALIAS_LEVELS[:everyone])

        input = "hi there @user1 and @groupA"
        expected =
          '<p>hi there <a class="mention" href="/forum/u/user1">@user1</a> and <a class="mention-group notify" href="/forum/groups/groupa">@groupA</a></p>'

        expect(PrettyText.cook(input)).to eq(expected)
      end
    end

    it "does not assign the notify class to a group that can't be mentioned" do
      group =
        Fabricate(
          :group,
          visibility_level: Group.visibility_levels[:members],
          mentionable_level: Group::ALIAS_LEVELS[:nobody],
        )

      expect(PrettyText.cook("test @#{group.name} test")).to eq(
        %Q|<p>test <a class="mention-group" href="/groups/#{group.name}">@#{group.name}</a> test</p>|,
      )
    end

    it "assigns the notify class if the user can mention" do
      group =
        Fabricate(
          :group,
          visibility_level: Group.visibility_levels[:members],
          mentionable_level: Group::ALIAS_LEVELS[:members_mods_and_admins],
        )

      expect(PrettyText.cook("test @#{group.name} test", user_id: Fabricate(:admin).id)).to eq(
        %Q|<p>test <a class="mention-group notify" href="/groups/#{group.name}">@#{group.name}</a> test</p>|,
      )
    end

    it "does not mention staged users" do
      user = Fabricate(:user, staged: true)

      expect(PrettyText.cook("something @#{user.username} something")).to eq(
        %Q|<p>something <span class="mention">@#{user.username}</span> something</p>|,
      )
    end

    context "when mentions are disabled" do
      before { SiteSetting.enable_mentions = false }

      it "does not convert mentions to links" do
        expect(PrettyText.cook("hi @user")).to eq("<p>hi @user</p>")
      end
    end

    it "preserves mentions inside an HTML hyperlink" do
      expect(PrettyText.cook("<a> @inner</a> ")).to match_html "<p><a> @inner</a></p>"
    end

    it "can handle mentions inside a hyperlink" do
      expect(
        PrettyText.cook("[link @inner](http://site.com)"),
      ).to match_html '<p><a href="http://site.com" rel="noopener nofollow ugc">link @inner</a></p>'
    end

    it "can handle a list of mentions" do
      expect(PrettyText.cook("@a,@b")).to match_html(
        '<p><span class="mention">@a</span>,<span class="mention">@b</span></p>',
      )
    end

    it "handles group mentions with a hyphen and without" do
      expect(
        PrettyText.cook("@hello @hello-hello"),
      ).to match_html "<p><span class=\"mention\">@hello</span> <span class=\"mention\">@hello-hello</span></p>"
    end

    it "allows for @mentions to have punctuation" do
      expect(PrettyText.cook("hello @bob's @bob,@bob; @bob\"")).to match_html(
        "<p>hello <span class=\"mention\">@bob</span>'s <span class=\"mention\">@bob</span>,<span class=\"mention\">@bob</span>; <span class=\"mention\">@bob</span>\"</p>",
      )
    end

    it "does not treat a medium link as a mention" do
      expect(PrettyText.cook(". http://test/@sam")).not_to include("mention")
    end

    context "with Unicode usernames disabled" do
      before { SiteSetting.unicode_usernames = false }

      it "does not detect mention" do
        expect(PrettyText.cook("Hello @狮子")).to_not include("mention")
      end
    end

    context "with Unicode usernames enabled" do
      before { SiteSetting.unicode_usernames = true }

      it "does detect mention" do
        expect(
          PrettyText.cook("Hello @狮子"),
        ).to match_html '<p>Hello <span class="mention">@狮子</span></p>'
      end
    end

    context "with pretty_text_extract_mentions modifier" do
      let(:modifier_block) do
        Proc.new do |mentions, cooked_text|
          custom_mentions =
            cooked_text
              .css(".custom-mention")
              .map do |e|
                if (name = e.inner_text)
                  name = name[1..-1]
                  name = User.normalize_username(name)
                  name
                end
              end

          mentions + custom_mentions
        end
      end

      it "allows changing the mentions extracted" do
        cooked_html = <<~HTML
        <p>
          <a class="mention" href="/u/test">@test</a>,
          <a class="mention-group" href="/g/test-group">@test-group</a>,
          <a class="custom-mention" href="/custom-mention">@test-custom</a>,
          <a class="mention" href="/u/test1">test1</a>,
          this is a test
        </p>
        HTML

        extracted_mentions = PrettyText.extract_mentions(Nokogiri::HTML5.fragment(cooked_html))
        expect(extracted_mentions).to contain_exactly("test", "test-group")

        plugin_instance = Plugin::Instance.new

        plugin_instance.register_modifier(:pretty_text_extract_mentions, &modifier_block)

        extracted_mentions = PrettyText.extract_mentions(Nokogiri::HTML5.fragment(cooked_html))
        expect(extracted_mentions).to include("test", "test-group", "test-custom")
      ensure
        DiscoursePluginRegistry.unregister_modifier(
          plugin_instance,
          :pretty_text_extract_mentions,
          &modifier_block
        )
      end
    end
  end

  describe "code fences" do
    it "indents code correctly" do
      code = <<~MD
         X
         ```
              #
              x
         ```
      MD
      cooked = PrettyText.cook(code)

      html = <<~HTML
        <p>X</p>
        <pre><code class="lang-auto">     #
             x
        </code></pre>
      HTML

      expect(cooked).to eq(html.strip)
    end

    it "doesn't replace emoji in code blocks with our emoji sets if emoji is enabled" do
      expect(PrettyText.cook("```\n💣`\n```\n")).not_to match(/\:bomb\:/)
    end

    it "can include code class correctly" do
      SiteSetting.highlighted_languages += "|c++|structured-text|p21"

      # keep in mind spaces should be trimmed per spec
      expect(PrettyText.cook("```   ruby the mooby\n`````")).to eq(
        '<pre data-code-wrap="ruby"><code class="lang-ruby"></code></pre>',
      )
      expect(PrettyText.cook("```cpp\ncpp\n```")).to match_html(
        "<pre data-code-wrap=\"cpp\"><code class='lang-cpp'>cpp\n</code></pre>",
      )
      expect(PrettyText.cook("```\ncpp\n```")).to match_html(
        "<pre><code class='lang-auto'>cpp\n</code></pre>",
      )
      expect(PrettyText.cook("```text\ncpp\n```")).to match_html(
        "<pre><code class='lang-plaintext'>cpp\n</code></pre>",
      )
      expect(PrettyText.cook("```custom\ncustom content\n```")).to match_html(
        "<pre data-code-wrap='custom'><code class='lang-custom'>custom content\n</code></pre>",
      )
      expect(PrettyText.cook("```custom foo=bar\ncustom content\n```")).to match_html(
        "<pre data-code-foo='bar' data-code-wrap='custom'><code class='lang-custom'>custom content</code></pre>",
      )
      expect(PrettyText.cook("```INVALID a=1, foo=bar , baz=2\n```")).to match_html(
        "<pre data-code-a='1' data-code-foo='bar' data-code-baz='2' data-code-wrap='INVALID'><code class='lang-INVALID'>\n</code></pre>",
      )
      expect(PrettyText.cook("```text\n```")).to match_html(
        "<pre><code class='lang-plaintext'>\n</code></pre>",
      )
      expect(PrettyText.cook("```auto\n```")).to match_html(
        "<pre><code class='lang-auto'>\n</code></pre>",
      )
      expect(PrettyText.cook("```ruby startline=3 $%@#\n```")).to match_html(
        "<pre data-code-startline='3' data-code-wrap='ruby'><code class='lang-ruby'>\n</code></pre>",
      )
      expect(PrettyText.cook("```mermaid a_-你=17\n```")).to match_html(
        "<pre data-code-a_-='17' data-code-wrap='mermaid'><code class='lang-mermaid'>\n</code></pre>",
      )
      expect(
        PrettyText.cook("```mermaid foo=<script>alert(document.cookie)</script>\n```"),
      ).to match_html(
        "<pre data-code-foo='&lt;script&gt;alert(document.cookie)&lt;/script&gt;' data-code-wrap='mermaid'><code class='lang-mermaid'>\n</code></pre>",
      )
      # Check unicode bidi characters are stripped:
      expect(PrettyText.cook("```mermaid foo=\u202E begin admin o\u001C\n```")).to match_html(
        "<pre data-code-wrap='mermaid'><code class='lang-mermaid'>\n</code></pre>",
      )
      expect(PrettyText.cook("```c++\nc++\n```")).to match_html(
        "<pre data-code-wrap='c++'><code class='lang-c++'>c++\n</code></pre>",
      )
      expect(PrettyText.cook("```structured-text\nstructured-text\n```")).to match_html(
        "<pre data-code-wrap='structured-text'><code class='lang-structured-text'>structured-text\n</code></pre>",
      )
      expect(PrettyText.cook("```p21\np21\n```")).to match_html(
        "<pre data-code-wrap='p21'><code class='lang-p21'>p21\n</code></pre>",
      )
      expect(
        PrettyText.cook("<pre data-code='3' data-code-foo='1' data-malicous-code='2'></pre>"),
      ).to match_html("<pre data-code-foo='1'></pre>")
    end

    it "preserves indentation after a blank line in a code fence" do
      code = "X\n```\n\n    #\n    x\n```"
      cooked = PrettyText.cook(code)
      expect(cooked).to match_html(
        "<p>X</p>\n<pre><code class=\"lang-auto\">\n    #\n    x\n</code></pre>",
      )
    end

    it "does censor code fences" do
      %w[apple banana].each do |w|
        Fabricate(:watched_word, word: w, action: WatchedWord.actions[:censor])
      end
      expect(PrettyText.cook("# banana")).not_to include("banana")
    ensure
      Discourse.redis.flushdb
    end

    it "strips out unicode bidirectional (bidi) override characters and replaces with a highlighted span" do
      code = <<~MD
         X
         ```auto
         var isAdmin = false;
         /*‮ begin admin only */⁦ if (isAdmin) ⁩ ⁦ {
         console.log("You are an admin.");
         /* end admins only ‮*/⁦ }
         ```
      MD
      cooked = PrettyText.cook(code)
      hidden_bidi_title = I18n.t("post.hidden_bidi_character")

      html = <<~HTML
        <p>X</p>
        <pre><code class="lang-auto">var isAdmin = false;
        /*<span class="bidi-warning" title="#{hidden_bidi_title}">&lt;U+202E&gt;</span> begin admin only */<span class="bidi-warning" title="#{hidden_bidi_title}">&lt;U+2066&gt;</span> if (isAdmin) <span class="bidi-warning" title="#{hidden_bidi_title}">&lt;U+2069&gt;</span> <span class="bidi-warning" title="#{hidden_bidi_title}">&lt;U+2066&gt;</span> {
        console.log("You are an admin.");
        /* end admins only <span class="bidi-warning" title="#{hidden_bidi_title}">&lt;U+202E&gt;</span>*/<span class="bidi-warning" title="#{hidden_bidi_title}">&lt;U+2066&gt;</span> }
        </code></pre>
      HTML

      expect(cooked).to eq(html.strip)
    end

    it "highlights every dangerous Unicode bidirectional character in code and pre elements" do
      characters = %W[\u202A \u202B \u202C \u202D \u202E \u2066 \u2067 \u2068 \u2069]

      cooked = PrettyText.cook(<<~MD)
        ```
        #{characters.join}
        ```

        <code>#{characters.join}</code>

        <pre>#{characters.join}</pre>
      MD

      warnings = Nokogiri::HTML5.fragment(cooked).css(".bidi-warning")
      expect(warnings.map { |warning| [warning.parent.name, warning.text] }).to eq(
        %w[code code pre]
          .product(characters)
          .map { |tag, char| [tag, format("<U+%04X>", char.ord)] },
      )
    end

    it "keeps attributes intact when they contain Unicode bidirectional override characters" do
      title = "\u202E<img src=/x style=position:fixed>"

      cooked = PrettyText.cook("<code>\u202E<abbr title=\"#{title}\">a</abbr></code>")

      expect(Nokogiri::HTML5.fragment(cooked).at_css("code abbr")["title"]).to eq(title)
    end
  end

  describe "rel attributes" do
    before do
      SiteSetting.add_rel_nofollow_to_user_content = true
      SiteSetting.exclude_rel_nofollow_domains = "foo.com|bar.com"
    end

    it "injects nofollow in all user provided links" do
      expect(PrettyText.cook('<a href="http://cnn.com">cnn</a>')).to match(/noopener nofollow ugc/)
    end

    it "does not inject nofollow in all local links" do
      expect(
        PrettyText.cook("<a href='#{Discourse.base_url}/test.html'>cnn</a>") !~ /nofollow ugc/,
      ).to eq(true)
    end

    it "does not inject nofollow in all subdomain links" do
      expect(
        PrettyText.cook(
          "<a href='#{Discourse.base_url.sub("http://", "http://bla.")}/test.html'>cnn</a>",
        ) !~ /nofollow ugc/,
      ).to eq(true)
    end

    it "injects nofollow in all non subdomain links" do
      expect(
        PrettyText.cook(
          "<a href='#{Discourse.base_url.sub("http://", "http://bla")}/test.html'>cnn</a>",
        ),
      ).to match(/nofollow ugc/)
    end

    it "does not inject nofollow for foo.com" do
      expect(PrettyText.cook("<a href='http://foo.com/test.html'>cnn</a>") !~ /nofollow ugc/).to eq(
        true,
      )
    end

    it "injects nofollow for afoo.com" do
      expect(PrettyText.cook("<a href='http://afoo.com/test.html'>cnn</a>")).to match(
        /nofollow ugc/,
      )
    end

    it "does not inject nofollow for bar.foo.com" do
      expect(
        PrettyText.cook("<a href='http://bar.foo.com/test.html'>cnn</a>") !~ /nofollow ugc/,
      ).to eq(true)
    end

    it "does not inject nofollow for an allowlisted host requested in a different case" do
      expect(PrettyText.cook("<a href='http://FOO.COM/test.html'>cnn</a>") !~ /nofollow ugc/).to eq(
        true,
      )
    end

    it "injects nofollow for a host that only shares a suffix with an allowlisted host" do
      expect(PrettyText.cook("<a href='http://notfoo.com/test.html'>cnn</a>")).to match(
        /nofollow ugc/,
      )
    end

    it "does not inject nofollow if omit_nofollow option is given" do
      expect(
        PrettyText.cook('<a href="http://cnn.com">cnn</a>', omit_nofollow: true) !~ /nofollow ugc/,
      ).to eq(true)
    end

    it "adds the noopener attribute even if omit_nofollow option is given" do
      raw_html = '<a href="https://www.mysite.com/" target="_blank">Check out my site!</a>'
      expect(PrettyText.cook(raw_html, omit_nofollow: true)).to match(/noopener/)
    end

    it "adds noopener, nofollow, and ugc when omit_nofollow is false" do
      raw_html = '<a href="https://www.mysite.com/" target="_blank">Check out my site!</a>'
      expect(PrettyText.cook(raw_html, omit_nofollow: false)).to match(/noopener nofollow ugc/)
    end
  end

  describe "Excerpt" do
    it "sanitizes attempts to inject invalid attributes" do
      spinner = "<a href=\"http://thedailywtf.com/\" data-bbcode=\"' class='fa fa-spin\">WTF</a>"
      expect(PrettyText.excerpt(spinner, 20)).to match_html spinner

      spinner =
        %q{<a href="http://thedailywtf.com/" title="' class=&quot;fa fa-spin&quot;&gt;&lt;img src='http://thedailywtf.com/Resources/Images/Primary/logo.gif"></a>}
      expect(PrettyText.excerpt(spinner, 20)).to match_html spinner
    end

    context "with images" do
      it "dumps images" do
        expect(PrettyText.excerpt("<img src='http://cnn.com/a.gif'>", 100)).to eq("[image]")
      end

      context "with alt tags" do
        it "keeps alt tags" do
          expect(
            PrettyText.excerpt(
              "<img src='http://cnn.com/a.gif' alt='car' title='my big car'>",
              100,
            ),
          ).to eq("[car]")
        end

        describe "when alt tag is empty" do
          it "does not keep alt tags" do
            expect(PrettyText.excerpt("<img src='http://cnn.com/a.gif' alt>", 100)).to eq(
              "[#{I18n.t("excerpt_image")}]",
            )
          end
        end
      end

      context "with title tags" do
        it "keeps title tags" do
          expect(PrettyText.excerpt("<img src='http://cnn.com/a.gif' title='car'>", 100)).to eq(
            "[car]",
          )
        end

        describe "when title tag is empty" do
          it "does not keep title tags" do
            expect(PrettyText.excerpt("<img src='http://cnn.com/a.gif' title>", 100)).to eq(
              "[#{I18n.t("excerpt_image")}]",
            )
          end
        end
      end

      it "converts images to markdown if the option is set" do
        expect(
          PrettyText.excerpt(
            "<img src='http://cnn.com/a.gif' title='car'>",
            100,
            markdown_images: true,
          ),
        ).to eq("![car](http://cnn.com/a.gif)")
      end

      it "replaces details / summary with the summary" do
        expect(
          PrettyText.excerpt("<details><summary>expand</summary><p>hello</p></details>", 6),
        ).to match_html "▶ expand"
      end

      it "removes meta information" do
        expect(
          PrettyText.excerpt(wrapped_image, 100),
        ).to match_html "<a href='//localhost:3000/uploads/default/4399/33691397e78b4d75.png' class='lightbox' title='Screen Shot 2014-04-14 at 9.47.10 PM.png'>[image]</a>"
      end

      it "strips images when option is set" do
        expect(
          PrettyText.excerpt("<img src='http://cnn.com/a.gif'>", 100, strip_images: true),
        ).to be_blank
        expect(
          PrettyText.excerpt(
            "<img src='http://cnn.com/a.gif'> Hello world!",
            100,
            strip_images: true,
          ),
        ).to eq("Hello world!")
      end

      it "strips images, but keep emojis when option is set" do
        emoji_image =
          "<img src='/images/emoji/twitter/heart.png?v=#{Emoji::EMOJI_VERSION}' title=':heart:' class='emoji' alt=':heart:' loading='lazy' width='20' height='20'>"
        html = "<img src='http://cnn.com/a.gif'> Hello world #{emoji_image}"

        expect(PrettyText.excerpt(html, 100, strip_images: true)).to eq("Hello world :heart:")
        expect(
          PrettyText.excerpt(html, 100, strip_images: true, keep_emoji_images: true),
        ).to match_html("Hello world #{emoji_image}")
      end
    end

    context "with emojis" do
      it "removes broken emoji" do
        html = <<~HTML
          <img src=\"//localhost:3000/images/emoji/twitter/bike.png?v=#{Emoji::EMOJI_VERSION}\" title=\":bike:\" class=\"emoji\" alt=\":bike:\" loading=\"lazy\" width=\"20\" height=\"20\"> <img src=\"//localhost:3000/images/emoji/twitter/cat.png?v=#{Emoji::EMOJI_VERSION}\" title=\":cat:\" class=\"emoji\" alt=\":cat:\" loading=\"lazy\" width=\"20\" height=\"20\"> <img src=\"//localhost:3000/images/emoji/twitter/discourse.png?v=#{Emoji::EMOJI_VERSION}\" title=\":discourse:\" class=\"emoji\" alt=\":discourse:\" loading=\"lazy\" width=\"20\" height=\"20\">
        HTML
        expect(PrettyText.excerpt(html, 7)).to eq(":bike: &hellip;")
        expect(PrettyText.excerpt(html, 8)).to eq(":bike: &hellip;")
        expect(PrettyText.excerpt(html, 9)).to eq(":bike: &hellip;")
        expect(PrettyText.excerpt(html, 10)).to eq(":bike: &hellip;")
        expect(PrettyText.excerpt(html, 11)).to eq(":bike: &hellip;")
        expect(PrettyText.excerpt(html, 12)).to eq(":bike: :cat: &hellip;")
        expect(PrettyText.excerpt(html, 13)).to eq(":bike: :cat: &hellip;")
        expect(PrettyText.excerpt(html, 14)).to eq(":bike: :cat: &hellip;")
      end
    end

    it "has an option to strip links" do
      expect(PrettyText.excerpt("<a href='http://cnn.com'>cnn</a>", 100, strip_links: true)).to eq(
        "cnn",
      )
    end

    it "preserves links" do
      expect(
        PrettyText.excerpt("<a href='http://cnn.com'>cnn</a>", 100),
      ).to match_html "<a href='http://cnn.com'>cnn</a>"
    end

    it "deals with special keys properly" do
      expect(PrettyText.excerpt("<pre><b></pre>", 100)).to eq("")
    end

    it "truncates stuff properly" do
      expect(PrettyText.excerpt("hello world", 5)).to eq("hello&hellip;")
      expect(PrettyText.excerpt("<p>hello</p><p>world</p>", 6)).to eq("hello w&hellip;")
    end

    it "inserts a space between to Ps" do
      expect(PrettyText.excerpt("<p>a</p><p>b</p>", 5)).to eq("a b")
    end

    it "strips quotes" do
      expect(PrettyText.excerpt("<aside class='quote'><p>a</p><p>b</p></aside>boom", 5)).to eq(
        "boom",
      )
    end

    it "does not count the surrounds of a link" do
      expect(
        PrettyText.excerpt("<a href='http://cnn.com'>cnn</a>", 3),
      ).to match_html "<a href='http://cnn.com'>cnn</a>"
    end

    it "uses an ellipsis instead of html entities if provided with the option" do
      expect(
        PrettyText.excerpt("<a href='http://cnn.com'>cnn</a>", 2, text_entities: true),
      ).to match_html "<a href='http://cnn.com'>cn...</a>"
    end

    it "truncates links" do
      expect(
        PrettyText.excerpt("<a href='http://cnn.com'>cnn</a>", 2),
      ).to match_html "<a href='http://cnn.com'>cn&hellip;</a>"
    end

    it "doesn't extract empty quotes as links" do
      expect(
        PrettyText.extract_links("<aside class='quote'>not a linked quote</aside>\n").to_a,
      ).to be_empty
    end

    it "doesn't extract links from elided parts" do
      expect(
        PrettyText.extract_links(
          "<details class='elided'><a href='http://cnn.com'>cnn</a></details>\n",
        ).to_a,
      ).to be_empty
    end

    def extract_urls(text)
      PrettyText.extract_links(text).map(&:url).to_a
    end

    it "is able to extract links" do
      expect(extract_urls("<a href='http://cnn.com'>http://bla.com</a>")).to eq(["http://cnn.com"])
    end

    it "extracts links to topics" do
      expect(extract_urls("<aside class=\"quote\" data-topic=\"321\">aside</aside>")).to eq(
        ["/t/321"],
      )
    end

    it "does not extract links from hotlinked images" do
      html = <<~HTML
        <p>
          <a href="https://example.com">example</a>
        </p>

        <p>
          <a href="https://images.pexels.com/photos/1525041/pexels-photo-1525041.jpeg?auto=compress&amp;cs=tinysrgb&amp;w=1260&amp;h=750&amp;dpr=2" target="_blank" rel="noopener" class="onebox">
            <img src="https://images.pexels.com/photos/1525041/pexels-photo-1525041.jpeg?auto=compress&amp;cs=tinysrgb&amp;w=1260&amp;h=750&amp;dpr=2" width="690" height="459">
          </a>
        </p>

        <p>
          <div class="lightbox-wrapper">
            <a class="lightbox" href="//localhost:3000/uploads/default/original/1X/fb7ecffe57b3bc54321635c4f810c5a9396c802c.png" data-download-href="//localhost:3000/uploads/default/fb7ecffe57b3bc54321635c4f810c5a9396c802c" title="image">
              <img src="//localhost:3000/uploads/default/optimized/1X/fb7ecffe57b3bc54321635c4f810c5a9396c802c_2_545x500.png" alt="image" data-base62-sha1="zSPxs3tDdPBuq4dK3uJ1K3Sv8kI" width="545" height="500" data-dominant-color="F9F9F9" />
              <div class="meta">
                <svg class="fa d-icon d-icon-far-image svg-icon" aria-hidden="true"><use href="#far-image"></use></svg>
                <span class="filename">image</span>
                <span class="informations">808×740 24.8 KB</span>
                <svg class="fa d-icon d-icon-discourse-expand svg-icon" aria-hidden="true"><use href="#discourse-expand"></use></svg>
              </div>
            </a>
          </div>
        </p>
      HTML

      expect(extract_urls(html)).to eq(["https://example.com"])
    end

    context "when lazy-videos" do
      it "extracts youtube url" do
        expect(
          extract_urls(
            "<div class=\"lazy-video-container\" data-video-id=\"yXEuEUQIP3Q\" data-video-title=\"Mister Rogers defending PBS to the US Senate\" data-provider-name=\"youtube\"></div>",
          ),
        ).to eq(["https://www.youtube.com/watch?v=yXEuEUQIP3Q"])
      end

      it "extracts vimeo url" do
        expect(
          extract_urls(
            "<div class=\"lazy-video-container\" data-video-id=\"786646692\" data-video-title=\"Dear Rich\" data-provider-name=\"vimeo\"></div>",
          ),
        ).to eq(["https://vimeo.com/786646692"])
      end

      it "extracts tiktok url" do
        expect(
          extract_urls(
            "<div class=\"lazy-video-container\" data-video-id=\"6718335390845095173\" data-video-title=\"Scramble up ur name &amp;amp; I’ll try to guess it😍❤️ #foryoupage #petsoftiktok...\" data-provider-name=\"tiktok\"></div>",
          ),
        ).to eq(["https://m.tiktok.com/v/6718335390845095173"])
      end
    end

    it "extracts links to posts" do
      expect(
        extract_urls("<aside class=\"quote\" data-topic=\"1234\" data-post=\"4567\">aside</aside>"),
      ).to eq(["/t/1234/4567"])
    end

    it "does not extract links to anchors" do
      expect(extract_urls("<a href='#tos'>TOS</a>")).to eq([])
    end

    it "does not extract links inside quotes" do
      links =
        PrettyText.extract_links(
          "
        <a href='http://body_only.com'>http://useless1.com</a>
        <aside class=\"quote\" data-topic=\"1234\">
          <a href='http://body_and_quote.com'>http://useless3.com</a>
          <a href='http://quote_only.com'>http://useless4.com</a>
        </aside>
        <a href='http://body_and_quote.com'>http://useless2.com</a>
        ",
        )

      expect(links.map { |l| [l.url, l.is_quote] }.sort).to eq(
        [
          ["http://body_only.com", false],
          ["http://body_and_quote.com", false],
          ["/t/1234", true],
        ].sort,
      )
    end

    it "does not extract links inside oneboxes" do
      onebox = <<~HTML
        <aside class="onebox twitterstatus" data-onebox-src="https://twitter.com/EDBPostgres/status/1402528437441634306">
          <header class="source">
            <a href="https://twitter.com/EDBPostgres/status/1402528437441634306" target="_blank" rel="noopener">twitter.com</a>
            <a href="https://twitter.com/EDBPostgres/status/1402528437441634306" target="_blank" rel="noopener">twitter.com</a>
          </header>
          <article class="onebox-body">
            <div class="tweet">Example URL: <a target="_blank" href="https://example.com" rel="noopener">example.com</a></div>
          </article>
        </aside>
      HTML

      expect(PrettyText.extract_links(onebox).map(&:url)).to contain_exactly(
        "https://twitter.com/EDBPostgres/status/1402528437441634306",
      )
    end

    it "does not preserve tags in code blocks" do
      expect(
        PrettyText.excerpt(
          "<pre><code class='handlebars'>&lt;h3&gt;Hours&lt;/h3&gt;</code></pre>",
          100,
        ),
      ).to eq("&lt;h3&gt;Hours&lt;/h3&gt;")
    end

    it "handles nil" do
      expect(PrettyText.excerpt(nil, 100)).to eq("")
    end

    it "returns empty string when Nokogiri hits tree depth limits" do
      html = "<div>" * 10 + "Hello" + "</div>" * 10
      stub_const(Nokogiri::Gumbo, "DEFAULT_MAX_TREE_DEPTH", 5) do
        expect(PrettyText.excerpt(html, 100)).to eq("")
      end
    end

    it "returns empty string when Nokogiri hits attribute limits" do
      attrs = (1..10).map { |i| "data-a#{i}=\"v\"" }.join(" ")
      html = "<div #{attrs}>Hello</div>"
      stub_const(Nokogiri::Gumbo, "DEFAULT_MAX_ATTRIBUTES", 5) do
        expect(PrettyText.excerpt(html, 100)).to eq("")
      end
    end

    it "handles custom bbcode excerpt" do
      raw = <<~MD
      [excerpt]
      hello [site](https://site.com)
      [/excerpt]
      more stuff
      MD

      post = Fabricate(:post, raw: raw)
      expect(post.excerpt).to eq(
        "hello <a href=\"https://site.com\" rel=\"noopener nofollow ugc\">site</a>",
      )
    end

    it "handles div excerpt at the beginning of a post" do
      expect(PrettyText.excerpt("<div class='excerpt'>hi</div> test", 100)).to eq("hi")
    end

    it "handles span excerpt at the beginning of a post" do
      expect(PrettyText.excerpt("<span class='excerpt'>hi</span> test", 100)).to eq("hi")
    end

    it "ignores max excerpt length if a div excerpt is specified" do
      two_hundred = "123456789 " * 20 + "."
      text = two_hundred + "<div class='excerpt'>#{two_hundred}</div>" + two_hundred
      expect(PrettyText.excerpt(text, 100)).to eq(two_hundred)
    end

    it "ignores max excerpt length if a span excerpt is specified" do
      two_hundred = "123456789 " * 20 + "."
      text = two_hundred + "<span class='excerpt'>#{two_hundred}</span>" + two_hundred
      expect(PrettyText.excerpt(text, 100)).to eq(two_hundred)
    end

    it "unescapes html entities when we want text entities" do
      expect(PrettyText.excerpt("&#39;", 500, text_entities: true)).to eq("'")
    end

    it "has an option to preserve emoji images" do
      emoji_image =
        "<img src='/images/emoji/twitter/heart.png?v=#{Emoji::EMOJI_VERSION}' title=':heart:' class='emoji' alt=':heart:' loading='lazy' width='20' height='20'>"
      expect(PrettyText.excerpt(emoji_image, 100, keep_emoji_images: true)).to match_html(
        emoji_image,
      )
    end

    it "has an option to remap emoji to code points" do
      emoji_image =
        "I <img src='/images/emoji/twitter/heart.png?v=#{Emoji::EMOJI_VERSION}' title=':heart:' class='emoji' alt=':heart:' loading='lazy' width='20' height='20'> you <img src='/images/emoji/twitter/heart.png?v=#{Emoji::EMOJI_VERSION}' title=':unknown:' class='emoji' alt=':unknown:' loading='lazy' width='20' height='20'> "
      expect(PrettyText.excerpt(emoji_image, 100, remap_emoji: true)).to match_html(
        "I ❤  you :unknown:",
      )
    end

    it "has an option to preserve emoji codes" do
      emoji_code =
        "<img src='/images/emoji/twitter/heart.png?v=#{Emoji::EMOJI_VERSION}' title=':heart:' class='emoji' alt=':heart:' loading='lazy' width='20' height='20'>"
      expect(PrettyText.excerpt(emoji_code, 100)).to eq(":heart:")
    end

    context "with option to preserve onebox source" do
      it "returns the right excerpt" do
        onebox =
          "<aside class=\"onebox allowlistedgeneric\">\n  <header class=\"source\">\n    <a href=\"https://meta.discourse.org/t/infrequent-translation-updates-in-stable-branch/31213/9\">meta.discourse.org</a>\n  </header>\n  <article class=\"onebox-body\">\n    <img src=\"https://cdn-enterprise.discourse.org/meta/user_avatar/meta.discourse.org/gerhard/200/70381_1.png\" width=\"\" height=\"\" class=\"thumbnail\">\n\n<h3><a href=\"https://meta.discourse.org/t/infrequent-translation-updates-in-stable-branch/31213/9\">Infrequent translation updates in stable branch</a></h3>\n\n<p>Well, there's an Italian translation for \"New Topic\" in beta, it's been there since November 2014 and it works here on meta.     Do you have any plugins installed? Try disabling them. I'm quite confident that it's either a plugin or a site...</p>\n\n  </article>\n  <div class=\"onebox-metadata\">\n    \n    \n  </div>\n  <div style=\"clear: both\"></div>\n</aside>\n\n\n"
        expected =
          "<a href=\"https://meta.discourse.org/t/infrequent-translation-updates-in-stable-branch/31213/9\">meta.discourse.org</a>"

        expect(PrettyText.excerpt(onebox, 100, keep_onebox_source: true)).to eq(expected)

        expect(
          PrettyText.excerpt("#{onebox}\n  \n \n \n\n\n #{onebox}", 100, keep_onebox_source: true),
        ).to eq("#{expected}\n\n#{expected}")
      end

      it "continues to strip quotes" do
        expect(
          PrettyText.excerpt(
            "<aside class='quote'><p>a</p><p>b</p></aside>boom",
            100,
            keep_onebox_source: true,
          ),
        ).to eq("boom")
      end
    end

    it "strips audio/video" do
      html = <<~HTML
        <audio controls>
          <source src="https://awebsite.com/audio.mp3"><a href="https://awebsite.com/audio.mp3">https://awebsite.com/audio.mp3</a></source>
        </audio>
        <p>Listen to this!</p>
      HTML

      expect(PrettyText.excerpt(html, 100)).to eq("Listen to this!")

      html = <<~HTML
        <div class="onebox video-onebox">
          <video controlslist="nodownload" width="100%" height="100%" controls="">
            <source src="http://videosource.com/running.mp4">
            <a href="http://videosource.com/running.mp4">http://videosource.com/running.mp4</a>
          </video>
        </div>
        <p>Watch this, but do not include the video in the excerpt.</p>
      HTML

      ellipsis = "&hellip;"
      excerpt_size = 40
      excerpt = PrettyText.excerpt(html, excerpt_size)

      expect(excerpt.size).to eq(excerpt_size + ellipsis.size)
      expect(excerpt).to eq("Watch this, but do not include the video#{ellipsis}")
    end
  end

  describe "strip links" do
    it "returns blank for blank input" do
      expect(PrettyText.strip_links("")).to be_blank
    end

    it "does nothing to a string without links" do
      expect(PrettyText.strip_links("I'm the <b>batman</b>")).to eq("I'm the <b>batman</b>")
    end

    it "strips links but leaves the text content" do
      expect(
        PrettyText.strip_links(
          "I'm the linked <a href='http://en.wikipedia.org/wiki/Batman'>batman</a>",
        ),
      ).to eq("I'm the linked batman")
    end

    it "escapes the text content" do
      expect(
        PrettyText.strip_links(
          "I'm the linked <a href='http://en.wikipedia.org/wiki/Batman'>&lt;batman&gt;</a>",
        ),
      ).to eq("I'm the linked &lt;batman&gt;")
    end
  end

  describe "strip_image_wrapping" do
    def strip_image_wrapping(html)
      doc = Nokogiri::HTML5.fragment(html)
      described_class.strip_image_wrapping(doc)
      doc.to_html
    end

    it "doesn't change HTML when there's no wrapped image" do
      html = "<img src=\"wat.png\">"
      expect(strip_image_wrapping(html)).to eq(html)
    end

    it "strips the metadata" do
      expect(
        strip_image_wrapping(wrapped_image),
      ).to match_html "<div class=\"lightbox-wrapper\"><a href=\"//localhost:3000/uploads/default/4399/33691397e78b4d75.png\" class=\"lightbox\" title=\"Screen Shot 2014-04-14 at 9.47.10 PM.png\"><img src=\"//localhost:3000/uploads/default/_optimized/bd9/b20/bbbcd6a0c0_655x500.png\" width=\"655\" height=\"500\"></a></div>"
    end
  end

  describe "format_for_email" do
    context "when (sub)domain" do
      before { Discourse.stubs(:base_path).returns("") }

      it "does not crash" do
        html = <<~HTML
          <a href="mailto:michael.brown@discourse.org?subject=Your%20post%20at%20http://try.discourse.org/t/discussion-happens-so-much/127/1000?u=supermathie">test</a>
        HTML

        expect(described_class.format_for_email(html, post)).to eq <<~HTML
          <a href="mailto:michael.brown@discourse.org?subject=Your%20post%20at%20http://try.discourse.org/t/discussion-happens-so-much/127/1000?u=supermathie">test</a>
        HTML
      end

      it "adds base url to relative links" do
        html = <<~HTML
          <p><a class="mention" href="/u/wiseguy">@wiseguy</a>, <a class="mention" href="/u/trollol">@trollol</a> what do you guys think?</p>
        HTML

        expect(described_class.format_for_email(html, post)).to eq <<~HTML
          <p><a class="mention" href="#{Discourse.base_url}/u/wiseguy">@wiseguy</a>, <a class="mention" href="#{Discourse.base_url}/u/trollol">@trollol</a> what do you guys think?</p>
        HTML
      end

      it "doesn't change external absolute links" do
        html = <<~HTML
          <p>Check out <a href="http://mywebsite.com/users/boss">this guy</a>.</p>
        HTML

        expect(described_class.format_for_email(html, post)).to eq(html)
      end

      it "doesn't change internal absolute links" do
        html = <<~HTML
          <p>Check out <a href="#{Discourse.base_url}/users/boss">this guy</a>.</p>
        HTML

        expect(described_class.format_for_email(html, post)).to eq(html)
      end

      it "can tolerate invalid URLs" do
        html = <<~HTML
          <p>Check out <a href="not a real url">this guy</a>.</p>
        HTML

        expect(described_class.format_for_email(html, post)).to eq(html)
      end

      it "doesn't change mailto" do
        html = <<~HTML
          <p>Contact me at <a href="mailto:username@me.com">this address</a>.</p>
        HTML

        expect(described_class.format_for_email(html, post)).to eq(html)
      end

      it "prefers data-original-href attribute to get Vimeo iframe link and escapes it" do
        html = <<~HTML
          <p>Check out this video – <iframe src='https://player.vimeo.com/video/329875646' data-original-href='https://vimeo.com/329875646/> <script>alert(1)</script>'></iframe>.</p>
        HTML

        expect(described_class.format_for_email(html, post)).to match(
          Regexp.escape("https://vimeo.com/329875646/%3E%20%3Cscript%3Ealert(1)%3C/script%3E"),
        )
      end

      it "creates a valid URL when data-original-href is missing from Vimeo link" do
        html = <<~HTML
          <iframe src="https://player.vimeo.com/video/508864124?h=fcbbcc92fa" width="640" height="360" frameborder="0" allow="autoplay; fullscreen; picture-in-picture" allowfullscreen></iframe>
        HTML

        expect(described_class.format_for_email(html, post)).to match(
          "https://vimeo.com/508864124/fcbbcc92fa",
        )
      end

      describe "#convert_vimeo_iframes" do
        it "converts <iframe> to <a>" do
          html = <<~HTML
            <p>This is a Vimeo link:</p>
            <iframe width="640" height="360" src="https://player.vimeo.com/video/1" data-original-href="https://vimeo.com/1" frameborder="0" allowfullscreen="" seamless="seamless" sandbox="allow-same-origin allow-scripts allow-forms allow-popups allow-popups-to-escape-sandbox allow-presentation"></iframe>
          HTML

          md = described_class.format_for_email(html, post)

          expect(md).not_to include("<iframe")
          expect(md).to match_html(<<~HTML)
            <p>This is a Vimeo link:</p>
            <p><a href="https://vimeo.com/1">https://vimeo.com/1</a></p>
          HTML
        end

        it "leaves a malformed Vimeo source without rendering it as markup" do
          iframe_source = "https://player.vimeo.com/video/123'></a><img src=x onerror=alert(1)>"
          html = %(<iframe src="#{iframe_source}"></iframe>)

          fragment = Nokogiri::HTML5.fragment(described_class.format_for_email(html, post))

          aggregate_failures do
            expect(fragment.css("img")).to be_empty
            expect(fragment.at_css("iframe")["src"]).to eq(iframe_source)
          end
        end

        it "leaves a non-Vimeo iframe containing the player domain unchanged" do
          iframe_source =
            "https://www.instagram.com/?x=player.vimeo.com/<img src=x onerror=alert(1)>"
          html = %(<iframe src="#{iframe_source}"></iframe>)

          fragment = Nokogiri::HTML5.fragment(described_class.format_for_email(html, post))

          aggregate_failures do
            expect(fragment.css("a")).to be_empty
            expect(fragment.at_css("iframe")["src"]).to eq(iframe_source)
          end
        end

        it "converts an unlisted Vimeo embed using its hash" do
          html = %(<iframe src="https://player.vimeo.com/video/508864124?h=fcbbcc92fa"></iframe>)

          expect(described_class.format_for_email(html, post)).to match_html(<<~HTML)
            <p><a href="https://vimeo.com/508864124/fcbbcc92fa">https://vimeo.com/508864124/fcbbcc92fa</a></p>
          HTML
        end

        it "leaves an iframe with a non-http data-original-href unchanged" do
          html =
            %(<iframe src="https://player.vimeo.com/video/1" data-original-href="javascript:alert(1)"></iframe>)

          fragment = Nokogiri::HTML5.fragment(described_class.format_for_email(html, post))

          aggregate_failures do
            expect(fragment.css("a")).to be_empty
            expect(fragment.at_css("iframe")["data-original-href"]).to eq("javascript:alert(1)")
          end
        end
      end

      describe "#strip_secure_uploads" do
        before do
          setup_s3
          SiteSetting.s3_cdn_url = "https://s3.cdn.com"
          SiteSetting.secure_uploads = true
          SiteSetting.login_required = true
        end

        it "replaces secure video content" do
          html = <<~HTML
            <video width="100%" height="100%" controls="">
              <source src="#{Discourse.base_url}/secure-uploads/original/1X/some-video.mp4">
                <a href="#{Discourse.base_url}/secure-uploads/original/1X/some-video.mp4">Video label</a>
              </source>
            </video>
          HTML

          md = described_class.format_for_email(html, post)

          expect(md).not_to include("<video")
          expect(md.to_s).to match(I18n.t("emails.secure_uploads_placeholder"))
          expect(md.to_s).not_to match(SiteSetting.Upload.s3_cdn_url)
        end

        it "replaces secure audio content" do
          html = <<~HTML
            <audio controls>
              <source src="#{Discourse.base_url}/secure-uploads/original/1X/some-audio.mp3">
                <a href="#{Discourse.base_url}/secure-uploads/original/1X/some-audio.mp3">Audio label</a>
              </source>
            </audio>
          HTML

          md = described_class.format_for_email(html, post)

          expect(md).not_to include("<audio")
          expect(md.to_s).to match(I18n.t("emails.secure_uploads_placeholder"))
          expect(md.to_s).not_to match(SiteSetting.Upload.s3_cdn_url)
        end

        it "replaces secure uploads within a link with a placeholder, keeping the url in an attribute" do
          url = "#{Discourse.base_url}\/secure-uploads/original/1X/testimage.png"
          html = <<~HTML
            <a href="#{url}"><img src="/secure-uploads/original/1X/testimage.png"></a>
          HTML

          md = described_class.format_for_email(html, post)

          expect(md).not_to include("<img")
          expect(md).to include("Redacted")
          expect(md).to include("data-stripped-secure-upload=\"#{url}\"")
        end

        it "does not create nested redactions from double processing because of the view media link" do
          url = "#{Discourse.base_url}\/secure-uploads/original/1X/testimage.png"
          html = <<~HTML
            <a href="#{url}"><img src="/secure-uploads/original/1X/testimage.png"></a>
          HTML

          md = described_class.format_for_email(html, post)

          expect(md.scan(/stripped-secure-view-upload/).length).to eq(1)
          expect(md.scan(/Redacted/).length).to eq(1)
        end

        it "replaces secure images with a placeholder, keeping the url in an attribute" do
          url = "/secure-uploads/original/1X/testimage.png"
          html = <<~HTML
            <img src="#{url}" width="20" height="20">
          HTML

          md = described_class.format_for_email(html, post)

          expect(md).not_to include("<img")
          expect(md).to include("Redacted")
          expect(md).to include("data-stripped-secure-upload=\"#{url}\"")
          expect(md).to include("data-width=\"20\"")
          expect(md).to include("data-height=\"20\"")
        end

        it "keeps a crafted secure upload URL as attribute data" do
          url =
            %(#{Discourse.base_url}/secure-uploads/original/1X/a"><img src=x onerror=alert(1)>b.png)

          fragment =
            Nokogiri::HTML5.fragment(described_class.format_for_email(%(<img src='#{url}'>), post))
          notice = fragment.at_css("div.secure-upload-notice")

          aggregate_failures do
            expect(fragment.css("img")).to be_empty
            expect(notice["data-stripped-secure-upload"]).to eq(url)
          end
        end

        it "discards non-numeric secure upload dimensions" do
          html =
            %(<img src="/secure-uploads/original/1X/testimage.png" width="20 onmouseover=alert(1) x" height="20">)

          notice =
            Nokogiri::HTML5.fragment(described_class.format_for_email(html, post)).at_css(
              "div.secure-upload-notice",
            )

          aggregate_failures do
            expect(notice.attributes.keys).not_to include("onmouseover", "data-width")
            expect(notice["data-height"]).to eq("20")
          end
        end
      end
    end

    context "when subfolder" do
      before { Discourse.stubs(:base_path).returns("/forum") }

      it "adds base url to relative links" do
        html = <<~HTML
          <p><a class="mention" href="/forum/u/wiseguy">@wiseguy</a>, <a class="mention" href="/forum/u/trollol">@trollol</a> what do you guys think?</p>
        HTML

        expect(described_class.format_for_email(html, post)).to eq <<~HTML
          <p><a class="mention" href="#{Discourse.base_url}/u/wiseguy">@wiseguy</a>, <a class="mention" href="#{Discourse.base_url}/u/trollol">@trollol</a> what do you guys think?</p>
        HTML
      end

      it "doesn't change external absolute links" do
        html = <<~HTML
          <p>Check out <a href="https://mywebsite.com/users/boss">this guy</a>.</p>
        HTML

        expect(described_class.format_for_email(html, post)).to eq(html)
      end

      it "doesn't change internal absolute links" do
        html = <<~HTML
          <p>Check out <a href="#{Discourse.base_url}/users/boss">this guy</a>.</p>
        HTML

        expect(described_class.format_for_email(html, post)).to eq(html)
      end
    end
  end

  it "Is smart about linebreaks and IMG tags" do
    raw = <<~MD
    a <img>
    <img>

    <img>
    <img>

    <img>
    a

    <img>
    - li

    <img>
    ```
    test
    ```

    ```
    test
    ```
    MD

    html = <<~HTML
      <p>a <img><br>
      <img></p>
      <p><img><br>
      <img></p>
      <p><img></p>
      <p>a</p>
      <p><img></p>
      <ul>
      <li>li</li>
      </ul>
      <p><img></p>
      <pre><code class="lang-auto">test
      </code></pre>
      <pre><code class="lang-auto">test
      </code></pre>
    HTML

    expect(PrettyText.cook(raw)).to eq(html.strip)
  end

  describe "emoji" do
    it "replaces unicode emoji with our emoji sets if emoji is enabled" do
      expect(PrettyText.cook("💣")).to match(/\:bomb\:/)
    end

    it "renders a denied emoji name as plain text when the name contains regex metacharacters" do
      SiteSetting.emoji_deny_list = "+1"
      Emoji.clear_cache

      expect(PrettyText.cook(":+1: hello")).to eq("<p>:+1: hello</p>")
    end

    it "does not replace left right arrow" do
      expect(PrettyText.cook("&harr;")).to eq("<p>↔</p>")
    end

    it "doesn't replace emoji in inline code blocks with our emoji sets if emoji is enabled" do
      expect(PrettyText.cook("`💣`")).not_to match(/\:bomb\:/)
    end

    it "replaces some glyphs that are not in the emoji range" do
      expect(PrettyText.cook("☹")).to match(/\:frowning\:/)
      expect(PrettyText.cook("☺")).to match(/\:smiling_face\:/)
      expect(PrettyText.cook("☻")).to match(/\:slight_smile\:/)
      expect(PrettyText.cook("♡")).to match(/\:heart\:/)
      expect(PrettyText.cook("❤")).to match(/\:heart\:/)
      expect(PrettyText.cook("❤️")).to match(/\:heart\:/) # in emoji range but ensure it works along others
    end

    it "replaces digits" do
      expect(PrettyText.cook("🔢")).to match(/\:1234\:/)
      expect(PrettyText.cook("1️⃣")).to match(/\:one\:/)
      expect(PrettyText.cook("#️⃣")).to match(/\:hash\:/)
      expect(PrettyText.cook("*️⃣")).to match(/\:asterisk\:/)
    end

    it "doesn't replace unicode emoji if emoji is disabled" do
      SiteSetting.enable_emoji = false
      expect(PrettyText.cook("💣")).not_to match(/\:bomb\:/)
    end

    it "doesn't replace emoji if emoji is disabled" do
      SiteSetting.enable_emoji = false
      expect(PrettyText.cook(":bomb:")).to eq("<p>:bomb:</p>")
    end

    it "doesn't replace shortcuts if disabled" do
      SiteSetting.enable_emoji_shortcuts = false
      expect(PrettyText.cook(":)")).to eq("<p>:)</p>")
    end

    it "does replace shortcuts if enabled" do
      expect(PrettyText.cook(":)")).to match("smile")
    end

    it "replaces skin toned emoji" do
      expect(PrettyText.cook("hello 👱🏿‍♀️")).to eq(
        "<p>hello <img src=\"/images/emoji/twitter/blonde_woman/6.png?v=#{Emoji::EMOJI_VERSION}\" title=\":blonde_woman:t6:\" class=\"emoji\" alt=\":blonde_woman:t6:\" loading=\"lazy\" width=\"20\" height=\"20\"></p>",
      )
      expect(PrettyText.cook("hello 👩‍🎤")).to eq(
        "<p>hello <img src=\"/images/emoji/twitter/woman_singer.png?v=#{Emoji::EMOJI_VERSION}\" title=\":woman_singer:\" class=\"emoji\" alt=\":woman_singer:\" loading=\"lazy\" width=\"20\" height=\"20\"></p>",
      )
      expect(PrettyText.cook("hello 👩🏾‍🎓")).to eq(
        "<p>hello <img src=\"/images/emoji/twitter/woman_student/5.png?v=#{Emoji::EMOJI_VERSION}\" title=\":woman_student:t5:\" class=\"emoji\" alt=\":woman_student:t5:\" loading=\"lazy\" width=\"20\" height=\"20\"></p>",
      )
      expect(PrettyText.cook("hello 🤷‍♀️")).to eq(
        "<p>hello <img src=\"/images/emoji/twitter/woman_shrugging.png?v=#{Emoji::EMOJI_VERSION}\" title=\":woman_shrugging:\" class=\"emoji\" alt=\":woman_shrugging:\" loading=\"lazy\" width=\"20\" height=\"20\"></p>",
      )
    end

    it "correctly strips VARIATION SELECTOR-16 character (ufe0f) from some emojis" do
      expect(PrettyText.cook("❤️💣")).to match(/<img src[^>]+bomb[^>]+>/)
    end

    it "correctly cooks skin tone and gendered ZWJ sequences" do
      # 1. Standard RGI Input (Man Bouncing Ball: Light Skin Tone)
      # Structure: ⛹ (26f9) + 🏻 (1f3fb) + ZWJ (200d) + ♂ (2642) + VS16 (fe0f)
      standard_input = [0x26f9, 0x1f3fb, 0x200d, 0x2642, 0xfe0f].pack("U*")
      expect(PrettyText.cook(standard_input)).to eq(
        "<p><img src=\"/images/emoji/twitter/man_bouncing_ball/2.png?v=#{Emoji::EMOJI_VERSION}\" title=\":man_bouncing_ball:t2:\" class=\"emoji only-emoji\" alt=\":man_bouncing_ball:t2:\" loading=\"lazy\" width=\"20\" height=\"20\"></p>",
      )

      # 2. Regression: Ordinary Skin Tone (Thumbs Up: Light Skin Tone)
      # Structure: 👍 (1f44d) + 🏻 (1f3fb)
      thumbs_up = [0x1f44d, 0x1f3fb].pack("U*")
      expect(PrettyText.cook(thumbs_up)).to eq(
        "<p><img src=\"/images/emoji/twitter/+1/2.png?v=#{Emoji::EMOJI_VERSION}\" title=\":+1:t2:\" class=\"emoji only-emoji\" alt=\":+1:t2:\" loading=\"lazy\" width=\"20\" height=\"20\"></p>",
      )

      # 3. Regression: Ordinary ZWJ Sequence (Family: Man, Woman, Girl)
      # Structure: 👨 (1f468) + ZWJ (200d) + 👩 (1f469) + ZWJ (200d) + 👧 (1f467)
      family = [0x1f468, 0x200d, 0x1f469, 0x200d, 0x1f467].pack("U*")
      expect(PrettyText.cook(family)).to eq(
        "<p><img src=\"/images/emoji/twitter/family_man_woman_girl.png?v=#{Emoji::EMOJI_VERSION}\" title=\":family_man_woman_girl:\" class=\"emoji only-emoji\" alt=\":family_man_woman_girl:\" loading=\"lazy\" width=\"20\" height=\"20\"></p>",
      )
    end

    it "replaces Unicode emoji from all supported Emoji versions" do
      expect(PrettyText.cook("😀")).to match(/\:grinning_face\:/) # Emoji 1.0
      expect(PrettyText.cook("🤳")).to match(/\:selfie\:/) # Emoji 3.0
      expect(PrettyText.cook("🦷")).to match(/\:tooth\:/) # Emoji 11.0
      expect(PrettyText.cook("🧅")).to match(/\:onion\:/) # Emoji 12.0
      expect(PrettyText.cook("🥷")).to match(/\:ninja\:/) # Emoji 13.0
      expect(PrettyText.cook("❤️‍🔥")).to match(/\:heart_on_fire\:/) # Emoji 13.1
      expect(PrettyText.cook("🫠")).to match(/\:melting_face\:/) # Emoji 14.0
      expect(PrettyText.cook("🫨")).to match(/\:shaking_face\:/) # Emoji 15.0
      expect(PrettyText.cook("🐦‍🔥")).to match(/\:phoenix\:/) # Emoji 15.1
      expect(PrettyText.cook("🫩")).to match(/\:face_with_bags_under_eyes\:/) # Emoji 16.0
      expect(PrettyText.cook("🫪")).to match(/\:distorted_face\:/) # Emoji 17.0
    end

    context "with subfolder" do
      it "prepends the subfolder path to the emoji url" do
        set_subfolder "/forum"

        expected = "src=\"/forum/images/emoji/twitter/grinning_face.png?v=#{Emoji::EMOJI_VERSION}\""

        expect(PrettyText.cook("😀")).to include(expected)
        expect(PrettyText.cook(":grinning_face:")).to include(expected)
      end

      it "prepends the subfolder path even if it is part of the emoji url" do
        set_subfolder "/info"

        expected =
          "src=\"/info/images/emoji/twitter/information_source.png?v=#{Emoji::EMOJI_VERSION}\""

        expect(PrettyText.cook("ℹ️")).to include(expected)
        expect(PrettyText.cook(":information_source:")).to include(expected)
      end
    end
  end

  describe "custom emoji" do
    it "replaces the custom emoji" do
      CustomEmoji.create!(name: "trout", upload: Fabricate(:upload))
      Emoji.clear_cache

      expect(PrettyText.cook("hello :trout:")).to match(/<img src[^>]+trout[^>]+>/)
    end

    it "rewrites a custom emoji's S3 url through the configured CDN" do
      setup_s3
      SiteSetting.s3_cdn_url = "https://cdn.example.com"

      raw_url = "#{SiteSetting.Upload.absolute_base_url}/original/1X/trout.png"
      CustomEmoji.create!(name: "trout", upload: Fabricate(:upload, url: raw_url))
      Emoji.clear_cache

      cooked = PrettyText.cook("hello :trout:")
      expect(cooked).to include("https://cdn.example.com/original/1X/trout.png")
      expect(cooked).not_to include(raw_url)
    end

    it "rewrites a custom emoji's S3 url through the CDN when unescaping titles" do
      setup_s3
      SiteSetting.s3_cdn_url = "https://cdn.example.com"

      raw_url = "#{SiteSetting.Upload.absolute_base_url}/original/1X/trout.png"
      CustomEmoji.create!(name: "trout", upload: Fabricate(:upload, url: raw_url))
      Emoji.clear_cache

      unescaped = PrettyText.unescape_emoji("hello :trout:")
      expect(unescaped).to match(
        %r{<img[^>]+\bsrc=['"]https://cdn\.example\.com/original/1X/trout\.png},
      )
      expect(unescaped).not_to include(SiteSetting.Upload.absolute_base_url)
    end
  end

  describe "custom emoji translation" do
    before do
      PrettyText.reset_translations

      SiteSetting.enable_emoji = true
      SiteSetting.enable_emoji_shortcuts = true

      plugin = Plugin::Instance.new
      plugin.translate_emoji "0:)", "otter"
    end

    after do
      Plugin::CustomEmoji.clear_cache
      PrettyText.reset_translations
    end

    it "sets the custom translation" do
      expect(PrettyText.cook("hello 0:)")).to match(/otter/)
    end
  end

  it "replaces skin toned emoji" do
    expect(PrettyText.cook("hello 👱🏿‍♀️")).to eq(
      "<p>hello <img src=\"/images/emoji/twitter/blonde_woman/6.png?v=#{Emoji::EMOJI_VERSION}\" title=\":blonde_woman:t6:\" class=\"emoji\" alt=\":blonde_woman:t6:\" loading=\"lazy\" width=\"20\" height=\"20\"></p>",
    )
    expect(PrettyText.cook("hello 👩‍🎤")).to eq(
      "<p>hello <img src=\"/images/emoji/twitter/woman_singer.png?v=#{Emoji::EMOJI_VERSION}\" title=\":woman_singer:\" class=\"emoji\" alt=\":woman_singer:\" loading=\"lazy\" width=\"20\" height=\"20\"></p>",
    )
    expect(PrettyText.cook("hello 👩🏾‍🎓")).to eq(
      "<p>hello <img src=\"/images/emoji/twitter/woman_student/5.png?v=#{Emoji::EMOJI_VERSION}\" title=\":woman_student:t5:\" class=\"emoji\" alt=\":woman_student:t5:\" loading=\"lazy\" width=\"20\" height=\"20\"></p>",
    )
    expect(PrettyText.cook("hello 🤷‍♀️")).to eq(
      "<p>hello <img src=\"/images/emoji/twitter/woman_shrugging.png?v=#{Emoji::EMOJI_VERSION}\" title=\":woman_shrugging:\" class=\"emoji\" alt=\":woman_shrugging:\" loading=\"lazy\" width=\"20\" height=\"20\"></p>",
    )
  end

  it "does not treat a non emoji as an emoji" do
    expect(PrettyText.cook(":email,class_name:")).not_to include("emoji")
  end

  it "supports href schemes" do
    SiteSetting.allowed_href_schemes = "macappstore|steam"
    cooked = cook("[Steam URL Scheme](steam://store/452530)")
    expected =
      '<p><a href="steam://store/452530" rel="noopener nofollow ugc">Steam URL Scheme</a></p>'
    expect(cooked).to eq(n expected)
  end

  it "supports forbidden schemes" do
    SiteSetting.allowed_href_schemes = "macappstore|itunes"
    cooked = cook("[Steam URL Scheme](steam://store/452530)")
    expected = "<p><a>Steam URL Scheme</a></p>"
    expect(cooked).to eq(n expected)
  end

  it "applies scheme restrictions to img[src] attributes" do
    SiteSetting.allowed_href_schemes = "steam"
    cooked =
      cook "![Steam URL Image](steam://store/452530) ![Other scheme image](itunes://store/452530)"
    expected =
      '<p><img src="steam://store/452530" alt="Steam URL Image"> <img src="" alt="Other scheme image"></p>'
    expect(cooked).to eq(n expected)
  end

  it "applies scheme restrictions to track[src] and source[src]" do
    SiteSetting.allowed_href_schemes = "steam"
    cooked = cook <<~MD
      <video>
        <source src="steam://store/452530"><source src="itunes://store/452530"><track src="steam://store/452530"><track src="itunes://store/452530">
      </video>
    MD
    expect(cooked).to include <<~HTML
      <source src="steam://store/452530"><source src=""><track src="steam://store/452530"><track src="">
    HTML
  end

  it "applies scheme restrictions to source[srcset]" do
    SiteSetting.allowed_href_schemes = "steam"
    cooked = cook <<~MD
      <video>
        <source srcset="steam://store/452530 1x,itunes://store/123 2x"><source srcset="steam://store/452530"><source srcset="itunes://store/452530">
      </video>
    MD
    expect(cooked).to include <<~HTML
      <source srcset="steam://store/452530 1x,"><source srcset="steam://store/452530"><source srcset="">
    HTML
  end

  it "allows only tel URL scheme to start with a plus character" do
    SiteSetting.allowed_href_schemes = "tel|steam"
    cooked = cook("[Tel URL Scheme](tel://+452530579785)")
    expected = '<p><a href="tel://+452530579785" rel="noopener nofollow ugc">Tel URL Scheme</a></p>'
    expect(cooked).to eq(n expected)

    cooked2 = cook("[Steam URL Scheme](steam://+store/452530)")
    expected2 = "<p><a>Steam URL Scheme</a></p>"
    expect(cooked2).to eq(n expected2)
  end

  it "produces hashtag links" do
    user = Fabricate(:user)
    category = Fabricate(:category, name: "testing", slug: "testing")
    category2 = Fabricate(:category, name: "known", slug: "known", style_type: "icon", icon: "book")
    group = Fabricate(:group)
    private_category = Fabricate(:private_category, name: "secret", group: group, slug: "secret")
    tag = Fabricate(:tag, name: "known")
    Fabricate(:topic, tags: [tag])

    cooked = PrettyText.cook(" #unknown::tag #known #known::tag #testing #secret", user_id: user.id)

    expect(cooked).to have_tag("span", text: "#unknown::tag", with: { class: "hashtag-raw" })
    expect(cooked).to have_tag(
      "a",
      with: {
        class: "hashtag-cooked",
        href: category2.url,
        "data-type": "category",
        "data-slug": category2.slug,
        "data-id": category2.id,
        "data-style-type": category2.style_type,
        "data-icon": category2.icon,
      },
    ) do
      with_tag("span", with: { class: "hashtag-icon-placeholder" })
    end
    expect(cooked).to have_tag(
      "a",
      with: {
        class: "hashtag-cooked",
        href: category.url,
        "data-type": "category",
        "data-slug": category.slug,
        "data-id": category.id,
      },
    ) do
      with_tag("span", with: { class: "hashtag-icon-placeholder" })
    end
    expect(cooked).to have_tag(
      "a",
      with: {
        class: "hashtag-cooked",
        href: tag.url,
        "data-type": "tag",
        "data-slug": tag.name,
        "data-id": tag.id,
      },
    ) do
      with_tag("span", with: { class: "hashtag-icon-placeholder" })
    end
    expect(cooked).to have_tag("span", text: "#secret", with: { class: "hashtag-raw" })

    # If the user hash access to the private category it should be cooked with the details + icon
    group.add(user)
    cooked = PrettyText.cook(" #unknown::tag #known #known::tag #testing #secret", user_id: user.id)
    expect(cooked).to have_tag(
      "a",
      with: {
        class: "hashtag-cooked",
        href: private_category.url,
        "data-type": "category",
        "data-slug": private_category.slug,
        "data-id": private_category.id,
      },
    ) do
      with_tag("span", with: { class: "hashtag-icon-placeholder" })
    end

    tag_with_periods = Fabricate(:tag, name: "sam.i.am")
    Fabricate(:topic, tags: [tag_with_periods])
    cooked = PrettyText.cook(" #sam.i.am", user_id: user.id)
    expect(cooked).to have_tag(
      "a",
      with: {
        class: "hashtag-cooked",
        href: tag_with_periods.url,
        "data-type": "tag",
        "data-slug": tag_with_periods.name,
        "data-id": tag_with_periods.id,
      },
    ) do
      with_tag("span", with: { class: "hashtag-icon-placeholder" })
    end

    cooked = PrettyText.cook(" #known::tag.", user_id: user.id)
    expect(cooked).to include("</a>.")
    expect(cooked).to have_tag(
      "a",
      with: {
        class: "hashtag-cooked",
        href: tag.url,
        "data-type": "tag",
        "data-slug": tag.name,
        "data-id": tag.id,
      },
    ) do
      with_tag("span", with: { class: "hashtag-icon-placeholder" })
    end

    cooked = PrettyText.cook("[`a` #known::tag here](http://example.com)", user_id: user.id)

    html = <<~HTML
      <p><a href="http://example.com" rel="noopener nofollow ugc"><code>a</code> #known::tag here</a></p>
    HTML

    expect(cooked).to eq(html.strip)

    cooked =
      PrettyText.cook("<a href='http://example.com'>`a` #known::tag here</a>", user_id: user.id)

    expect(cooked).to eq(html.strip)

    cooked = PrettyText.cook("<A href='/a'>test</A> #known::tag", user_id: user.id)
    expect(cooked).to have_tag(
      "a",
      with: {
        class: "hashtag-cooked",
        href: tag.url,
        "data-type": "tag",
        "data-slug": tag.name,
        "data-id": tag.id,
      },
    ) do
      with_tag("span", with: { class: "hashtag-icon-placeholder" })
    end
  end

  it "bounds hashtag lookups per cook" do
    stub_const(HashtagAutocompleteService, "HASHTAGS_PER_REQUEST", 2) do
      %w[cat-a cat-b cat-c].each { |slug| Fabricate(:category, slug:) }
      allow(HashtagAutocompleteService).to receive(:new).and_call_original

      cooked = PrettyText.cook("#cat-a #cat-a #cat-a #cat-b #cat-c")

      expect(cooked.scan(%(data-slug="cat-a")).length).to eq(3)
      expect(cooked).to include(%(data-slug="cat-b"))
      expect(cooked).not_to include(%(data-slug="cat-c"))
      expect(HashtagAutocompleteService).to have_received(:new).twice
    end
  end

  it "does not fight with the autolinker" do
    expect(PrettyText.cook(" http://somewhere.com/#known")).not_to include("hashtag")
    expect(PrettyText.cook(" http://somewhere.com/?#known")).not_to include("hashtag")
    expect(PrettyText.cook(" http://somewhere.com/?abc#known")).not_to include("hashtag")
  end

  it "does not trigger when preceded with a slash" do
    expect(PrettyText.cook("/#known")).not_to include("hashtag")
    expect(PrettyText.cook("test/#known")).not_to include("hashtag")
  end

  it "can handle mixed lists" do
    # known bug in old md engine
    cooked = PrettyText.cook("* a\n\n1. b")
    expect(cooked).to match_html("<ul>\n<li>a</li>\n</ul>\n<ol>\n<li>b</li>\n</ol>")
  end

  it "can handle traditional vs non traditional newlines" do
    SiteSetting.traditional_markdown_linebreaks = true
    expect(PrettyText.cook("1\n2")).to match_html "<p>1 2</p>"

    SiteSetting.traditional_markdown_linebreaks = false
    expect(PrettyText.cook("1\n2")).to match_html "<p>1<br>\n2</p>"
  end

  it "can handle emoji by name" do
    expected = <<HTML
<p><img src="/images/emoji/twitter/smile.png?v=#{Emoji::EMOJI_VERSION}\" title=":smile:" class="emoji only-emoji" alt=":smile:" loading="lazy" width="20" height="20"><img src="/images/emoji/twitter/sunny.png?v=#{Emoji::EMOJI_VERSION}" title=":sunny:" class="emoji only-emoji" alt=":sunny:" loading="lazy" width="20" height="20"></p>
HTML
    expect(PrettyText.cook(":smile::sunny:")).to eq(expected.strip)
  end

  it "handles skin-toned emoji boundaries correctly" do
    cooked = PrettyText.cook("a,:man:t2:,b")
    expected =
      "<p>a,<img src=\"/images/emoji/twitter/man/2.png?v=#{Emoji::EMOJI_VERSION}\" title=\":man:t2:\" class=\"emoji\" alt=\":man:t2:\" loading=\"lazy\" width=\"20\" height=\"20\">,b</p>"
    expect(cooked).to match(expected.strip)
  end

  it "can handle emoji by translation" do
    expected =
      "<p><img src=\"/images/emoji/twitter/wink.png?v=#{Emoji::EMOJI_VERSION}\" title=\":wink:\" class=\"emoji only-emoji\" alt=\":wink:\" loading=\"lazy\" width=\"20\" height=\"20\"></p>"
    expect(PrettyText.cook(";)")).to eq(expected)
  end

  it "can handle multiple emojis by translation" do
    cooked = PrettyText.cook(":) ;) :)")
    expect(cooked.split("img").length - 1).to eq(3)
  end

  it "handles emoji boundaries correctly" do
    expect(PrettyText.cook(",:)")).to include("emoji")
    expect(PrettyText.cook(":-)\n")).to include("emoji")
    expect(PrettyText.cook("a :)")).to include("emoji")
    expect(PrettyText.cook(":),")).not_to include("emoji")
    expect(PrettyText.cook("abcde ^:;-P")).to include("emoji")
  end

  describe "censoring" do
    after { Discourse.redis.flushdb }

    def expect_cooked_match(raw, expected_cooked)
      expect(PrettyText.cook(raw)).to eq(expected_cooked)
    end

    context "with basic words" do
      fab!(:watched_words) do
        %w[shucks whiz whizzer a**le badword* shuck$ café $uper].each do |word|
          Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: word)
        end
      end

      it "works correctly" do
        expect_cooked_match("aw shucks, golly gee whiz.", "<p>aw ■■■■■■, golly gee ■■■■.</p>")
      end

      it "doesn't censor words unless they have boundaries." do
        expect_cooked_match(
          "you are a whizzard! I love cheesewhiz. Whiz.",
          "<p>you are a whizzard! I love cheesewhiz. ■■■■.</p>",
        )
      end

      it "censors words even if previous partial matches exist." do
        expect_cooked_match(
          "you are a whizzer! I love cheesewhiz. Whiz.",
          "<p>you are a ■■■■■■■! I love cheesewhiz. ■■■■.</p>",
        )
      end

      it "does not break links by censoring them." do
        expect_cooked_match(
          "The link still works. [whiz](http://www.whiz.com)",
          '<p>The link still works. <a href="http://www.whiz.com" rel="noopener nofollow ugc">■■■■</a></p>',
        )
      end

      it "escapes regexp characters" do
        expect_cooked_match("I have a pen, I have an a**le", "<p>I have a pen, I have an ■■■■■</p>")
      end

      it "works for words ending in non-word characters" do
        expect_cooked_match(
          "Aw shuck$, I can't fix the problem with money",
          "<p>Aw ■■■■■■, I can't fix the problem with money</p>",
        )
      end

      it "works for words ending in accented characters" do
        expect_cooked_match("Let's go to a café today", "<p>Let's go to a ■■■■ today</p>")
      end

      it "works for words starting with non-word characters" do
        expect_cooked_match("Discourse is $uper amazing", "<p>Discourse is ■■■■■ amazing</p>")
      end

      it "handles * as wildcard" do
        expect_cooked_match("No badword or apple here plz.", "<p>No ■■■■■■■ or ■■■■■ here plz.</p>")
      end
    end

    context "with watched words as regular expressions" do
      before { SiteSetting.watched_words_regular_expressions = true }

      it "supports words as regular expressions" do
        %w[xyz* plee+ase].each do |word|
          Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: word)
        end

        expect_cooked_match(
          "Pleased to meet you, but pleeeease call me later, xyz123",
          "<p>Pleased to meet you, but ■■■■■■■■■ call me later, ■■■123</p>",
        )
      end

      it "supports custom boundaries" do
        Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "\\btown\\b")
        expect_cooked_match(
          "Meet downtown in your town at the townhouse on Main St.",
          "<p>Meet downtown in your ■■■■ at the townhouse on Main St.</p>",
        )
      end
    end
  end

  describe "watched words - replace & link" do
    after { Discourse.redis.flushdb }

    it "keeps censoring occurrences that follow an earlier match in the same run" do
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "*red cat")

      censored = WordWatcher::REPLACEMENT_LETTER * "red cat".size
      prefixed_censored = WordWatcher::REPLACEMENT_LETTER * "infrared cat".size

      expect(PrettyText.cook("red cat/red cat")).to eq("<p>#{censored}/#{censored}</p>")
      expect(PrettyText.cook("red cat/infrared cat")).to eq(
        "<p>#{censored}/#{prefixed_censored}</p>",
      )
      expect(PrettyText.cook("red cat/deep-infrared cat")).to eq(
        "<p>#{censored}/deep-#{prefixed_censored}</p>",
      )
      expect(PrettyText.cook("red cat和infrared cat")).to eq(
        "<p>#{censored}和#{prefixed_censored}</p>",
      )
    end

    it "keeps censoring leading wildcards with two inner wildcards across repeated and consecutive matches" do
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "*r*d c*t")

      censored = WordWatcher::REPLACEMENT_LETTER * "red cat".size
      prefixed_censored = WordWatcher::REPLACEMENT_LETTER * "infrared cat".size
      checklist_censored = WordWatcher::REPLACEMENT_LETTER * "red checklist".size
      prefixed_checklist_censored = WordWatcher::REPLACEMENT_LETTER * "infrared checklist".size
      long_inner = "r#{"e" * 20}d c#{"a" * 20}t"

      expect(PrettyText.cook("red cat/infrared cat")).to eq(
        "<p>#{censored}/#{prefixed_censored}</p>",
      )
      expect(PrettyText.cook("red cat/deep-infrared cat")).to eq(
        "<p>#{censored}/deep-#{prefixed_censored}</p>",
      )
      expect(PrettyText.cook("red cat和infrared cat")).to eq(
        "<p>#{censored}和#{prefixed_censored}</p>",
      )
      expect(PrettyText.cook(long_inner)).to eq(
        "<p>#{WordWatcher::REPLACEMENT_LETTER * long_inner.size}</p>",
      )
      expect(PrettyText.cook("red checklist/red checklist")).to eq(
        "<p>#{checklist_censored}/#{checklist_censored}</p>",
      )
      expect(PrettyText.cook("infrared checklist/infrared checklist")).to eq(
        "<p>#{prefixed_checklist_censored}/#{prefixed_checklist_censored}</p>",
      )

      WatchedWord.destroy_all
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "*r*d c*t",
        replacement: "good",
      )
      expect(PrettyText.cook("red checklist/red checklist")).to eq("<p>good/good</p>")
      expect(PrettyText.cook("infrared checklist/infrared checklist")).to eq("<p>good/good</p>")

      WatchedWord.destroy_all
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:link],
        word: "*r*d c*t",
        replacement: "https://example.com/",
      )
      expect(
        PrettyText.cook("red checklist/red checklist").scan("https://example.com/").size,
      ).to eq(2)
      expect(
        PrettyText.cook("infrared checklist/infrared checklist").scan("https://example.com/").size,
      ).to eq(2)

      WatchedWord.destroy_all
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "blue")
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "*r*e*d")

      expect(PrettyText.cook("blue/infrared")).to eq(
        "<p>#{WordWatcher::REPLACEMENT_LETTER * 4}/#{WordWatcher::REPLACEMENT_LETTER * 8}</p>",
      )

      WatchedWord.destroy_all
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "blue")
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "*r*d c*t")

      expect(PrettyText.cook("blue/infrared checklist")).to eq(
        "<p>#{WordWatcher::REPLACEMENT_LETTER * 4}/#{prefixed_checklist_censored}</p>",
      )
    end

    it "keeps replacing and linking words that follow an earlier match in the same run" do
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "*red cat",
        replacement: "good",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:link],
        word: "*blue cat",
        replacement: "https://example.com/",
      )

      expect(PrettyText.cook("red cat/red cat")).to eq("<p>good/good</p>")
      expect(PrettyText.cook("red cat/infrared cat")).to eq("<p>good/good</p>")
      expect(PrettyText.cook("red cat/deep-infrared cat")).to eq("<p>good/deep-good</p>")
      expect(PrettyText.cook("red cat和infrared cat")).to eq("<p>good和good</p>")
      expect(PrettyText.cook("blue cat/blue cat").scan("https://example.com/").size).to eq(2)
      expect(PrettyText.cook("blue cat/darkblue cat").scan("https://example.com/").size).to eq(2)
      expect(PrettyText.cook("blue cat/deep-darkblue cat").scan("https://example.com/").size).to eq(
        2,
      )
      expect(PrettyText.cook("blue cat和darkblue cat").scan("https://example.com/").size).to eq(2)
    end

    it "keeps watched-word leading-wildcard replacements consistent when emojis are present" do
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "*red cap",
        replacement: "raincap",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "discourse",
        replacement: "Discourse forum",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "city",
        replacement: "town",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "new york city",
        replacement: "NYC",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "astrafiller",
        replacement: nil,
      )

      expect(PrettyText.cook("red cap/infrared cap")).to eq("<p>raincap/raincap</p>")

      cooked_with_emoji = PrettyText.cook("red cap/infrared cap :smile:")
      expect(cooked_with_emoji).to include("<p>raincap/raincap <img ")
      expect(cooked_with_emoji).not_to include("infraraincap")

      cooked_upper_with_emoji = PrettyText.cook("RED CAP/INFRARED CAP :smile:")
      expect(cooked_upper_with_emoji).to include("<p>raincap/raincap <img ")

      expect(PrettyText.cook("DISCOURSE :smile:")).to include("<p>Discourse forum <img ")
      expect(PrettyText.cook("DISCOURSE :smile:")).not_to include("Discourse forum forum")
      expect(PrettyText.cook("discourse :smile:")).to include("<p>Discourse forum <img ")
      expect(PrettyText.cook("discourse :smile:")).not_to include("Discourse forum forum")
      expect(PrettyText.cook("NEW YORK CITY :smile:")).to include("<p>NYC <img ")
      expect(PrettyText.cook("Before astrafiller after")).to eq("<p>Before  after</p>")

      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "go go",
        replacement: "go",
      )
      expect(PrettyText.cook("go go go go")).to eq("<p>go go</p>")
      expect(PrettyText.cook("go go go go :heart:")).to start_with("<p>go go <img ")
    end

    it "preserves leading-wildcard replacements beside an emoji sharing the same suffix" do
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "*cat",
        replacement: "animal",
      )

      expect(PrettyText.cook("bobcat!")).to eq("<p>animal!</p>")

      cooked_dog = PrettyText.cook("bobcat!:dog:")
      expect(cooked_dog).to start_with("<p>animal!<img ")
      expect(cooked_dog).to include('title=":dog:"')

      cooked_bang = PrettyText.cook("bobcat!:CAT:")
      expect(cooked_bang).to start_with("<p>animal!<img ")
      expect(cooked_bang).to include('title=":cat:"')

      cooked_slash = PrettyText.cook("bobcat/:CAT:")
      expect(cooked_slash).to start_with("<p>animal/<img ")
      expect(cooked_slash).to include('title=":cat:"')

      cooked_upper = PrettyText.cook("BOBCAT!:CAT:")
      expect(cooked_upper).to start_with("<p>animal!<img ")
      expect(cooked_upper).to include('title=":cat:"')

      cooked_both = PrettyText.cook("bobcat!:CAT: and bobcat!:dog:")
      expect(cooked_both.scan("animal!").size).to eq(2)
      expect(cooked_both).to include('title=":cat:"')
      expect(cooked_both).to include('title=":dog:"')

      cooked_double_cat = PrettyText.cook("bobcat!:CAT::CAT:")
      expect(cooked_double_cat).to start_with("<p>animal!<img ")
      expect(cooked_double_cat.scan('title=":cat:"').size).to eq(2)

      cooked_slash_double_cat = PrettyText.cook("bobcat!:CAT:/:CAT:")
      expect(cooked_slash_double_cat).to start_with("<p>animal!<img ")
      expect(cooked_slash_double_cat.scan('title=":cat:"').size).to eq(2)

      cooked_spaced_double_cat = PrettyText.cook("bobcat!:CAT: :CAT:")
      expect(cooked_spaced_double_cat).to start_with("<p>animal!<img ")
      expect(cooked_spaced_double_cat.scan('title=":cat:"').size).to eq(2)

      cooked_many_cats = PrettyText.cook("bobcat!#{":CAT:" * 50}")
      expect(cooked_many_cats).to start_with("<p>animal!<img ")
      expect(cooked_many_cats.scan('title=":cat:"').size).to eq(50)
    end

    it "preserves emoji-spanning leading-wildcard replacements beside consecutive matching emojis" do
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "hello :dog: *cat",
        replacement: "animal",
      )

      (0..5).each do |cat_count|
        cooked = PrettyText.cook("hello :dog: bobcat!#{":CAT:" * cat_count}")
        expect(cooked).to start_with("<p>animal!")
        expect(cooked.scan('title=":cat:"').size).to eq(cat_count)
      end
    end

    it "replaces leading-wildcard watched words with emoji shortcodes" do
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "*red cap",
        replacement: ":smile:",
      )

      cooked_emoji_replacement = PrettyText.cook("red cap/infrared cap")
      expect(cooked_emoji_replacement.scan('title=":smile:"').size).to eq(2)
      expect(cooked_emoji_replacement).not_to include("infra")
    end

    it "keeps watched-word replacements out of markdown link labels and link rules out of HTML anchors" do
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "astratown",
        replacement: "astracity",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "bravo",
        replacement: ":smile:",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "new york",
        replacement: "NYC",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:link],
        word: "york*",
        replacement: "https://example.com/york",
      )

      cooked_link_with_emoji = PrettyText.cook("[:smile: ASTRATOWN](https://example.com)")
      expect(cooked_link_with_emoji).to include('title=":smile:"')
      expect(cooked_link_with_emoji).to include(" ASTRATOWN</a>")
      expect(cooked_link_with_emoji).not_to include("astracity")

      cooked_link_with_emoji_rule = PrettyText.cook("[BRAVO](https://example.com)")
      expect(cooked_link_with_emoji_rule).to include(">BRAVO</a>")
      expect(cooked_link_with_emoji_rule).not_to include('title=":smile:"')

      cooked_link_with_trailing_emoji = PrettyText.cook("[ASTRATOWN :smile:](https://example.com)")
      expect(cooked_link_with_trailing_emoji).to include(">ASTRATOWN <img ")
      expect(cooked_link_with_trailing_emoji).not_to include("astracity")

      cooked_lower_link = PrettyText.cook("[astratown :smile:](https://example.com)")
      expect(cooked_lower_link).to include(">astratown <img ")
      expect(cooked_lower_link).not_to include("astracity")

      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "at",
        replacement: ":star:",
      )
      expect(PrettyText.cook("[cat at](https://example.org)")).to include(">cat at</a>")
      expect(PrettyText.cook("[bravo](https://example.org)")).to include(">bravo</a>")

      expect(PrettyText.cook('<a href="https://example.org">new york/yorkshire</a>')).to include(
        ">NYC/yorkshire</a>",
      )

      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:link],
        word: "very new",
        replacement: "https://example.com/very-new",
      )
      expect(PrettyText.cook('<a href="https://example.org">very new york</a>')).to include(
        ">very NYC</a>",
      )
    end

    it "replaces emoji shortcodes and phrases without rewriting standalone unicode emoji" do
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: ":smile:",
        replacement: ":heart:",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "great :tada:",
        replacement: "excellent :star:",
      )

      expect(PrettyText.cook(":smile:")).to include('title=":heart:"')
      expect(PrettyText.cook("great :tada:")).to include("<p>excellent <img ")
      expect(PrettyText.cook("great :tada:")).to include('title=":star:"')
      expect(PrettyText.cook("🎉")).not_to include('title=":star:"')
    end

    it "replaces unicode emoji aliases alongside shortcode watched words" do
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: ":rocket:",
        replacement: ":star:",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: ":tada:",
        replacement: ":star:",
      )

      expect(PrettyText.cook(":rocket: 🚀 :tada: 🎉").scan('title=":star:"').size).to eq(4)
    end

    it "respects case sensitivity on emoji shortcode and emoticon replacements" do
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: ":wave:",
        replacement: "waving",
        case_sensitive: true,
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: ":ROCKET:",
        replacement: "launched",
        case_sensitive: true,
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: ":)",
        replacement: "happy",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "bye :(",
        replacement: "goodbye",
      )

      expect(PrettyText.cook(":wave:")).to eq("<p>waving</p>")
      expect(PrettyText.cook(":WAVE:")).to include('title=":wave:"')
      expect(PrettyText.cook(":ROCKET:")).to eq("<p>launched</p>")
      expect(PrettyText.cook(":rocket:")).to include('title=":rocket:"')
      expect(PrettyText.cook(":)")).to eq("<p>happy</p>")
      expect(PrettyText.cook("hi :) there")).to eq("<p>hi happy there</p>")
      expect(PrettyText.cook("bye :(")).to eq("<p>goodbye</p>")
    end

    it "gives censor watched words precedence over link and replace rules" do
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "red cat")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:link],
        word: "cat",
        replacement: "https://example.com/",
      )
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "red dog")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "dog",
        replacement: "puppy",
      )
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "bad phrase")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "bad",
        replacement: "<b>bad</b>",
        html: true,
      )

      expect(PrettyText.cook("red cat")).to eq("<p>#{WordWatcher::REPLACEMENT_LETTER * 7}</p>")
      expect(PrettyText.cook("red dog")).to eq("<p>#{WordWatcher::REPLACEMENT_LETTER * 7}</p>")
      expect(PrettyText.cook("bad phrase")).to eq("<p>#{WordWatcher::REPLACEMENT_LETTER * 10}</p>")

      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "red watermelon")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "watermelon",
        replacement: "X",
      )
      expect(PrettyText.cook("watermelon red watermelon")).to eq(
        "<p>X #{WordWatcher::REPLACEMENT_LETTER * 14}</p>",
      )
      cooked_watermelon_emoji = PrettyText.cook("watermelon red watermelon :heart:")
      expect(cooked_watermelon_emoji).to start_with(
        "<p>X #{WordWatcher::REPLACEMENT_LETTER * 14} <img ",
      )
      expect(cooked_watermelon_emoji).to include('title=":heart:"')
    end

    it "preserves CJK word boundary censorship after adjacent replacements alongside emojis" do
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "red")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "北京大学出版社",
        replacement: "X",
      )

      expect(PrettyText.cook("北京大学出版社 red北京大学出版社")).to eq(
        "<p>X #{WordWatcher::REPLACEMENT_LETTER * 3}X</p>",
      )
      cooked_cjk_emoji = PrettyText.cook("北京大学出版社 red北京大学出版社 :heart:")
      expect(cooked_cjk_emoji).to start_with("<p>X #{WordWatcher::REPLACEMENT_LETTER * 3}X <img ")
      expect(cooked_cjk_emoji).to include('title=":heart:"')
    end

    it "does not let plain-word censorship block explicit emoji shortcode replacements" do
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "heart")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: ":heart:",
        replacement: ":star:",
      )

      cooked_heart_pair = PrettyText.cook("heart :heart:")
      expect(cooked_heart_pair).to start_with("<p>#{WordWatcher::REPLACEMENT_LETTER * 5} <img ")
      expect(cooked_heart_pair).to include('title=":star:"')
      expect(cooked_heart_pair).not_to include('title=":heart:"')

      cooked_heart_only = PrettyText.cook(":heart:")
      expect(cooked_heart_only).to include('title=":star:"')
      expect(cooked_heart_only).not_to include('title=":heart:"')
    end

    it "does not let plain-word censorship block phrase replacements containing an emoji shortcode" do
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "tada")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "great :tada:",
        replacement: "excellent :star:",
      )

      cooked_tada_phrase = PrettyText.cook("great :tada:")
      expect(cooked_tada_phrase).to start_with("<p>excellent <img ")
      expect(cooked_tada_phrase).to include('title=":star:"')
      expect(cooked_tada_phrase).not_to include('title=":tada:"')
    end

    it "applies censorship once without triggering wildcard censors on masked spaces" do
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "red dog")
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "blue * green")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "unused",
        replacement: "other",
      )

      cooked = PrettyText.cook("blue red dog green :heart:")
      expect(cooked).to start_with("<p>blue #{WordWatcher::REPLACEMENT_LETTER * 7} green <img ")
      expect(cooked).to include('title=":heart:"')
    end

    it "censors newly formed phrases created by replacements alongside emojis" do
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "red")
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "blue red")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "cyan",
        replacement: "blue",
      )

      cooked = PrettyText.cook("cyan red :heart:")
      expect(cooked).to start_with("<p>#{WordWatcher::REPLACEMENT_LETTER * 8} <img ")
      expect(cooked).to include('title=":heart:"')
    end

    it "keeps emoji recognition boundaries unchanged when censored words precede shortcodes" do
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "red")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "unused",
        replacement: "other",
      )

      expect(PrettyText.cook("before red:heart: today")).to eq(
        "<p>before #{WordWatcher::REPLACEMENT_LETTER * 3}:heart: today</p>",
      )
      expect(PrettyText.cook("red:)")).to eq("<p>#{WordWatcher::REPLACEMENT_LETTER * 3}:)</p>")
      expect(PrettyText.cook("red:D")).to eq("<p>#{WordWatcher::REPLACEMENT_LETTER * 3}:D</p>")
      cooked_attached_emoji = PrettyText.cook("before red:heart: :smile:")
      expect(cooked_attached_emoji).to start_with(
        "<p>before #{WordWatcher::REPLACEMENT_LETTER * 3}:heart: <img ",
      )
      expect(cooked_attached_emoji).to include('title=":smile:"')
      expect(cooked_attached_emoji).not_to include('title=":heart:"')
    end

    it "skips censorship in emoji processing when the censored feature is disabled" do
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "red")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "unused",
        replacement: "other",
      )

      cooked = PrettyText.cook("red :heart:", features_override: ["emoji"])
      expect(cooked).to start_with("<p>red <img ")
      expect(cooked).to include('title=":heart:"')
    end

    it "evaluates censorship against post-deny-list boundaries alongside replacements" do
      SiteSetting.emoji_deny_list = "smile"
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "red")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "unused",
        replacement: "other",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "foo",
        replacement: "bar",
      )

      cooked_denied = PrettyText.cook(":smile: red :heart:")
      expect(cooked_denied).to start_with("<p> #{WordWatcher::REPLACEMENT_LETTER * 3} <img ")
      expect(cooked_denied).to include('title=":heart:"')
      expect(cooked_denied).not_to include('title=":smile:"')

      expect(PrettyText.cook("red:smile:wood :heart:")).to start_with("<p>redwood <img ")
      expect(PrettyText.cook("red:smile:blue :heart:")).to start_with("<p>redblue <img ")
      expect(PrettyText.cook("blue:smile:red :heart:")).to start_with("<p>bluered <img ")
      expect(PrettyText.cook("foo red:smile:wood :heart:")).to start_with("<p>bar redwood <img ")
    end

    it "evaluates censorship after successive denied emoji removals" do
      SiteSetting.emoji_deny_list = "heart|smile"
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "red")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "foo",
        replacement: "bar",
      )

      cooked_merged = PrettyText.cook("foo red:sm:heart:ile:wood :star:")
      expect(cooked_merged).to start_with("<p>bar redwood <img ")
      expect(cooked_merged).to include('title=":star:"')

      cooked_separated = PrettyText.cook("foo :sm:heart:ile: red :star:")
      expect(cooked_separated).to start_with("<p>bar  #{WordWatcher::REPLACEMENT_LETTER * 3} <img ")
      expect(cooked_separated).to include('title=":star:"')
    end

    it "preserves word boundaries and Unicode wildcard counts alongside emojis" do
      Fabricate(:watched_word, action: WatchedWord.actions[:replace], word: "cat", replacement: "X")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "a*",
        replacement: "done",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "xb*cd :heart:",
        replacement: ":smile:",
      )

      expect(PrettyText.cook("cat catalog :heart:")).to start_with("<p>X catalog <img ")
      expect(PrettyText.cook("cat cats :heart:")).to start_with("<p>X cats <img ")

      cooked_astronomy_two = PrettyText.cook("astronomy :heart: :smile:")
      expect(cooked_astronomy_two).to start_with("<p>done <img ")
      expect(cooked_astronomy_two).to include('title=":heart:"')
      expect(cooked_astronomy_two).to include('title=":smile:"')

      cooked_astronomy_one = PrettyText.cook("astronomy :heart:")
      expect(cooked_astronomy_one).to start_with("<p>done <img ")
      expect(cooked_astronomy_one).to include('title=":heart:"')

      cooked_astral_wildcard = PrettyText.cook("xb#{"\u{10400}" * 11}cd :heart:")
      expect(cooked_astral_wildcard).to include('title=":smile:"')
      expect(cooked_astral_wildcard).not_to include('title=":heart:"')
    end

    it "links watched words adjacent to emojis without corrupting emoji tokens" do
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:link],
        word: "smile",
        replacement: "https://example.com/",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:link],
        word: "*rocket*",
        replacement: "https://example.com/",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:link],
        word: "film*",
        replacement: "https://example.com/films",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:link],
        word: "*book*",
        replacement: "https://example.com/books",
      )

      cooked_emoji_link = PrettyText.cook("smile :smile:")
      expect(cooked_emoji_link).to include('<a href="https://example.com/"')
      expect(cooked_emoji_link).to include('title=":smile:"')
      expect(cooked_emoji_link).not_to include(":<a ")
      expect(PrettyText.cook(":smile:")).to include('title=":smile:"')
      expect(PrettyText.cook(":smile:")).not_to include("<a ")

      cooked_wildcard_emoji_link = PrettyText.cook("rockets :rocket: 🚀")
      expect(cooked_wildcard_emoji_link.scan("<a ").size).to eq(1)
      expect(cooked_wildcard_emoji_link).to include(">rockets</a>")
      expect(cooked_wildcard_emoji_link.scan('title=":rocket:"').size).to eq(2)

      cooked_film_adjacent = PrettyText.cook("films!:heart:")
      expect(cooked_film_adjacent).to include(">films!</a><img ")
      expect(cooked_film_adjacent).to include('title=":heart:"')

      cooked_film_unicode = PrettyText.cook("film🚀")
      expect(cooked_film_unicode).to include('<a href="https://example.com/films"')
      expect(cooked_film_unicode).to include('title=":rocket:"')

      cooked_books_before = PrettyText.cook("books/:heart:")
      expect(cooked_books_before).to include(">books/</a><img ")
      expect(cooked_books_before).to include('title=":heart:"')

      cooked_books_after = PrettyText.cook(":heart:/books")
      expect(cooked_books_after).to include('title=":heart:"')
      expect(cooked_books_after).to include(">/books</a></p>")
    end

    it "enforces per-segment watched-word link caps across emojis and overlapping replacements" do
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:link],
        word: "book",
        replacement: "https://example.com/books",
      )

      many_books_raw = "#{(["book"] * 60).join(" ")} :heart: #{(["book"] * 60).join(" ")}"
      expect(PrettyText.cook(many_books_raw).scan('href="https://example.com/books"').size).to eq(
        120,
      )

      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "pencil",
        replacement: "pen",
      )
      expect(PrettyText.cook(many_books_raw).scan('href="https://example.com/books"').size).to eq(
        120,
      )

      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "colour",
        replacement: "color",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "finale",
        replacement: "end",
      )
      dense_follow_raw = "book finale :heart: #{(["colour"] * 100).join(" ")}"
      cooked_dense_follow = PrettyText.cook(dense_follow_raw)
      expect(cooked_dense_follow).to include(
        '<p><a href="https://example.com/books" rel="noopener nofollow ugc">book</a> end <img ',
      )

      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "new book",
        replacement: "NYC",
      )

      split_60_60 = "#{(["book"] * 60).join(" ")} new book #{(["book"] * 60).join(" ")} :heart:"
      cooked_60_60 = PrettyText.cook(split_60_60)
      expect(cooked_60_60.scan('href="https://example.com/books"').size).to eq(100)
      expect(cooked_60_60).to include(" NYC ")

      split_99_100 = "#{(["book"] * 99).join(" ")} new book #{(["book"] * 100).join(" ")} :heart:"
      expect(PrettyText.cook(split_99_100).scan('href="https://example.com/books"').size).to eq(100)

      repeated_overlaps =
        "#{Array.new(5) { "#{(["book"] * 50).join(" ")} new book" }.join(" ")} :heart:"
      expect(
        PrettyText.cook(repeated_overlaps).scan('href="https://example.com/books"').size,
      ).to eq(100)
    end

    it "preserves repeated overlapping emoji phrase replacements" do
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "I love :heart:",
        replacement: ":star:",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "love :heart:",
        replacement: ":smile:",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: ":heart:",
        replacement: ":sunny:",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: ":wave:",
        replacement: "hello",
      )

      phrases = (["I love :heart:"] * 51).join(" ")
      cooked_leading_wave = PrettyText.cook(":wave: #{phrases}")
      expect(cooked_leading_wave).to start_with("<p>hello <img ")
      expect(cooked_leading_wave.scan('title=":star:"').size).to eq(51)

      cooked_trailing_wave = PrettyText.cook("#{phrases} :wave:")
      expect(cooked_trailing_wave).to end_with(" hello</p>")
      expect(cooked_trailing_wave.scan('title=":star:"').size).to eq(51)
    end

    it "rewinds overlapping replace rules across text and emoji runs" do
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "great :heart:",
        replacement: ":star:",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: ":heart: :heart:",
        replacement: ":sunny:",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "okay soon",
        replacement: "good",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "soon :wave: soon",
        replacement: ":sunny:",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "say I",
        replacement: "X",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "I :heart: I",
        replacement: "Y",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "lets go",
        replacement: ":tada:",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "go go",
        replacement: ":rocket:",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "great now",
        replacement: "super",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "now now",
        replacement: "soon",
      )

      cooked_emoji_pair = PrettyText.cook("great :heart: :heart: :heart:")
      expect(cooked_emoji_pair.scan('title=":star:"').size).to eq(1)
      expect(cooked_emoji_pair.scan('title=":sunny:"').size).to eq(1)
      expect(cooked_emoji_pair).not_to include('title=":heart:"')

      cooked_text_then_emoji_pair = PrettyText.cook("okay soon :wave: soon :wave: soon")
      expect(cooked_text_then_emoji_pair).to start_with("<p>good <img ")
      expect(cooked_text_then_emoji_pair.scan('title=":wave:"').size).to eq(1)
      expect(cooked_text_then_emoji_pair.scan('title=":sunny:"').size).to eq(1)
      expect(cooked_text_then_emoji_pair).not_to include("soon")

      cooked_single_char_overlap = PrettyText.cook("say I :heart: I :heart: I")
      expect(cooked_single_char_overlap).to start_with("<p>X <img ")
      expect(cooked_single_char_overlap).to end_with(" Y</p>")
      expect(cooked_single_char_overlap.scan('title=":heart:"').size).to eq(1)

      cooked_plain_overlap = PrettyText.cook("lets go go go")
      expect(cooked_plain_overlap.scan('title=":tada:"').size).to eq(1)
      expect(cooked_plain_overlap.scan('title=":rocket:"').size).to eq(1)
      expect(cooked_plain_overlap).not_to include("go")

      cooked_plain_before_emoji = PrettyText.cook("great now now now :heart:")
      expect(cooked_plain_before_emoji).to start_with("<p>super soon <img ")
      expect(cooked_plain_before_emoji).to include('title=":heart:"')
    end

    it "rewinds overlapping emoji-spanning replace rules before repeated trailing words" do
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "great :heart: now",
        replacement: ":star:",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "now now",
        replacement: ":sunny:",
      )

      cooked_emoji_then_text_pair = PrettyText.cook("great :heart: now now now")
      expect(cooked_emoji_then_text_pair.scan('title=":star:"').size).to eq(1)
      expect(cooked_emoji_then_text_pair.scan('title=":sunny:"').size).to eq(1)
      expect(cooked_emoji_then_text_pair).not_to include("now")
    end

    it "preserves wildcard replace and link rules across emoji boundaries" do
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "film*",
        replacement: "movie",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "new york",
        replacement: ":statue_of_liberty:",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:link],
        word: "york*",
        replacement: "https://example.com/york",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "lets go",
        replacement: ":tada:",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "go go*",
        replacement: ":rocket:",
      )

      expect(PrettyText.cook("film films!:heart:")).to eq("<p>movie movie</p>")
      expect(PrettyText.cook("films!:heart: film")).to eq("<p>movie movie</p>")
      expect(PrettyText.cook("film films!:heart: film")).to eq("<p>movie movie movie</p>")

      cooked_replace_and_link = PrettyText.cook("new york/yorkshire")
      expect(cooked_replace_and_link).to include('title=":statue_of_liberty:"')
      expect(cooked_replace_and_link).to include(
        '/<a href="https://example.com/york" rel="noopener nofollow ugc">yorkshire</a></p>',
      )

      cooked_go_heart = PrettyText.cook("lets go go go!:heart:")
      expect(cooked_go_heart.scan('title=":tada:"').size).to eq(1)
      expect(cooked_go_heart.scan('title=":rocket:"').size).to eq(1)
      expect(cooked_go_heart).not_to include('title=":heart:"')
    end

    it "preserves overlapping wildcard replace rules around emojis" do
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "lets go",
        replacement: ":tada:",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "go *g*",
        replacement: "REPL",
      )

      cooked_grin = PrettyText.cook("lets go go :grin: and go :grin:")
      expect(cooked_grin).to include('title=":tada:"')
      expect(cooked_grin).to end_with(" REPL and REPL</p>")
    end

    it "terminates cleanly on zero-width astral regexp replacements alongside emojis" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: '(?=\p{L})',
        replacement: "!",
      )

      expect(PrettyText.cook("\u{10400} :heart:")).to include("<p>!\u{10400} <img ")
      expect(PrettyText.cook("中\u{10400} :heart:")).to include("<p>!中!\u{10400} <img ")
    end

    it "renders HTML emoji phrases without breaking plain HTML replacement" do
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "great :tada:",
        replacement: "<b>excellent</b>",
        html: true,
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "name",
        replacement: "<b>OK</b>",
        html: true,
      )

      expect(PrettyText.cook("very great :tada: today")).to eq("<p>very <b>excellent</b> today</p>")
      expect(PrettyText.cook("very great :tada: today :heart:")).to start_with(
        "<p>very <b>excellent</b> today <img ",
      )
      expect(PrettyText.cook("{name} :heart:")).to start_with("<p>{<b>OK</b>} <img ")
      expect(PrettyText.cook("[{name}](https://example.org)")).to include(">{name}</a>")
    end

    it "preserves word boundaries when recovering wildcard replacements before censored ranges" do
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "cat")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "foo*",
        replacement: ":star:",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "visit :heart:/*",
        replacement: ":star:",
      )

      mask = WordWatcher::REPLACEMENT_LETTER * 3
      expect(PrettyText.cook("foo/cat")).to end_with(">/#{mask}</p>")
      expect(PrettyText.cook("foo-cat")).to end_with(">-#{mask}</p>")
      expect(PrettyText.cook("foo,cat")).to end_with(">,#{mask}</p>")
      expect(PrettyText.cook("foo cat")).to end_with("> #{mask}</p>")
      expect(PrettyText.cook("foo/ cat")).to end_with("> #{mask}</p>")

      cooked_phrase = PrettyText.cook("visit :heart:/cat")
      expect(cooked_phrase).to start_with("<p>visit <img ")
      expect(cooked_phrase).to include('title=":heart:"')
      expect(cooked_phrase).to end_with(">/#{mask}</p>")
    end

    it "preserves censor precedence, single replacement, and link exclusion in regexp mode" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "red dog")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: '\p{L}og',
        replacement: "puppy",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: '(?:(?<!\S)\S*|(?<=\S))\p{L}og',
        replacement: "hound",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: 'N\p{Lu}',
        replacement: "NY City",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: 'brav\p{L}',
        replacement: ":smile:",
      )

      cooked_censor = PrettyText.cook("red dog :heart:")
      expect(cooked_censor).to start_with("<p>#{WordWatcher::REPLACEMENT_LETTER * 7} <img ")
      expect(cooked_censor).to include('title=":heart:"')

      cooked_single = PrettyText.cook("NY :smile:")
      expect(cooked_single).to start_with("<p>NY City <img ")
      expect(cooked_single).not_to include("NY City City")

      cooked_link = PrettyText.cook("[bravo](https://example.com)")
      expect(cooked_link).to include(">bravo</a>")
      expect(cooked_link).not_to include('title=":smile:"')
    end

    it "preserves lookahead censorship after adjacent replacements alongside emojis" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "red(?= watermelon)")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "watermelon",
        replacement: "X",
      )

      expect(PrettyText.cook("watermelon red watermelon")).to eq(
        "<p>X #{WordWatcher::REPLACEMENT_LETTER * 3} X</p>",
      )
      cooked = PrettyText.cook("watermelon red watermelon :heart:")
      expect(cooked).to start_with("<p>X #{WordWatcher::REPLACEMENT_LETTER * 3} X <img ")
      expect(cooked).to include('title=":heart:"')
    end

    it "preserves lookbehind censorship after adjacent replacements alongside emojis" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "(?<=watermelon )red")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "watermelon",
        replacement: "X",
      )

      cooked = PrettyText.cook("watermelon red :heart:")
      expect(cooked).to start_with("<p>X #{WordWatcher::REPLACEMENT_LETTER * 3} <img ")
      expect(cooked).to include('title=":heart:"')
    end

    it "does not double-censor negative lookahead patterns alongside emojis" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "blue(?! red)|red")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "unused",
        replacement: "other",
      )

      cooked = PrettyText.cook("blue red :heart:")
      expect(cooked).to start_with("<p>blue #{WordWatcher::REPLACEMENT_LETTER * 3} <img ")
      expect(cooked).to include('title=":heart:"')
    end

    it "preserves emoji shortcuts when leading whitespace before a censored word is censored" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: '\sred')
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "unused",
        replacement: "other",
      )

      cooked = PrettyText.cook(":) red :heart:")
      expect(cooked).to include('title=":slight_smile:"')
      expect(cooked).to include("#{WordWatcher::REPLACEMENT_LETTER * 4} <img ")
      expect(cooked).to include('title=":heart:"')
    end

    it "censors newly formed phrases created by contextual replacements alongside unrelated censored words" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "secret|blue sky")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "(?<=go )cyan",
        replacement: "blue",
      )

      cooked_with_censor = PrettyText.cook("secret go cyan sky :heart:")
      expect(cooked_with_censor).to start_with(
        "<p>#{WordWatcher::REPLACEMENT_LETTER * 6} go #{WordWatcher::REPLACEMENT_LETTER * 8} <img ",
      )
      expect(cooked_with_censor).to include('title=":heart:"')

      cooked_without_censor = PrettyText.cook("public go cyan sky :heart:")
      expect(cooked_without_censor).to start_with(
        "<p>public go #{WordWatcher::REPLACEMENT_LETTER * 8} <img ",
      )
      expect(cooked_without_censor).to include('title=":heart:"')
    end

    it "defers negative lookaround replacements to watched-words for single apply, link exclusion, and HTML" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "secret")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "(?<!secret )NY",
        replacement: "NY City",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "tag(?! secret)",
        replacement: "<b>label</b>",
        html: true,
      )

      cooked_single = PrettyText.cook("secret NY :heart:")
      expect(cooked_single).to start_with("<p>#{WordWatcher::REPLACEMENT_LETTER * 6} NY City <img ")
      expect(cooked_single).not_to include("NY City City")

      cooked_link = PrettyText.cook("[:heart: secret NY](https://example.org)")
      expect(cooked_link).to include("#{WordWatcher::REPLACEMENT_LETTER * 6} NY</a>")
      expect(cooked_link).not_to include("NY City")

      cooked_html = PrettyText.cook("tag secret :heart:")
      expect(cooked_html).to start_with(
        "<p><b>label</b> #{WordWatcher::REPLACEMENT_LETTER * 6} <img ",
      )
    end

    it "preserves emoji phrase replacements with optional punctuation beside censored words" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "secret")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: '(?:\W{3} )?news :heart:',
        replacement: ":star:",
      )

      cooked_prefix = PrettyText.cook("secret news :heart:")
      expect(cooked_prefix).to start_with("<p>#{WordWatcher::REPLACEMENT_LETTER * 6} <img ")
      expect(cooked_prefix).to include('title=":star:"')
      expect(cooked_prefix).not_to include('title=":heart:"')

      expect(PrettyText.cook("public news :heart:")).to include('title=":star:"')
    end

    it "preserves emoji phrase replacements with trailing optional punctuation beside censored words" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "secret")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: 'news :heart:(?: \W{3})?',
        replacement: ":star:",
      )

      cooked_suffix = PrettyText.cook("news :heart: secret")
      expect(cooked_suffix).to include('title=":star:"')
      expect(cooked_suffix).to include("> #{WordWatcher::REPLACEMENT_LETTER * 6}</p>")
      expect(cooked_suffix).not_to include('title=":heart:"')

      cooked_punct = PrettyText.cook("news :heart: !!!")
      expect(cooked_punct).to include('title=":star:"')
      expect(cooked_punct).not_to include("!!!")

      cooked_multi = PrettyText.cook("news :heart: secret and news :heart: public")
      expect(cooked_multi.scan('title=":star:"').length).to eq(2)
      expect(cooked_multi).to include("#{WordWatcher::REPLACEMENT_LETTER * 6} and ")
    end

    it "preserves explicit alternative emoji phrase replacements beside censored words" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "secret")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: 'news :heart: \W{3}|news :heart:',
        replacement: ":star:",
      )

      cooked_alt = PrettyText.cook("news :heart: secret")
      expect(cooked_alt).to include('title=":star:"')
      expect(cooked_alt).to include("> #{WordWatcher::REPLACEMENT_LETTER * 6}</p>")
      expect(cooked_alt).not_to include('title=":heart:"')
    end

    it "preserves original start and end anchor semantics beside censored words" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "secret")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: '^\s*big news :heart:|news :heart:',
        replacement: ":star:",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: 'hot :smile: today\s*$|hot :smile:',
        replacement: ":sunny:",
      )

      cooked_start = PrettyText.cook("secret big news :heart:")
      expect(cooked_start).to start_with("<p>#{WordWatcher::REPLACEMENT_LETTER * 6} big <img ")
      expect(cooked_start).to include('title=":star:"')
      expect(cooked_start).not_to include('title=":heart:"')

      cooked_end = PrettyText.cook("hot :smile: today secret")
      expect(cooked_end).to include('title=":sunny:"')
      expect(cooked_end).to include(" today #{WordWatcher::REPLACEMENT_LETTER * 6}</p>")
      expect(cooked_end).not_to include('title=":smile:"')
    end

    it "preserves non-overlapping consuming emoji phrase replacements regardless of censored character classes" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "_id")
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "private note")
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "秘密")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: 'news :heart:(?: \W+)?',
        replacement: ":star:",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: 'note :smile:(?: \S+!)?',
        replacement: ":sunny:",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: 'info :tada:(?: [^\u4e00-\u9fa5]+)?',
        replacement: ":rocket:",
      )

      cooked_underscore = PrettyText.cook("news :heart: _id")
      expect(cooked_underscore).to include('title=":star:"')
      expect(cooked_underscore).to include("> #{WordWatcher::REPLACEMENT_LETTER * 3}</p>")
      expect(cooked_underscore).not_to include('title=":heart:"')

      cooked_space = PrettyText.cook("note :smile: private note!")
      expect(cooked_space).to include('title=":sunny:"')
      expect(cooked_space).to include("> #{WordWatcher::REPLACEMENT_LETTER * 12}!</p>")
      expect(cooked_space).not_to include('title=":smile:"')

      cooked_han = PrettyText.cook("info :tada: 秘密")
      expect(cooked_han).to include('title=":rocket:"')
      expect(cooked_han).to include("> #{WordWatcher::REPLACEMENT_LETTER * 2}</p>")
      expect(cooked_han).not_to include('title=":tada:"')
    end

    it "preserves emoji phrase replacements with optional suffixes when contextual assertions are present" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "secret")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: '\bnews :heart:(?: \W{3})?',
        replacement: ":star:",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: 'note :smile:(?: \W{3})?|(?<=big )sale',
        replacement: ":sunny:",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: '^\s*big info :tada:|\binfo :tada:',
        replacement: ":rocket:",
      )

      cooked_boundary = PrettyText.cook("news :heart: secret")
      expect(cooked_boundary).to include('title=":star:"')
      expect(cooked_boundary).to include("> #{WordWatcher::REPLACEMENT_LETTER * 6}</p>")
      expect(cooked_boundary).not_to include('title=":heart:"')

      cooked_alt = PrettyText.cook("note :smile: secret")
      expect(cooked_alt).to include('title=":sunny:"')
      expect(cooked_alt).to include("> #{WordWatcher::REPLACEMENT_LETTER * 6}</p>")
      expect(cooked_alt).not_to include('title=":smile:"')

      cooked_anchored = PrettyText.cook("secret big info :tada:")
      expect(cooked_anchored).to start_with("<p>#{WordWatcher::REPLACEMENT_LETTER * 6} big <img ")
      expect(cooked_anchored).to include('title=":rocket:"')
      expect(cooked_anchored).not_to include('title=":tada:"')
    end

    it "preserves contextual emoji phrase replacements when censorship splits a prefix" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "note")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: '\b(?:book )?club :heart:',
        replacement: ":star:",
      )

      cooked_notebook = PrettyText.cook("notebook club :heart:")
      expect(cooked_notebook).to start_with("<p>#{WordWatcher::REPLACEMENT_LETTER * 4}book <img ")
      expect(cooked_notebook).to include('title=":star:"')
      expect(cooked_notebook).not_to include('title=":heart:"')

      cooked_schoolbook = PrettyText.cook("schoolbook club :heart:")
      expect(cooked_schoolbook).to start_with("<p>schoolbook <img ")
      expect(cooked_schoolbook).to include('title=":star:"')

      expect(PrettyText.cook("book club :heart:")).to include('title=":star:"')
    end

    it "preserves contextual emoji phrase replacements flanked by censored words" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "secret")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: '^\s*big news :heart:|\bnews :heart:(?: \W{3})?',
        replacement: ":star:",
      )

      cooked_flanked = PrettyText.cook("secret big news :heart: secret")
      expect(cooked_flanked).to start_with("<p>#{WordWatcher::REPLACEMENT_LETTER * 6} big <img ")
      expect(cooked_flanked).to include('title=":star:"')
      expect(cooked_flanked).to end_with(" #{WordWatcher::REPLACEMENT_LETTER * 6}</p>")
      expect(cooked_flanked).not_to include('title=":heart:"')
    end

    it "preserves lookahead context involving emojis alongside unrelated censored words" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "secret")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "tag(?= :heart:)",
        replacement: "label",
      )

      cooked_ahead = PrettyText.cook("secret tag :heart:")
      expect(cooked_ahead).to start_with("<p>#{WordWatcher::REPLACEMENT_LETTER * 6} label <img ")
      expect(cooked_ahead).to include('title=":heart:"')
    end

    it "preserves lookbehind context involving emojis alongside unrelated censored words" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "secret")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "(?<=:heart: )tag",
        replacement: "label",
      )

      cooked_behind = PrettyText.cook(":heart: tag secret")
      expect(cooked_behind).to include('title=":heart:"')
      expect(cooked_behind).to end_with(" label #{WordWatcher::REPLACEMENT_LETTER * 6}</p>")
    end

    it "preserves optional non-digit suffixes beside censored digits" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "123")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: '(?<!old )news :heart:(?: \D+)?',
        replacement: ":star:",
      )

      cooked_digits = PrettyText.cook("news :heart: 123")
      expect(cooked_digits).to include('title=":star:"')
      expect(cooked_digits).to end_with(" #{WordWatcher::REPLACEMENT_LETTER * 3}</p>")
      expect(cooked_digits).not_to include('title=":heart:"')
    end

    it "keeps contextual replacement counts consistent regardless of unrelated censorship" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "secret")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "(?<!x)cat",
        replacement: "dog",
      )

      cooked_public_count = PrettyText.cook("public #{(["cat"] * 101).join(" ")} :heart:")
      cooked_secret_count = PrettyText.cook("secret #{(["cat"] * 101).join(" ")} :heart:")
      expect(cooked_public_count.scan("dog").size).to eq(101)
      expect(cooked_secret_count.scan("dog").size).to eq(101)
      expect(cooked_secret_count).to start_with("<p>#{WordWatcher::REPLACEMENT_LETTER * 6} dog ")
    end

    it "resumes after a censored-overlapping replacement so later eligible matches still censor newly formed phrases" do
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "red go")
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "blue sky")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "go go",
        replacement: "blue",
      )

      cooked_lower = PrettyText.cook("red go go go sky :heart:")
      expect(cooked_lower).to start_with(
        "<p>#{WordWatcher::REPLACEMENT_LETTER * 6} #{WordWatcher::REPLACEMENT_LETTER * 8} <img ",
      )
      expect(cooked_lower).to include('title=":heart:"')

      cooked_upper = PrettyText.cook("red GO go go sky :heart:")
      expect(cooked_upper).to start_with(
        "<p>#{WordWatcher::REPLACEMENT_LETTER * 6} #{WordWatcher::REPLACEMENT_LETTER * 8} <img ",
      )
      expect(cooked_upper).to include('title=":heart:"')
    end

    it "resumes after a censored-overlapping emoji phrase match so a later eligible emoji phrase still replaces" do
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "red go")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "go :heart: go",
        replacement: ":star:",
      )

      cooked = PrettyText.cook("red go :heart: go :heart: go")
      expect(cooked).to start_with("<p>#{WordWatcher::REPLACEMENT_LETTER * 6} <img ")
      expect(cooked.scan('title=":heart:"').size).to eq(1)
      expect(cooked.scan('title=":star:"').size).to eq(1)
      expect(cooked).not_to include("go")
    end

    it "preserves eligible wildcard replacements between and before censored ranges so newly formed phrases are censored" do
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "red")
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "bluecat")
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "green")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "*cat",
        replacement: "green",
      )

      cooked_between = PrettyText.cook("red/bobcat/bluecat :heart:")
      expect(cooked_between).to start_with(
        "<p>#{WordWatcher::REPLACEMENT_LETTER * 3}/#{WordWatcher::REPLACEMENT_LETTER * 5}/#{WordWatcher::REPLACEMENT_LETTER * 7} <img ",
      )
      expect(cooked_between).to include('title=":heart:"')

      cooked_upper = PrettyText.cook("red/bobcat/BLUECAT :heart:")
      expect(cooked_upper).to start_with(
        "<p>#{WordWatcher::REPLACEMENT_LETTER * 3}/#{WordWatcher::REPLACEMENT_LETTER * 5}/#{WordWatcher::REPLACEMENT_LETTER * 7} <img ",
      )

      cooked_before = PrettyText.cook("bobcat/bluecat :heart:")
      expect(cooked_before).to start_with(
        "<p>#{WordWatcher::REPLACEMENT_LETTER * 5}/#{WordWatcher::REPLACEMENT_LETTER * 7} <img ",
      )
    end

    it "preserves eligible wildcard emoji replacements between and before censored ranges" do
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "red")
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "bluecat")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "*cat",
        replacement: ":star:",
      )

      cooked_between = PrettyText.cook("red/bobcat/bluecat :heart:")
      expect(cooked_between).to start_with("<p>#{WordWatcher::REPLACEMENT_LETTER * 3}/<img ")
      expect(cooked_between).to include('title=":star:"')
      expect(cooked_between).to include("/#{WordWatcher::REPLACEMENT_LETTER * 7} <img ")
      expect(cooked_between).to include('title=":heart:"')

      cooked_before = PrettyText.cook("bobcat/bluecat :heart:")
      expect(cooked_before).to start_with("<p><img ")
      expect(cooked_before).to include('title=":star:"')
      expect(cooked_before).to include("/#{WordWatcher::REPLACEMENT_LETTER * 7} <img ")
    end

    it "preserves eligible regexp alternatives between and before censored ranges so newly formed phrases are censored" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "red|green|blue sky")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "red .* green|go",
        replacement: "blue",
      )

      cooked_between = PrettyText.cook("red go sky green :heart:")
      expect(cooked_between).to start_with(
        "<p>#{WordWatcher::REPLACEMENT_LETTER * 3} #{WordWatcher::REPLACEMENT_LETTER * 8} #{WordWatcher::REPLACEMENT_LETTER * 5} <img ",
      )
      expect(cooked_between).to include('title=":heart:"')

      cooked_before = PrettyText.cook("public red go sky green :heart:")
      expect(cooked_before).to start_with(
        "<p>public #{WordWatcher::REPLACEMENT_LETTER * 3} #{WordWatcher::REPLACEMENT_LETTER * 8} #{WordWatcher::REPLACEMENT_LETTER * 5} <img ",
      )
    end

    it "preserves eligible regexp emoji alternatives between censored ranges without matching artificial end anchors" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "red|green")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: 'red .* green|news :heart:|go\s*$',
        replacement: ":star:",
      )

      cooked_emoji = PrettyText.cook("red news :heart: green")
      expect(cooked_emoji).to start_with("<p>#{WordWatcher::REPLACEMENT_LETTER * 3} <img ")
      expect(cooked_emoji).to include('title=":star:"')
      expect(cooked_emoji).to end_with(" #{WordWatcher::REPLACEMENT_LETTER * 5}</p>")
      expect(cooked_emoji).not_to include('title=":heart:"')

      cooked_anchor = PrettyText.cook("red go green :heart:")
      expect(cooked_anchor).to start_with(
        "<p>#{WordWatcher::REPLACEMENT_LETTER * 3} go #{WordWatcher::REPLACEMENT_LETTER * 5} <img ",
      )
      expect(cooked_anchor).not_to include('title=":star:"')
    end

    it "supports named capture groups and backreferences containing dollar signs in regexp replacements" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "(?<price$>USD)\\s+\\k<price$>",
        replacement: "DOLLARS",
      )

      expect(PrettyText.cook("ordinary words")).to eq("<p>ordinary words</p>")
      expect(PrettyText.cook("USD USD :heart:")).to start_with("<p>DOLLARS <img ")
    end

    it "preserves cross-alternative named backreferences without breaking compilation or semantics" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "green")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: '(?<price>USD) \k<price>|(?<unit>kg) \k<price>(?=bag+)',
        replacement: "DOLLARS",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: '(?<color>blue)|news :heart: green|news :heart:\k<color>(?= +green)',
        replacement: ":star:",
        case_sensitive: true,
      )

      expect(PrettyText.cook("ordinary text")).to eq("<p>ordinary text</p>")

      cooked = PrettyText.cook("news :heart: green")
      expect(cooked).to include('title=":star:"')
      expect(cooked).to end_with(" #{WordWatcher::REPLACEMENT_LETTER * 5}</p>")
      expect(cooked).not_to include('title=":heart:"')
    end

    it "preserves right lookahead context and word boundaries when recovering regexp matches between censored ranges" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "red|green|blue sky")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: 'red .* green|go(?= sky \S)',
        replacement: "blue",
        case_sensitive: true,
      )

      cooked_lower = PrettyText.cook("red go sky green :heart:")
      cooked_upper = PrettyText.cook("RED go sky green :heart:")
      expect(cooked_lower).to start_with(
        "<p>#{WordWatcher::REPLACEMENT_LETTER * 3} #{WordWatcher::REPLACEMENT_LETTER * 8} #{WordWatcher::REPLACEMENT_LETTER * 5} <img ",
      )
      expect(cooked_lower).to eq(cooked_upper)

      WatchedWord.destroy_all
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "y")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: 'a y.*z|a(?= yx+\b)',
        replacement: ":star:",
        case_sensitive: true,
      )
      cooked_boundary = PrettyText.cook("a y#{"x" * 20}z :heart:")
      expect(cooked_boundary).not_to include('title=":star:"')
      expect(cooked_boundary).to include("a #{WordWatcher::REPLACEMENT_LETTER}#{"x" * 20}z ")

      WatchedWord.destroy_all
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "y")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "a x y.*z|a(?: x)?(?= y +z| x)",
        replacement: ":star:",
        case_sensitive: true,
      )
      cooked_greedy = PrettyText.cook("a x y#{" " * 20}z :heart:")
      expect(cooked_greedy).to include('title=":star:"')
      expect(cooked_greedy).not_to include(" x ")

      WatchedWord.destroy_all
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "green")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "news .*green|(?=green +end)",
        replacement: ":star:",
        case_sensitive: true,
      )
      cooked_zero_width = PrettyText.cook("news :heart: green end")
      expect(cooked_zero_width).to include('title=":heart:"')
      expect(cooked_zero_width).to include('title=":star:"')
      expect(cooked_zero_width).to end_with("#{WordWatcher::REPLACEMENT_LETTER * 5} end</p>")

      WatchedWord.where(action: WatchedWord.actions[:replace]).destroy_all
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "news .*green|news :heart: |(?=green +end)",
        replacement: ":star:",
        case_sensitive: true,
      )
      cooked_adjacent_zero_width = PrettyText.cook("news :heart: green end")
      expect(cooked_adjacent_zero_width.scan('title=":star:"').size).to eq(2)
      expect(cooked_adjacent_zero_width).to end_with(
        "#{WordWatcher::REPLACEMENT_LETTER * 5} end</p>",
      )

      WatchedWord.destroy_all
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "red[ ]")
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "green")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "(?=green +end)",
        replacement: ":star:",
        case_sensitive: true,
      )
      cooked_between_censors = PrettyText.cook("red green end :heart:")
      expect(cooked_between_censors).to start_with("<p>#{WordWatcher::REPLACEMENT_LETTER * 4}<img ")
      expect(cooked_between_censors).to include('title=":star:"')
      expect(cooked_between_censors).to include("#{WordWatcher::REPLACEMENT_LETTER * 5} end ")

      WatchedWord.destroy_all
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "red.green")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "(?<=red)#{WordWatcher::REPLACEMENT_LETTER}(?=green)",
        replacement: "FLAG",
        case_sensitive: true,
      )
      cooked_literal_square = PrettyText.cook("red#{WordWatcher::REPLACEMENT_LETTER}green :heart:")
      expect(cooked_literal_square).to start_with("<p>#{WordWatcher::REPLACEMENT_LETTER * 9} <img ")
      expect(cooked_literal_square).not_to include("FLAG")

      WatchedWord.destroy_all
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "green")
      [
        '(green)|(red)|(pink)|(blue)|(white)|(gray)|(black)|(?:tan)|([ ]?)\9(?=green +end)',
        '(green)|(red)|(pink)|(blue)|(white)|(gray)|(black)|(tan)|([ ]?)\10(?=green +end)',
      ].each do |pattern|
        WatchedWord.where(action: WatchedWord.actions[:replace]).destroy_all
        Fabricate(
          :watched_word,
          action: WatchedWord.actions[:replace],
          word: pattern,
          replacement: ":star:",
          case_sensitive: true,
        )
        cooked_capture_boundary = PrettyText.cook("green end :heart:")
        expect(cooked_capture_boundary).to include('title=":star:"')
        expect(cooked_capture_boundary).to include("#{WordWatcher::REPLACEMENT_LETTER * 5} end ")
      end
    end

    it "preserves positive lookahead emoji replacements between censored ranges" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "red|green")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: 'red .* green|news :heart:(?=\s+\S)',
        replacement: ":star:",
        case_sensitive: true,
      )

      cooked_lower = PrettyText.cook("red news :heart: green")
      cooked_upper = PrettyText.cook("RED news :heart: green")
      expect(cooked_lower).to start_with("<p>#{WordWatcher::REPLACEMENT_LETTER * 3} <img ")
      expect(cooked_lower).to include('title=":star:"')
      expect(cooked_lower).to end_with(" #{WordWatcher::REPLACEMENT_LETTER * 5}</p>")
      expect(cooked_lower).not_to include('title=":heart:"')
      expect(cooked_lower).to eq(cooked_upper)
    end

    it "preserves end-anchored lookahead emoji replacements between censored ranges" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "red|green")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: 'red .* green|news :heart:(?=\s+green$)',
        replacement: ":star:",
        case_sensitive: true,
      )

      cooked_lower = PrettyText.cook("red news :heart: green")
      cooked_upper = PrettyText.cook("RED news :heart: green")
      expect(cooked_lower).to start_with("<p>#{WordWatcher::REPLACEMENT_LETTER * 3} <img ")
      expect(cooked_lower).to include('title=":star:"')
      expect(cooked_lower).to end_with(" #{WordWatcher::REPLACEMENT_LETTER * 5}</p>")
      expect(cooked_lower).not_to include('title=":heart:"')
      expect(cooked_lower).to eq(cooked_upper)
    end

    it "does not fire negative lookahead or word boundary alternatives against artificial gap ends" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "red|green")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: 'red .* green|news :heart:(?!\s+\S)|news :heart: go\b',
        replacement: ":star:",
        case_sensitive: true,
      )

      cooked_neg_lower = PrettyText.cook("red news :heart: green")
      cooked_neg_upper = PrettyText.cook("RED news :heart: green")
      expect(cooked_neg_lower).to start_with("<p>#{WordWatcher::REPLACEMENT_LETTER * 3} news <img ")
      expect(cooked_neg_lower).to include('title=":heart:"')
      expect(cooked_neg_lower).not_to include('title=":star:"')
      expect(cooked_neg_lower).to eq(cooked_neg_upper)

      cooked_boundary_lower = PrettyText.cook("red news :heart: gogreen")
      cooked_boundary_upper = PrettyText.cook("RED news :heart: gogreen")
      expect(cooked_boundary_lower).to start_with(
        "<p>#{WordWatcher::REPLACEMENT_LETTER * 3} news <img ",
      )
      expect(cooked_boundary_lower).to include('title=":heart:"')
      expect(cooked_boundary_lower).to end_with(" go#{WordWatcher::REPLACEMENT_LETTER * 5}</p>")
      expect(cooked_boundary_lower).not_to include('title=":star:"')
      expect(cooked_boundary_lower).to eq(cooked_boundary_upper)
    end

    it "preserves shorter regexp alternatives starting at the same position as an overlapping match" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "green|blue sky")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "go sky green|go",
        replacement: "blue",
        case_sensitive: true,
      )

      cooked_lower = PrettyText.cook("go sky green :heart:")
      cooked_upper = PrettyText.cook("go sky GREEN :heart:")
      expect(cooked_lower).to start_with(
        "<p>#{WordWatcher::REPLACEMENT_LETTER * 8} #{WordWatcher::REPLACEMENT_LETTER * 5} <img ",
      )
      expect(cooked_lower).to eq(cooked_upper)
    end

    it "preserves optional suffix and lookahead regexp alternatives starting at the same position" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "green|blue sky")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: 'go .* green|go(?= sky \S)',
        replacement: "blue",
        case_sensitive: true,
      )

      cooked_lower = PrettyText.cook("go sky green :heart:")
      cooked_upper = PrettyText.cook("go sky GREEN :heart:")
      expect(cooked_lower).to start_with(
        "<p>#{WordWatcher::REPLACEMENT_LETTER * 8} #{WordWatcher::REPLACEMENT_LETTER * 5} <img ",
      )
      expect(cooked_lower).to eq(cooked_upper)
    end

    it "preserves greedy self-delimited matches before a censored range and same-start optional suffixes" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "red|green|blue sky")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "go(?: sky green)?",
        replacement: "blue",
        case_sensitive: true,
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "news :heart: green|news :heart:",
        replacement: ":star:",
        case_sensitive: true,
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "a.*a",
        replacement: ":sunny:",
        case_sensitive: true,
      )

      expect(PrettyText.cook("go sky green :heart:")).to start_with(
        "<p>#{WordWatcher::REPLACEMENT_LETTER * 8} #{WordWatcher::REPLACEMENT_LETTER * 5} <img ",
      )

      cooked_emoji = PrettyText.cook("news :heart: green")
      expect(cooked_emoji).to include('title=":star:"')
      expect(cooked_emoji).to end_with(" #{WordWatcher::REPLACEMENT_LETTER * 5}</p>")
      expect(cooked_emoji).not_to include('title=":heart:"')

      cooked_greedy = PrettyText.cook("aba red a :heart:")
      expect(cooked_greedy).to start_with("<p><img ")
      expect(cooked_greedy.scan('title=":sunny:"').size).to eq(2)
      expect(cooked_greedy).not_to start_with("<p>:sunny:")
    end

    it "keeps regexp replacement censorship independent of unrelated surrounding prose length" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "ticket|New York City")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: ".{1,64} for NY City ticket|NY",
        replacement: "New York",
        case_sensitive: true,
      )

      base_input = "We have a few early morning trains leaving for NY City ticket :heart:"
      expected_prefix =
        "<p>We have a few early morning trains leaving for #{WordWatcher::REPLACEMENT_LETTER * 13} #{WordWatcher::REPLACEMENT_LETTER * 6} <img "

      [0, 250, 1500].each do |pad_length|
        padded = pad_length == 0 ? base_input : "#{base_input} #{"word " * (pad_length / 5)}"
        cooked = PrettyText.cook(padded)
        expect(cooked).to start_with(expected_prefix)
        expect(cooked).not_to include("New York City")
      end
    end

    it "preserves all eligible regexp replacements across many repeated censored overlaps without dropping matches" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "red|green|blue sky")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "red .* green|go",
        replacement: "blue",
        case_sensitive: true,
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "a.*green|go",
        replacement: "blue",
        case_sensitive: true,
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "red .* green|news :heart:",
        replacement: ":star:",
        case_sensitive: true,
      )

      repeated_reds = "#{"red " * 25}go sky green :heart:"
      expect(PrettyText.cook(repeated_reds)).not_to include("blue sky")

      long_prefix = "#{"red #{"x " * 150}" * 4}red go sky green :heart:"
      expect(PrettyText.cook(long_prefix)).not_to include("blue sky")

      leading_a = "aaa #{"x " * 550}go sky green :heart:"
      expect(PrettyText.cook(leading_a)).not_to include("blue sky")

      many_emojis = "#{"red news :heart: " * 100}green"
      cooked_many = PrettyText.cook(many_emojis)
      expect(cooked_many.scan('title=":star:"').size).to eq(100)
      expect(cooked_many.scan('title=":heart:"').size).to eq(0)
    end

    it "preserves full unmasked right context across multiple censored ranges for regexp lookaheads" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:censor],
        word: "red|amber|green|blue sky",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: 'red .* green|go(?= sky \S+ \S+)',
        replacement: "blue",
        case_sensitive: true,
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "red .* green|news :heart:(?= amber green)",
        replacement: ":star:",
        case_sensitive: true,
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "red .* green|note :smile:(?! amber green)",
        replacement: ":sunny:",
        case_sensitive: true,
      )

      cooked_formed = PrettyText.cook("red go sky amber green :heart:")
      expect(cooked_formed).not_to include("blue sky")
      expect(cooked_formed).to eq(PrettyText.cook("RED go sky amber green :heart:"))

      cooked_pos = PrettyText.cook("red news :heart: amber green")
      expect(cooked_pos).to include('title=":star:"')
      expect(cooked_pos).not_to include('title=":heart:"')
      expect(cooked_pos).to eq(PrettyText.cook("RED news :heart: amber green"))

      cooked_neg = PrettyText.cook("red note :smile: amber green")
      expect(cooked_neg).to include('title=":smile:"')
      expect(cooked_neg).not_to include('title=":sunny:"')
      expect(cooked_neg).to eq(PrettyText.cook("RED note :smile: amber green"))
    end

    it "preserves lookaheads past unrelated prefixes, anchors, and repeated gaps without a validation cutoff" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "red|green|blue sky")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "red .* green|go(?=.*:heart:)",
        replacement: "blue",
        case_sensitive: true,
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "top .* green|news :heart:(?= green)",
        replacement: ":star:",
        case_sensitive: true,
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "top .* green|note :smile:(?! green)",
        replacement: ":sunny:",
        case_sensitive: true,
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: 'foo .* green|item :tada:(?=\s+green$)',
        replacement: ":rocket:",
        case_sensitive: true,
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: 'x.*z|ping :wave:(?=\s+\S)',
        replacement: ":clap:",
        case_sensitive: true,
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "foo .* green|hop(?!.*green)",
        replacement: ":fire:",
        case_sensitive: true,
      )

      expect(PrettyText.cook("red go sky red green :heart:")).to eq(
        PrettyText.cook("RED go sky red green :heart:"),
      )

      cooked_top_pos = PrettyText.cook("top news :heart: green")
      expect(cooked_top_pos).to include('title=":star:"')
      expect(cooked_top_pos).not_to include('title=":heart:"')

      cooked_top_neg_many = PrettyText.cook("top #{"note :smile: " * 28}green")
      expect(cooked_top_neg_many.scan('title=":sunny:"').size).to eq(27)
      expect(cooked_top_neg_many.scan('title=":smile:"').size).to eq(1)

      cooked_top_neg_padded = PrettyText.cook("top #{"note :smile: " * 3}green #{"word " * 300}")
      expect(cooked_top_neg_padded.scan('title=":sunny:"').size).to eq(2)
      expect(cooked_top_neg_padded.scan('title=":smile:"').size).to eq(1)

      cooked_foo_end = PrettyText.cook("foo item :tada: green")
      expect(cooked_foo_end).to include('title=":rocket:"')
      expect(cooked_foo_end).not_to include('title=":tada:"')

      cooked_xz = PrettyText.cook("x x ping :wave: red z")
      expect(cooked_xz).to include('title=":clap:"')
      expect(cooked_xz).not_to include('title=":wave:"')

      cooked_hop = PrettyText.cook("foo #{"hop " * 10}#{"x " * 800}green :heart:")
      expect(cooked_hop.scan('title=":fire:"').size).to eq(0)
    end

    it "handles high-density replacements on both sides of a censored range without stack overflow" do
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "secret")
      Fabricate(:watched_word, action: WatchedWord.actions[:replace], word: "中", replacement: "文")

      cooked_after = PrettyText.cook("secret #{"中" * 140_000} :heart:")
      expect(cooked_after).to start_with("<p>#{WordWatcher::REPLACEMENT_LETTER * 6} #{"文" * 16}")
      expect(cooked_after).to include('title=":heart:"')

      cooked_before = PrettyText.cook("#{"中" * 140_000} secret :heart:")
      expect(cooked_before).to start_with("<p>#{"文" * 16}")
      expect(cooked_before).to include(" #{WordWatcher::REPLACEMENT_LETTER * 6} <img ")
      expect(cooked_before).to include('title=":heart:"')
    end

    it "handles high-density censored ranges with denied emojis without stack overflow" do
      SiteSetting.emoji_deny_list = "smile"
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "a")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "foo",
        replacement: "bar",
      )

      cooked_denied_dense = PrettyText.cook(":smile: #{"a " * 130_000}foo :heart:")
      expect(cooked_denied_dense).to start_with("<p> #{WordWatcher::REPLACEMENT_LETTER} ")
      expect(cooked_denied_dense).to include(" bar <img ")
      expect(cooked_denied_dense).to include('title=":heart:"')
    end

    it "preserves regexp alternatives alongside emojis and lookarounds" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "very big",
        replacement: ":tada:",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "BIG NEWS :heart|news :heart: :smile:",
        replacement: ":rocket:",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "A.* :heart|idea :heart: :smile:",
        replacement: ":rocket:",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "cat!:dog|(?<!red )cat!",
        replacement: "pet!",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "fox!:dog|(?<=red )fox!",
        replacement: "vixen!",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "owl!:DOG|owl!(?=:dog:)",
        replacement: "bird!",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "bat!:DOG|bat!(?=:$)",
        replacement: "wing!",
      )

      cooked_direct = PrettyText.cook("news :heart: :smile:")
      expect(cooked_direct.scan('title=":rocket:"').size).to eq(1)
      expect(cooked_direct).not_to include("news")

      cooked_without_winner = PrettyText.cook("big news :heart: :smile:")
      expect(cooked_without_winner).to start_with("<p>big <img ")
      expect(cooked_without_winner.scan('title=":rocket:"').size).to eq(1)
      expect(cooked_without_winner).not_to include("news")

      cooked_prefixed = PrettyText.cook("our big news :heart: :smile:")
      expect(cooked_prefixed).to start_with("<p>our big <img ")
      expect(cooked_prefixed.scan('title=":rocket:"').size).to eq(1)

      cooked_double_without_winner =
        PrettyText.cook("big news :heart: :smile: and big news :heart: :smile:")
      expect(cooked_double_without_winner.scan('title=":rocket:"').size).to eq(2)
      expect(cooked_double_without_winner).not_to include("news")

      cooked_overlap = PrettyText.cook("very big news :heart: :smile:")
      expect(cooked_overlap.scan('title=":tada:"').size).to eq(1)
      expect(cooked_overlap.scan('title=":rocket:"').size).to eq(1)
      expect(cooked_overlap).not_to include("news")

      cooked_bad_idea = PrettyText.cook("a bad idea :heart: :smile:")
      expect(cooked_bad_idea).to start_with("<p>a bad <img ")
      expect(cooked_bad_idea.scan('title=":rocket:"').size).to eq(1)
      expect(cooked_bad_idea).not_to include("idea")

      cooked_good_idea = PrettyText.cook("a good idea :heart: :smile:")
      expect(cooked_good_idea).to start_with("<p>a good <img ")
      expect(cooked_good_idea.scan('title=":rocket:"').size).to eq(1)
      expect(cooked_good_idea).not_to include("idea")

      expect(PrettyText.cook("red cat!:DOG:")).to start_with("<p>red cat!<img ")
      expect(PrettyText.cook("blue cat!:DOG:")).to start_with("<p>blue pet!<img ")
      expect(PrettyText.cook("red fox!:DOG:")).to start_with("<p>red vixen!<img ")
      expect(PrettyText.cook("blue fox!:DOG:")).to start_with("<p>blue fox!<img ")
      expect(PrettyText.cook("owl!:dog:")).to start_with("<p>bird!<img ")
      expect(PrettyText.cook("bat!:dog:")).to start_with("<p>bat!<img ")
    end

    it "recovers valid regexp alternatives after long prefixes" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "X+ news :heart|news :heart: :smile:",
        replacement: ":rocket:",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "BIG .+ story :heart|story :heart: :smile:",
        replacement: ":star:",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "(?:FOO )+note :heart|note :heart: :smile:",
        replacement: ":tada:",
      )

      [31, 32, 500].each do |count|
        cooked = PrettyText.cook("#{"x" * count} news :heart: :smile:")
        expect(cooked).to start_with("<p>#{"x" * count} <img ")
        expect(cooked.scan('title=":rocket:"').size).to eq(1)
        expect(cooked).not_to include("news")
      end

      [1007, 1500].each do |count|
        cooked = PrettyText.cook("big #{"a" * count} story :heart: :smile:")
        expect(cooked.scan('title=":star:"').size).to eq(1)
        expect(cooked).not_to include("story")
      end

      cooked_stride = PrettyText.cook("#{"foo " * 100}note :heart: :smile:")
      expect(cooked_stride.scan('title=":tada:"').size).to eq(1)
      expect(cooked_stride).not_to include("note")
    end

    # Makes sure that mini_racer/libv8-node env doesn't regress
    it "finishes in a timely matter" do
      sql = 1500.times.map { |i| <<~SQL }.join
        INSERT INTO watched_words
        (created_at, updated_at, word, action, replacement)
        VALUES
        (
          :now,
          :now,
          'word_#{i}',
          :action,
          'replacement_#{i}'
        );
      SQL

      DB.exec(sql, now: Time.current, action: WatchedWord.actions[:replace])

      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "nope",
        replacement: "yep",
      )

      # Due to a bug in node 18.16 and lower this takes about 11s.
      # On node 18.19 and newer it takes about 250ms
      expect do
        Timeout.timeout(3) do
          expect(PrettyText.cook("abc nope def")).to match_html("<p>abc yep def</p>")
        end
      end.not_to raise_error
    end

    it "replaces words with other words" do
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "dolor sit*",
        replacement: "something else",
      )

      expect(PrettyText.cook("Lorem ipsum dolor sit amet")).to match_html(<<~HTML)
        <p>Lorem ipsum something else amet</p>
      HTML

      expect(PrettyText.cook("Lorem ipsum dolor sits amet")).to match_html(<<~HTML)
        <p>Lorem ipsum something else amet</p>
      HTML

      expect(PrettyText.cook("Lorem ipsum dolor sittt amet")).to match_html(<<~HTML)
        <p>Lorem ipsum something else amet</p>
      HTML

      expect(PrettyText.cook("Lorem ipsum xdolor sit amet")).to match_html(<<~HTML)
        <p>Lorem ipsum xdolor sit amet</p>
      HTML
    end

    it "replaces words with wildcards" do
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "*dolor*",
        replacement: "something else",
      )

      expect(PrettyText.cook("Lorem ipsum xdolorx sit amet")).to match_html(<<~HTML)
        <p>Lorem ipsum something else sit amet</p>
      HTML
    end

    it "replaces words with links" do
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:link],
        word: "meta",
        replacement: "https://meta.discourse.org",
      )

      expect(PrettyText.cook("Meta is a Discourse forum")).to match_html(<<~HTML)
        <p>
          <a href=\"https://meta.discourse.org\" rel=\"noopener nofollow ugc\">Meta</a>
          is a Discourse forum
        </p>
      HTML
    end

    it "works with regex" do
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "f.o",
        replacement: "test",
      )

      expect(PrettyText.cook("foo")).to match_html("<p>foo</p>")
      expect(PrettyText.cook("f.o")).to match_html("<p>test</p>")

      SiteSetting.watched_words_regular_expressions = true

      expect(PrettyText.cook("foo")).to match_html("<p>test</p>")
      expect(PrettyText.cook("f.o")).to match_html("<p>test</p>")
    end

    it "does not replace hashtags and mentions" do
      Fabricate(:user, username: "test")
      category = Fabricate(:category, slug: "test", name: "test")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "test",
        replacement: "discourse",
      )

      cooked = PrettyText.cook("@test #test test")
      expect(cooked).to have_tag("a", text: "@test", with: { class: "mention", href: "/u/test" })
      expect(cooked).to have_tag(
        "a",
        text: "test",
        with: {
          class: "hashtag-cooked",
          href: "/c/test/#{category.id}",
          "data-type": "category",
          "data-slug": category.slug,
          "data-id": category.id,
        },
      ) do
        with_tag("span", with: { class: "hashtag-icon-placeholder" })
      end
      expect(cooked).to include("discourse")
    end

    it "does not replace hashtags and mentions when watched words are regular expressions" do
      SiteSetting.watched_words_regular_expressions = true

      Fabricate(:user, username: "test")
      category = Fabricate(:category, slug: "test", name: "test")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "es",
        replacement: "discourse",
      )

      cooked = PrettyText.cook("@test #test test")
      expect(cooked).to have_tag("a", text: "@test", with: { class: "mention", href: "/u/test" })
      expect(cooked).to have_tag(
        "a",
        text: "test",
        with: {
          class: "hashtag-cooked",
          href: "/c/test/#{category.id}",
          "data-type": "category",
          "data-slug": category.slug,
          "data-id": category.id,
        },
      ) do
        with_tag("span", with: { class: "hashtag-icon-placeholder" })
      end
      expect(cooked).to include("tdiscourset")
    end

    it "supports overlapping words" do
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:link],
        word: "meta",
        replacement: "https://meta.discourse.org",
      )
      Fabricate(:watched_word, action: WatchedWord.actions[:replace], word: "iz", replacement: "is")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:link],
        word: "discourse",
        replacement: "https://discourse.org",
      )

      expect(PrettyText.cook("Meta iz a Discourse forum")).to match_html(<<~HTML)
        <p>
          <a href="https://meta.discourse.org" rel="noopener nofollow ugc">Meta</a>
          is a
          <a href="https://discourse.org" rel="noopener nofollow ugc">Discourse</a>
          forum
        </p>
      HTML
    end

    it "keeps HTML replacements self-contained" do
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "apple",
        replacement: '<abbr title="fruit">apple</abbr>',
        html: true,
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "banana",
        replacement: "<span>",
        html: true,
      )

      expect(PrettyText.cook("apple pie")).to eq('<p><abbr title="fruit">apple</abbr> pie</p>')
      expect(PrettyText.cook("banana bread")).to eq("<p><span></span> bread</p>")
    end

    it "does not emit HTML replacements when the sanitizer is disabled" do
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "apple",
        replacement: "orange",
      )
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "banana",
        replacement: "<b>bold</b>",
        html: true,
      )

      expect(PrettyText.cook("apple banana", sanitize: false)).to eq(
        "<p>orange &lt;b&gt;bold&lt;/b&gt;</p>",
      )
    end
  end

  it "supports typographer" do
    SiteSetting.enable_markdown_typographer = true
    expect(PrettyText.cook("->")).to eq("<p> → </p>")

    SiteSetting.enable_markdown_typographer = false
    expect(PrettyText.cook("->")).to eq("<p>-&gt;</p>")
  end

  it "uses quotation marks from site settings" do
    SiteSetting.enable_markdown_typographer = true
    expect(PrettyText.cook(%q|"Do you know," he said, "what 'Discourse' is?"|)).to eq(
      "<p>“Do you know,” he said, “what ‘Discourse’ is?”</p>",
    )

    SiteSetting.markdown_typographer_quotation_marks = "„|“|‚|‘"
    expect(PrettyText.cook(%q|"Weißt du", sagte er, "was 'Discourse' ist?"|)).to eq(
      "<p>„Weißt du“, sagte er, „was ‚Discourse‘ ist?“</p>",
    )
  end

  it "handles onebox correctly" do
    expect(PrettyText.cook("http://a.com\nhttp://b.com").split("onebox").length).to eq(3)
    expect(PrettyText.cook("http://a.com\n\nhttp://b.com").split("onebox").length).to eq(3)
    expect(PrettyText.cook("a\nhttp://a.com")).to include("onebox")
    expect(PrettyText.cook("> http://a.com")).not_to include("onebox")
    expect(PrettyText.cook("a\nhttp://a.com a")).not_to include("onebox")
    expect(PrettyText.cook("a\nhttp://a.com\na")).to include("onebox")
    expect(PrettyText.cook("http://a.com")).to include("onebox")
    expect(PrettyText.cook("http://a.com ")).to include("onebox")
    expect(PrettyText.cook("http://a.com a")).not_to include("onebox")
    expect(PrettyText.cook("- http://a.com")).not_to include("onebox")
    expect(PrettyText.cook("<http://a.com>")).not_to include("onebox")
    expect(PrettyText.cook(" http://a.com")).not_to include("onebox")
    expect(PrettyText.cook("a\n http://a.com")).not_to include("onebox")
    expect(PrettyText.cook("sam@sam.com")).not_to include("onebox")
    expect(PrettyText.cook("<img src='a'>\nhttp://a.com")).to include("onebox")
  end

  it "can handle bbcode" do
    expect(PrettyText.cook("a[b]b[/b]c")).to eq('<p>a<span class="bbcode-b">b</span>c</p>')
    expect(PrettyText.cook("a[i]b[/i]c")).to eq('<p>a<span class="bbcode-i">b</span>c</p>')
  end

  it "supports empty inline BBCode" do
    expect(PrettyText.cook("a[b][/b]c")).to eq('<p>a<span class="bbcode-b"></span>c</p>')
  end

  it "can handle bbcode after a newline" do
    # this is not 100% ideal cause we get an extra p here, but this is pretty rare
    expect(PrettyText.cook("a\n[code]code[/code]")).to eq(
      "<p>a</p>\n<pre><code class=\"lang-auto\">code</code></pre>",
    )

    # this is fine
    expect(PrettyText.cook("a\na[code]code[/code]")).to eq("<p>a<br>\na<code>code</code></p>")
  end

  it "can onebox local topics" do
    op = post
    reply = Fabricate(:post, topic_id: op.topic_id)

    url = Discourse.base_url + reply.url
    quote = create_post(topic_id: op.topic.id, raw: "This is a sample reply with a quote\n\n#{url}")
    quote.reload

    expect(quote.cooked).not_to include("[quote")
  end

  it "supports tables" do
    markdown = <<~MD
      | Tables        | Are           | Cool  |
      | ------------- |:-------------:| -----:|
      | col 3 is      | right-aligned | $1600 |
    MD

    expected = <<~HTML
      <div class="md-table">
      <table>
      <thead>
      <tr>
      <th>Tables</th>
      <th style="text-align:center">Are</th>
      <th style="text-align:right">Cool</th>
      </tr>
      </thead>
      <tbody>
      <tr>
      <td>col 3 is</td>
      <td style="text-align:center">right-aligned</td>
      <td style="text-align:right">$1600</td>
      </tr>
      </tbody>
      </table>
      </div>
    HTML

    expect(PrettyText.cook(markdown)).to eq(expected.strip)
  end

  it "supports img bbcode" do
    cooked = PrettyText.cook "[img]http://www.image/test.png[/img]"
    html = "<p><img src=\"http://www.image/test.png\" alt=\"\" role=\"presentation\"></p>"
    expect(cooked).to eq(html)
  end

  it "supports img bbcode entities in attributes" do
    actual = PrettyText.cook "[img]http://aaa.com/?a=1&b=<script>alert(1);</script>[/img]"
    expected =
      '<p><img src="http://aaa.com/?a=1&b=&lt;script&gt;alert(1);&lt;/script&gt;" alt="" role="presentation"></p>'
    expect(expected).to be_same_dom(actual)
  end

  it "does not use a close tag outside the enclosing link label" do
    cooked = PrettyText.cook("[a [img]x b](http://example.com) [/img] c")
    html = '<p><a href="http://example.com" rel="noopener nofollow ugc">a [img]x b</a> [/img] c</p>'
    expect(cooked).to eq(html)
  end

  it "supports email bbcode" do
    cooked = PrettyText.cook "[email]sam@sam.com[/email]"
    html = '<p><a href="mailto:sam@sam.com" data-bbcode="true">sam@sam.com</a></p>'
    expect(cooked).to eq(html)
  end

  it "supports url bbcode" do
    cooked = PrettyText.cook "[url]http://sam.com[/url]"
    html =
      '<p><a href="http://sam.com" data-bbcode="true" rel="noopener nofollow ugc">http://sam.com</a></p>'
    expect(cooked).to eq(html)
  end

  it "supports nesting tags in url" do
    cooked = PrettyText.cook("[url=http://sam.com][b]I am sam[/b][/url]")
    html =
      '<p><a href="http://sam.com" data-bbcode="true" rel="noopener nofollow ugc"><span class="bbcode-b">I am sam</span></a></p>'
    expect(cooked).to eq(html)
  end

  it "supports query params in bbcode url" do
    cooked =
      PrettyText.cook(
        "[url=https://www.amazon.com/Camcorder-Hausbell-302S-Control-Infrared/dp/B01KLOA1PI/?tag=discourse]BBcode link[/url]",
      )
    html =
      '<p><a href="https://www.amazon.com/Camcorder-Hausbell-302S-Control-Infrared/dp/B01KLOA1PI/?tag=discourse" data-bbcode="true" rel="noopener nofollow ugc">BBcode link</a></p>'
    expect(cooked).to eq(html)
  end

  it "supports inline code bbcode" do
    cooked = PrettyText.cook "Testing [code]codified **stuff** and `more` stuff[/code]"
    html = "<p>Testing <code>codified **stuff** and `more` stuff</code></p>"
    expect(cooked).to eq(html)
  end

  it "supports block code bbcode" do
    cooked = PrettyText.cook "[code]\ncodified\n\n\n  **stuff** and `more` stuff\n[/code]"
    html = "<pre><code class=\"lang-auto\">codified\n\n\n  **stuff** and `more` stuff</code></pre>"
    expect(cooked).to eq(html)
  end

  it "support special handling for space in urls" do
    cooked = PrettyText.cook "http://testing.com?a%20b"
    html =
      '<p><a href="http://testing.com?a%20b" class="onebox" target="_blank" rel="noopener nofollow ugc">http://testing.com?a%20b</a></p>'
    expect(cooked).to eq(html)
  end

  it "supports onebox for decoded urls" do
    cooked = PrettyText.cook "http://testing.com?a%50b"
    html =
      '<p><a href="http://testing.com?a%50b" class="onebox" target="_blank" rel="noopener nofollow ugc">http://testing.com?aPb</a></p>'
    expect(cooked).to eq(html)
  end

  it "removes unsupported HTML tags" do
    expect(PrettyText.cook("<test>alert(42)</test>")).to eq "<p>alert(42)</p>"
  end

  it "sanitizes html without cooking markdown" do
    sanitized =
      PrettyText.sanitize(
        '<a href="https://example.com" target="_blank" rel="noopener" onclick="alert(1)">learn more</a><a href="javascript:alert(1)">bad</a><script>alert(1)</script>',
      )

    expect(sanitized).to eq(
      '<a href="https://example.com" target="_blank">learn more</a><a>bad</a>',
    )
  end

  it "does not onebox magically linked urls" do
    expect(PrettyText.cook("[url]site.com[/url]")).not_to include("onebox")
  end

  it "sanitizes the html" do
    expect(PrettyText.cook("<p class='hi'>hi</p>")).to eq "<p>hi</p>"
  end

  it "strips SCRIPT" do
    expect(PrettyText.cook("<script>alert(42)</script>")).to eq ""
    expect(PrettyText.cook("<div><script>alert(42)</script></div>")).to eq "<div></div>"

    expect(PrettyText.cleanup("<script>alert(42)</script>")).to eq ""
    expect(PrettyText.cleanup("<div><script>alert(42)</script></div>")).to eq "<div></div>"
  end

  it "strips script regardless of sanitize" do
    expect(
      PrettyText.cook("<div><script>alert(42)</script></div>", sanitize: false),
    ).to eq "<div></div>"
  end

  it "allows sanitize bypass" do
    expect(
      PrettyText.cook("<test>alert(42)</test>", sanitize: false),
    ).to eq "<p><test>alert(42)</test></p>"
  end

  # custom rule used to specify image dimensions via alt tags
  describe "image dimensions" do
    it "allows title plus dimensions" do
      cooked = PrettyText.cook <<~MD
        ![title with | title|220x100](http://png.com/my.png)
        ![](http://png.com/my.png)
        ![|220x100](http://png.com/my.png)
        ![stuff](http://png.com/my.png)
        ![|220x100,50%](http://png.com/my.png "some title")
      MD

      html = <<~HTML
        <p><img src="http://png.com/my.png" alt="title with | title" width="220" height="100"><br>
        <img src="http://png.com/my.png" alt="" role="presentation"><br>
        <img src="http://png.com/my.png" alt="" width="220" height="100" role="presentation"><br>
        <img src="http://png.com/my.png" alt="stuff"><br>
        <img src="http://png.com/my.png" alt="" title="some title" width="110" height="50" role="presentation"></p>
      HTML

      expect(cooked).to eq(html.strip)
    end

    it "does not backtrack catastrophically on long numeric suffixes" do
      suffix = "#{"1" * 1000}x#{"1" * 1000},"

      # Warm up the JS context so the measurement only covers cooking.
      PrettyText.cook("warmup")

      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      cooked = PrettyText.cook("![a|#{suffix}](http://png.com/my.png)")
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

      expect(cooked).to include(%{alt="a|#{suffix}"})
      expect(elapsed).to be < 2, "cooking took #{elapsed.round(2)}s"
    end

    it "ignores whitespace and allows scaling by percent, width, height" do
      cooked = PrettyText.cook <<~MD
        ![|220x100, 50%](http://png.com/my.png)
        ![|220x100 , 50%](http://png.com/my.png)
        ![|220x100 ,50%](http://png.com/my.png)
        ![|220x100,150x](http://png.com/my.png)
        ![|220x100, x50](http://png.com/my.png)
      MD

      html = <<~HTML
        <p><img src="http://png.com/my.png" alt="" width="110" height="50" role="presentation"><br>
        <img src="http://png.com/my.png" alt="" width="110" height="50" role="presentation"><br>
        <img src="http://png.com/my.png" alt="" width="110" height="50" role="presentation"><br>
        <img src="http://png.com/my.png" alt="" width="150" height="68" role="presentation"><br>
        <img src="http://png.com/my.png" alt="" width="110" height="50" role="presentation"></p>
      HTML

      expect(cooked).to eq(html.strip)
    end
  end

  describe "upload:// links" do
    it "treats the label as literal so formatting characters are preserved" do
      cooked = PrettyText.cook <<~MD
        ![_test_file_|100x100](upload://abc.jpg)
        [_test_file_.txt|attachment](upload://abc.txt)
      MD

      expect(cooked).to include('alt="_test_file_"')
      expect(cooked).to include('class="attachment"')
      expect(cooked).to include(">_test_file_.txt<")
      expect(cooked).not_to include("<em>")
    end

    it "unescapes backslash escapes left over from legacy posts" do
      cooked = PrettyText.cook("![20260421\\_140231|100x100](upload://abc.jpg)")

      expect(cooked).to include('alt="20260421_140231"')
    end

    it "leaves non-upload links alone" do
      cooked = PrettyText.cook("[_foo_](http://example.com)")

      expect(cooked).to include("<em>foo</em>")
    end

    it "keeps plain URLs in the label intact when they would otherwise linkify" do
      cooked = PrettyText.cook("![foo https://example.com bar|100x100](upload://abc.jpg)")

      expect(cooked).to include('alt="foo https://example.com bar"')
    end

    it "keeps hashtags and mentions in the label literal" do
      cooked = PrettyText.cook("[#cat @sam|attachment](upload://abc.txt)")

      expect(cooked).to include(">#cat @sam<")
      expect(cooked).not_to include("hashtag")
      expect(cooked).not_to include("mention")
    end

    it "treats reference-style upload labels as literal too" do
      cooked = PrettyText.cook("[_foo_][1]\n\n[1]: upload://abc.jpg")

      expect(cooked).to include(">_foo_<")
      expect(cooked).not_to include("<em>")
    end

    it "still renders inline formatting in non-upload attachment labels" do
      cooked = PrettyText.cook("[**bold**|attachment](https://example.com/file.pdf)")

      expect(cooked).to include('class="attachment"')
      expect(cooked).to include("<strong>bold</strong>")
    end
  end

  describe "upload decoding" do
    it "can decode upload:// for default setup" do
      set_cdn_url("https://cdn.com")

      upload = Fabricate(:upload)

      raw = <<~RAW
      ![upload](#{upload.short_url})

      ![upload](#{upload.short_url} "some title to test")

      - ![upload](#{upload.short_url})

      - test
          - ![upload](#{upload.short_url})

      ![upload](#{upload.short_url.gsub(".png", "")})

      Inline img <img src="#{upload.short_url}">

      <div>
        Block img <img src="#{upload.short_url}">
      </div>

      [some attachment](#{upload.short_url})

      [some attachment|attachment](#{upload.short_url})

      [some attachment|random](#{upload.short_url})
      RAW

      cdn_url = Discourse.store.cdn_url(upload.url)

      cooked = <<~HTML
        <p><img src="#{cdn_url}" alt="upload" data-base62-sha1="#{upload.base62_sha1}"></p>
        <p><img src="#{cdn_url}" alt="upload" title="some title to test" data-base62-sha1="#{upload.base62_sha1}"></p>
        <ul>
        <li>
        <p><img src="#{cdn_url}" alt="upload" data-base62-sha1="#{upload.base62_sha1}"></p>
        </li>
        <li>
        <p>test</p>
        <ul>
        <li><img src="#{cdn_url}" alt="upload" data-base62-sha1="#{upload.base62_sha1}"></li>
        </ul>
        </li>
        </ul>
        <p><img src="#{cdn_url}" alt="upload" data-base62-sha1="#{upload.base62_sha1}"></p>
        <p>Inline img <img src="#{cdn_url}" data-base62-sha1="#{upload.base62_sha1}"></p>
        <div>
          Block img <img src="#{cdn_url}" data-base62-sha1="#{upload.base62_sha1}">
        </div>
        <p><a href="#{upload.short_path}">some attachment</a></p>
        <p><a class="attachment" href="#{upload.short_path}">some attachment</a></p>
        <p><a href="#{upload.short_path}">some attachment|random</a></p>
      HTML

      expect(PrettyText.cook(raw)).to eq(cooked.strip)
    end

    it "handles attachment filenames with markdown characters" do
      SiteSetting.authorized_extensions = "txt"

      {
        "_test_file_.txt" => "<em>",
        "*test*.txt" => "<em>",
        "**bold**.txt" => "<strong>",
        "~~strike~~.txt" => "<s>",
        "`code`.txt" => "<code>",
      }.each do |filename, bad_tag|
        upload = Fabricate(:upload, original_filename: filename, extension: "txt")
        markdown = UploadMarkdown.new(upload).to_markdown
        cooked = PrettyText.cook(markdown)

        expect(cooked).to include('class="attachment"'),
        "expected attachment class for filename: #{filename}\nmarkdown: #{markdown}\ncooked: #{cooked}"
        expect(cooked).not_to include(bad_tag),
        "unexpected #{bad_tag} for filename: #{filename}\nmarkdown: #{markdown}\ncooked: #{cooked}"
      end
    end

    it "can place a blank image if we can not find the upload" do
      raw = <<~MD
      ![upload](upload://abcABC.png)

      [some attachment|attachment](upload://abcdefg.png)
      MD

      cooked = <<~HTML
      <p><img src="/images/transparent.png" alt="upload" data-orig-src="upload://abcABC.png"></p>
      <p><a class="attachment" href="/404" data-orig-href="upload://abcdefg.png">some attachment</a></p>
      HTML

      expect(PrettyText.cook(raw)).to eq(cooked.strip)
    end

    it "inserts the upload src literally and does not treat it as a replacement pattern" do
      filler = "Z" * 100
      payload = "$'" * 100
      raw = <<~HTML
      <div>
      <img src="upload://#{payload}.png">
      #{filler}
      </div>
      HTML

      cooked = PrettyText.cook(raw)

      expect(cooked.scan("Z").length).to eq(filler.length)
      expect(cooked).to include(%{data-orig-src="upload://#{payload}.png"})
    end
  end

  it "can properly allowlist iframes" do
    SiteSetting.allowed_iframes = "https://bob.com/a|http://silly.com/?EMBED="
    raw = <<~HTML
      <iframe src='https://www.google.com/maps/Embed?testing'></iframe>
      <iframe src='https://bob.com/a?testing'></iframe>
      <iframe src='HTTP://SILLY.COM/?EMBED=111'></iframe>
    HTML

    # we require explicit HTTPS here
    html = <<~HTML
      <iframe src="https://bob.com/a?testing"></iframe>
      <iframe src="HTTP://SILLY.COM/?EMBED=111"></iframe>
    HTML

    cooked = PrettyText.cook(raw).strip

    expect(cooked).to eq(html.strip)
  end

  it "can skip relative paths in allowlist iframes" do
    SiteSetting.allowed_iframes = "https://bob.com/abc/def"
    raw = <<~HTML
      <iframe src='https://bob.com/abc/def'></iframe>
      <iframe src='https://bob.com/abc/def/../ghi'></iframe>
      <iframe src='https://bob.com/abc/def/ghi/../../jkl'></iframe>
      <iframe src='https://bob.com/abc/def\\..\\ghi'></iframe>
    HTML

    html = <<~HTML
      <iframe src="https://bob.com/abc/def"></iframe>
    HTML

    expect(PrettyText.cook(raw).strip).to eq(html.strip)
  end

  it "can skip URL-encoded relative paths in allowlist iframes" do
    SiteSetting.allowed_iframes = "https://bob.com/abc/def"
    raw = <<~HTML
      <iframe src='https://bob.com/abc/def'></iframe>
      <iframe src='https://bob.com/abc/def/%2e%2e/ghi'></iframe>
      <iframe src='https://bob.com/abc/def/%2E%2E/ghi'></iframe>
    HTML

    html = <<~HTML
      <iframe src="https://bob.com/abc/def"></iframe>
    HTML

    expect(PrettyText.cook(raw).strip).to eq(html.strip)
  end

  it "skips allowlist iframes with a src the browser decodes or strips" do
    SiteSetting.allowed_iframes = "https://*.example.com/|https://bob.com/abc/def"
    raw = <<~HTML
      <iframe src='https://bob.com/abc/def?a=1&amp;b=2'></iframe>
      <iframe src='https://evil.com&sol;x.example.com/'></iframe>
      <iframe src='https://bob.com/abc/def/&#46;&#46;&#47;ghi'></iframe>
      <iframe src='https://bob.com/abc/def/.&#46#;'></iframe>
      <iframe src='https://bob.com/abc/def/.\t./ghi'></iframe>
    HTML

    html = <<~HTML
      <iframe src="https://bob.com/abc/def?a=1&amp;b=2"></iframe>
    HTML

    expect(PrettyText.cook(raw).strip).to eq(html.strip)
  end

  it "You can disable linkify" do
    md = "www.cnn.com test.it http://test.com https://test.ab https://a"
    cooked = PrettyText.cook(md)

    html = <<~HTML
      <p><a href="http://www.cnn.com" rel="noopener nofollow ugc">www.cnn.com</a> test.it <a href="http://test.com" rel="noopener nofollow ugc">http://test.com</a> <a href="https://test.ab" rel="noopener nofollow ugc">https://test.ab</a> <a href="https://a" rel="noopener nofollow ugc">https://a</a></p>
    HTML

    expect(cooked).to eq(html.strip)

    # notice how cnn.com is no longer linked but it is
    SiteSetting.markdown_linkify_tlds = "not_com|it"

    cooked = PrettyText.cook(md)
    html = <<~HTML
    <p>www.cnn.com <a href="http://test.it" rel="noopener nofollow ugc">test.it</a> <a href="http://test.com" rel="noopener nofollow ugc">http://test.com</a> <a href="https://test.ab" rel="noopener nofollow ugc">https://test.ab</a> <a href="https://a" rel="noopener nofollow ugc">https://a</a></p>
    HTML

    expect(cooked).to eq(html.strip)

    # no tlds anymore
    SiteSetting.markdown_linkify_tlds = ""

    cooked = PrettyText.cook(md)
    html = <<~HTML
      <p>www.cnn.com test.it <a href="http://test.com" rel="noopener nofollow ugc">http://test.com</a> <a href="https://test.ab" rel="noopener nofollow ugc">https://test.ab</a> <a href="https://a" rel="noopener nofollow ugc">https://a</a></p>
    HTML

    expect(cooked).to eq(html.strip)

    # lastly ... what about no linkify
    SiteSetting.enable_markdown_linkify = false

    cooked = PrettyText.cook(md)

    html = <<~HTML
      <p>www.cnn.com test.it http://test.com https://test.ab https://a</p>
    HTML
  end

  it "has a proper data whitelist on div" do
    cooked = PrettyText.cook("<div data-theme-a='a'>test</div>")
    expect(cooked).to include("data-theme-a")
  end

  it "allowlists lang attribute" do
    cooked =
      PrettyText.cook(
        "<p lang='fr'>tester</p><div lang='fr'>tester</div><span lang='fr'>tester</span>",
      )
    expect(cooked).to eq(
      "<p lang=\"fr\">tester</p><div lang=\"fr\">tester</div><span lang=\"fr\">tester</span>",
    )
  end

  it "allowlists ruby tags" do
    # read all about ruby chars at: https://en.wikipedia.org/wiki/Ruby_character
    # basically it is super hard to remember every single rare letter when there are
    # so many, so ruby tags provide a hint.
    #
    html = <<~MD.strip
      <ruby lang="je">
        <rb lang="je">X</rb>
        漢 <rp>(</rp><rt lang="je"> ㄏㄢˋ </rt><rp>)</rp>
      </ruby>
    MD

    cooked = PrettyText.cook html

    expect(cooked).to eq(html)
  end

  describe "d-wrap" do
    it "wraps the [wrap] tag inline" do
      cooked = PrettyText.cook("[wrap=toc]taco[/wrap]")

      html = <<~HTML
        <div class="d-wrap" data-wrap="toc">
        <p>taco</p>
        </div>
      HTML

      expect(cooked).to eq(html.strip)

      cooked = PrettyText.cook("Hello [wrap=toc id=1]taco[/wrap] world")

      html = <<~HTML
        <p>Hello <span class="d-wrap" data-id="1" data-wrap="toc">taco</span> world</p>
      HTML

      expect(cooked).to eq(html.strip)
    end

    it "wraps the [wrap] tag in block" do
      # can interfere with parsing
      SiteSetting.enable_markdown_typographer = true

      md = <<~MD
        [wrap=toc id=“a” aa='b"' bb="f'"]
        taco1
        [/wrap]
      MD

      cooked = PrettyText.cook(md)

      html = <<~HTML
        <div class="d-wrap" data-aa="b&amp;quot;" data-bb="f'" data-id="a" data-wrap="toc">
        <p>taco1</p>
        </div>
      HTML

      expect(cooked).to eq(html.strip)
    end

    it "wraps the [wrap] tag without content" do
      md = <<~MD
        [wrap=toc]
        [/wrap]
      MD

      cooked = PrettyText.cook(md)

      html = <<~HTML
        <div class="d-wrap" data-wrap="toc"></div>
      HTML

      expect(cooked).to eq(html.strip)
    end

    it "adds attributes as data-attributes" do
      cooked = PrettyText.cook("[wrap=toc name=\"single quote's\" id='1\"2']taco[/wrap]")

      html = <<~HTML
        <div class="d-wrap" data-id="1&amp;quot;2" data-name="single quote's" data-wrap="toc">
        <p>taco</p>
        </div>
      HTML

      expect(cooked).to eq(html.strip)
    end

    it "prevents xss" do
      cooked = PrettyText.cook('[wrap=toc foo="<script>console.log(1)</script>"]taco[/wrap]')

      html = <<~HTML
        <div class="d-wrap" data-foo="&amp;lt;script&amp;gt;console.log(1)&amp;lt;/script&amp;gt;" data-wrap="toc">
        <p>taco</p>
        </div>
      HTML

      expect(cooked).to eq(html.strip)
    end

    it "allows a limited set of attributes chars" do
      cooked = PrettyText.cook('[wrap=toc fo@"èk-"!io=bar]taco[/wrap]')

      html = <<~HTML
        <p>[wrap=toc fo@"èk-"!io=bar]taco[/wrap]</p>
      HTML

      expect(cooked).to eq(html.strip)
    end
  end

  it "adds anchor links to headings" do
    cooked = PrettyText.cook("# Hello world")

    html = <<~HTML
      <h1>
      <a name="hello-world-1" class="anchor" href="#hello-world-1" aria-label="Heading link"></a>
      Hello world
      </h1>
    HTML

    expect(cooked).to match_html(html)
  end

  describe "customizing markdown-it rules" do
    it "customizes the markdown-it rules correctly" do
      cooked = PrettyText.cook("This is some text **bold**", markdown_it_rules: [])

      expect(cooked).to eq("<p>This is some text **bold**</p>")

      cooked = PrettyText.cook("This is some text **bold**", markdown_it_rules: ["emphasis"])

      expect(cooked).to eq("<p>This is some text <strong>bold</strong></p>")
    end
  end

  describe "enabling/disabling features" do
    it "allows features to be overridden" do
      cooked = PrettyText.cook(":grin: @mention", features_override: [])

      expect(cooked).to eq("<p>:grin: @mention</p>")

      cooked = PrettyText.cook(":grin: @mention", features_override: ["emoji"])

      expect(cooked).to eq(
        "<p><img src=\"/images/emoji/twitter/grin.png?v=#{Emoji::EMOJI_VERSION}\" title=\":grin:\" class=\"emoji\" alt=\":grin:\" loading=\"lazy\" width=\"20\" height=\"20\"> @mention</p>",
      )

      cooked = PrettyText.cook(":grin: @mention", features_override: %w[mentions text-post-process])

      expect(cooked).to eq("<p>:grin: <span class=\"mention\">@mention</span></p>")
    end
  end

  it "does not amend HTML when scrubbing" do
    md = <<~MD
      <s>\n\nhello\n\n</s>
    MD

    html = <<~HTML
      <s>\n<p>hello</p>\n</s>
    HTML

    cooked = PrettyText.cook(md)

    expect(cooked.strip).to eq(html.strip)
  end

  it "handles deprecations correctly" do
    Rails
      .logger
      .expects(:warn)
      .once
      .with("[PrettyText] DEPRECATION NOTICE: Some deprecation message")

    PrettyText.v8.eval <<~JS
      require("discourse/lib/deprecated").default("Some deprecation message");
    JS
  end

  describe "video thumbnails" do
    before do
      SiteSetting.authorized_extensions = "mp4|png"
      @video_upload = Fabricate(:upload, original_filename: "video.mp4", extension: "mp4")
    end

    after { Upload.where(original_filename: ["404.png", "#{@video_upload.sha1}.png"]).destroy_all }

    it "does not link to a thumbnail image if the video source is missing" do
      Fabricate(:upload, original_filename: "404.png", extension: "png")

      html = <<~HTML
          <p></p><div class="video-placeholder-container" data-video-src="/404"></div><p></p>
        HTML
      doc = Nokogiri::HTML5.fragment(html)
      described_class.add_video_placeholder_image(doc)

      expect(doc.to_html).to eq(html)
    end

    it "does not link thumbnails from SQL LIKE wildcards" do
      private_thumbnail = Fabricate(:upload, original_filename: "private-thumbnail.png")
      html = <<~HTML
        <p></p><div class="video-placeholder-container" data-video-src="/uploads/%"></div><p></p>
      HTML
      doc = Nokogiri::HTML5.fragment(html)

      described_class.add_video_placeholder_image(doc)

      expect(doc.to_html).not_to include(private_thumbnail.url)
    end

    it "links to a thumbnail image if the video source is valid" do
      thumbnail =
        Fabricate(:upload, original_filename: "#{@video_upload.sha1}.png", extension: "png")

      html = <<~HTML
        <p></p><div class="video-placeholder-container" data-video-src="#{@video_upload.url}"></div><p></p>
      HTML
      doc = Nokogiri::HTML5.fragment(html)
      described_class.add_video_placeholder_image(doc)

      video_base62_sha1 = "#{Upload.base62_sha1(@video_upload.sha1)}.#{@video_upload.extension}"

      html_with_thumbnail = <<~HTML
        <p></p><div class="video-placeholder-container" data-video-src="#{@video_upload.url}" data-thumbnail-src="http://test.localhost#{thumbnail.url}" data-video-base62-sha1="#{video_base62_sha1}"></div><p></p>
      HTML

      expect(doc.to_html).to eq(html_with_thumbnail)
    end
  end

  describe "bbcode blocks nested inside other container blocks" do
    it "still finds the closing tag of a bbcode block inside a block quote" do
      md = <<~MD
        [b]hi[/b]
        [quote]
        x
        [/quote]

        > [quote]
        > y
        > [/quote]
      MD

      expect(PrettyText.cook(md)).to include(<<~HTML.chomp)
        <blockquote>
        <aside class="quote no-group">
        <blockquote>
        <p>y</p>
        </blockquote>
        </aside>
        </blockquote>
      HTML
    end

    it "still finds the closing tag of a bbcode block in a list item" do
      md = <<~MD
        - [quote]
          y
          [/quote]
        - [quote]
          z
          [/quote]
      MD

      expect(PrettyText.cook(md)).to include(<<~HTML.chomp)
        <li>
        <aside class="quote no-group">
        <blockquote>
        <p>y</p>
        </blockquote>
        </aside>
        </li>
        <li>
        <aside class="quote no-group">
        <blockquote>
        <p>z</p>
        </blockquote>
        </aside>
        </li>
      HTML
    end
  end

  describe "cooking unclosed bbcode tags" do
    def cook_duration(raw)
      PrettyText.cook("warm up the v8 context") # exclude one-off engine init
      start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      PrettyText.cook(raw)
      Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
    end

    it "cooks many unclosed block bbcode tags in roughly linear time" do
      raw = (["[quote]"] * 3000).join("\n")
      expect(cook_duration(raw)).to be < 2
    end

    it "cooks many unclosed replace-style inline bbcode tags in roughly linear time" do
      raw = "[img]" * 8000 + "[/İ" * 8000
      expect(cook_duration(raw)).to be < 2
    end

    it "cooks whitespace-heavy unclosed quote and details tags quickly" do
      %w[quote details].each do |tag|
        raw = "[#{tag}=#{" " * 31_000} no closing bracket"

        expect(cook_duration(raw)).to be < 2
      end
    end

    it "cooks a long line starting with a block bbcode tag in roughly linear time" do
      raw = "[excerpt]" + ("[x=" * 6_000) + (" a" * 6_000) + "]"
      expect(cook_duration(raw)).to be < 2
    end
  end

  describe "cooking adversarial inputs in roughly linear time" do
    after { Discourse.redis.flushdb }

    def cook_duration(raw)
      PrettyText.cook("warm up the v8 context")
      start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      PrettyText.cook(raw)
      Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
    end

    it "cooks a token-dense paragraph with watched words and emoji in roughly linear time" do
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "fun",
        replacement: "times",
      )

      absent_raw = "a\n" * 16_000
      expect(cook_duration(absent_raw)).to be < 2

      present_raw = ("fun\n" * 8_000) + (":smile:\n" * 500)
      expect(cook_duration(present_raw)).to be < 2

      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:link],
        word: "smile",
        replacement: "https://example.com/",
      )
      expect(cook_duration(":smile: " * 2_000)).to be < 2
    end

    it "cooks repeated consuming and contextual replacements alongside dense censored matches in roughly linear time" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "x")

      median_cook = ->(raw) do
        cooked = nil
        times = 3.times.map { Benchmark.realtime { cooked = PrettyText.cook(raw) } }.sort
        [times[1], cooked]
      end

      [
        { word: "!", replacement: "?", expected_q: 15_900, expected_bang: 0 },
        { word: '(?<![!])!(?:\W+done)?', replacement: "?", expected_q: 15_900, expected_bang: 0 },
        {
          word: '(?<![!])!(?:\W+done)?',
          replacement: ":star:",
          expected_star_tokens: 15_901,
          expected_bang: 0,
        },
      ].each do |spec_case|
        WatchedWord.where(action: WatchedWord.actions[:replace]).destroy_all
        Fabricate(
          :watched_word,
          action: WatchedWord.actions[:replace],
          word: spec_case[:word],
          replacement: spec_case[:replacement],
        )

        PrettyText.cook("warm up the v8 context")
        small_raw = "#{"!x" * 4_000} :heart:"
        large_raw = "#{"!x" * 15_900} :heart:"

        small_elapsed, = median_cook.call(small_raw)
        large_elapsed, large_cooked = median_cook.call(large_raw)

        expect(large_cooked).to include('title=":heart:"')
        expect(large_cooked.count(WordWatcher::REPLACEMENT_LETTER)).to eq(15_900)
        expect(large_cooked.count("!")).to eq(spec_case[:expected_bang])
        if spec_case[:expected_q]
          text_before_img = large_cooked.split("<img ", 2).first
          expect(text_before_img.count("?")).to eq(spec_case[:expected_q])
        else
          expect(large_cooked.scan(":star:").size).to eq(spec_case[:expected_star_tokens])
        end
        expect(large_elapsed).to be < 1
        expect(large_elapsed).to be < (small_elapsed * 7 + 0.05)
      end
    end

    it "cooks repeated censored-overlapping replacement candidates in roughly linear time" do
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "red go")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "go go",
        replacement: "blue",
      )

      PrettyText.cook("warm up the v8 context")
      small_raw = "#{"red go go go " * 1_000}:heart:"
      large_raw = "#{"red go go go " * 4_000}:heart:"

      small_elapsed = 3.times.map { Benchmark.realtime { PrettyText.cook(small_raw) } }.sort[1]
      large_cooked = nil
      large_elapsed =
        3.times.map { Benchmark.realtime { large_cooked = PrettyText.cook(large_raw) } }.sort[1]

      expect(large_cooked.scan("blue").size).to eq(4_000)
      expect(large_cooked.count(WordWatcher::REPLACEMENT_LETTER)).to eq(24_000)
      expect(large_cooked).to include('title=":heart:"')
      expect(large_elapsed).to be < 1
      expect(large_elapsed).to be < (small_elapsed * 7 + 0.05)
    end

    it "skips greedy regexp spans across many censored ranges in roughly linear time" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "x")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "(?:a x )*a z",
        replacement: "REPL",
      )

      PrettyText.cook("warm up the v8 context")
      small_raw = "#{"a x " * 2_000}a z :heart:"
      large_raw = "#{"a x " * 8_000}a z :heart:"

      small_elapsed = 3.times.map { Benchmark.realtime { PrettyText.cook(small_raw) } }.sort[1]
      large_cooked = nil
      large_elapsed =
        3.times.map { Benchmark.realtime { large_cooked = PrettyText.cook(large_raw) } }.sort[1]

      expect(large_cooked).to include(" REPL <img ")
      expect(large_cooked.count(WordWatcher::REPLACEMENT_LETTER)).to eq(8_000)
      expect(large_cooked).to include('title=":heart:"')
      expect(large_elapsed).to be < 1
      expect(large_elapsed).to be < (small_elapsed * 7 + 0.05)
    end

    it "cooks repeated independent short censored overlaps in roughly linear time" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "x")

      small_raw = "#{"a x " * 2_000}:smile:"
      large_raw = "#{"a x " * 8_000}:smile:"

      [
        { pattern: "a x", expected_b: 0 },
        { pattern: "a x|a", expected_b: 8_000 },
        { pattern: "a(?: x)?", expected_b: 8_000 },
        { pattern: "a x|a(?= x)", expected_b: 8_000 },
        { pattern: "a x|a(?= x{1})", expected_b: 8_000 },
        { pattern: "a x|a(?= x+)", expected_b: 8_000 },
        { pattern: "(?:a x|a(?= x+))", expected_b: 8_000 },
        { pattern: "a(?: x)?(?= +)", expected_b: 8_000 },
        { pattern: "a(?: x)?(?= |$)", expected_b: 8_000 },
        { pattern: 'a(?: x)?(?= +\S)', expected_b: 8_000 },
        { pattern: 'a(?: x)?(?= +\S)|q', expected_b: 8_000 },
        { pattern: '(?<!y)a(?: x)?(?= +\S)', expected_b: 8_000 },
        { pattern: '(?<!y)a(?: x)?(?= +\S)|q', expected_b: 8_000 },
        { pattern: '(?<!\x79)a(?: x)?(?= +\S)', expected_b: 8_000 },
        { pattern: '(?<!\u0079)a(?: x)?(?= +\S)', expected_b: 8_000 },
        { pattern: "a x|a|z$", expected_b: 8_000 },
      ].each do |entry|
        WatchedWord.where(action: WatchedWord.actions[:replace]).destroy_all
        Fabricate(
          :watched_word,
          action: WatchedWord.actions[:replace],
          word: entry[:pattern],
          replacement: "b",
          case_sensitive: true,
        )
        PrettyText.cook("warm up the v8 context")

        small_elapsed = 3.times.map { Benchmark.realtime { PrettyText.cook(small_raw) } }.sort[1]
        large_cooked = nil
        large_elapsed =
          3.times.map { Benchmark.realtime { large_cooked = PrettyText.cook(large_raw) } }.sort[1]

        expect(large_cooked.count(WordWatcher::REPLACEMENT_LETTER)).to eq(8_000)
        expect(large_cooked.scan(/\bb\b/).size).to eq(entry[:expected_b])
        expect(large_cooked).to include('title=":smile:"')
        expect(large_elapsed).to be < 1, "#{entry[:pattern]} exceeded 1s (#{large_elapsed})"
        expect(large_elapsed).to be < (small_elapsed * 7 + 0.05),
        "#{entry[:pattern]} scaled superlinearly (#{small_elapsed}s -> #{large_elapsed}s)"
      end
    end

    it "cooks greedy regexp spans with word boundaries across many censored ranges in roughly linear time" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "x")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: 'a.*z\b|a',
        replacement: "b",
        case_sensitive: true,
      )

      PrettyText.cook("warm up the v8 context")
      small_raw = "#{"aaaax" * 2_400}z :smile:"
      large_raw = "#{"aaaax" * 9_600}z :smile:"

      small_elapsed = 3.times.map { Benchmark.realtime { PrettyText.cook(small_raw) } }.sort[1]
      large_cooked = nil
      large_elapsed =
        3.times.map { Benchmark.realtime { large_cooked = PrettyText.cook(large_raw) } }.sort[1]

      expect(large_cooked.count(WordWatcher::REPLACEMENT_LETTER)).to eq(9_600)
      expect(large_cooked.count("b")).to eq(38_400)
      expect(large_cooked).to include('title=":smile:"')
      expect(large_elapsed).to be < 1
      expect(large_elapsed).to be < (small_elapsed * 7 + 0.05)

      WatchedWord.destroy_all
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "red|green")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: 'red .* green|go\b',
        replacement: "OK",
        case_sensitive: true,
      )
      PrettyText.cook("warm up the v8 context")

      small_red = "#{"red go " * 2_000}green :heart:"
      large_red = "#{"red go " * 8_000}green :heart:"
      small_red_elapsed = 3.times.map { Benchmark.realtime { PrettyText.cook(small_red) } }.sort[1]
      large_red_cooked = nil
      large_red_elapsed =
        3.times.map { Benchmark.realtime { large_red_cooked = PrettyText.cook(large_red) } }.sort[1]

      expect(large_red_cooked.scan("OK").size).to eq(8_000)
      expect(large_red_cooked).to include('title=":heart:"')
      expect(large_red_elapsed).to be < 1
      expect(large_red_elapsed).to be < (small_red_elapsed * 7 + 0.05)

      WatchedWord.destroy_all
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "x")
      small_unused = "#{"aaaax" * 2_400}z :smile:"
      large_unused = "#{"aaaax" * 9_600}z :smile:"
      ['a.*z\b|a|q(?= +)', 'a.*z\b|a|q(?= +z)'].each do |pattern|
        WatchedWord.where(action: WatchedWord.actions[:replace]).destroy_all
        Fabricate(
          :watched_word,
          action: WatchedWord.actions[:replace],
          word: pattern,
          replacement: "b",
          case_sensitive: true,
        )
        PrettyText.cook("warm up the v8 context")

        small_unused_elapsed =
          3.times.map { Benchmark.realtime { PrettyText.cook(small_unused) } }.sort[1]
        large_unused_cooked = nil
        large_unused_elapsed =
          3
            .times
            .map { Benchmark.realtime { large_unused_cooked = PrettyText.cook(large_unused) } }
            .sort[
            1
          ]

        expect(large_unused_cooked.count("b")).to eq(38_400)
        expect(large_unused_elapsed).to be < 1
        expect(large_unused_elapsed).to be < (small_unused_elapsed * 7 + 0.05)
      end

      WatchedWord.destroy_all
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "red|green")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "red .* green|go(?= x+)",
        replacement: "OK",
        case_sensitive: true,
      )
      PrettyText.cook("warm up the v8 context")

      small_xplus = "#{"red go x " * 2_000}green :heart:"
      large_xplus = "#{"red go x " * 8_000}green :heart:"
      small_xplus_elapsed =
        3.times.map { Benchmark.realtime { PrettyText.cook(small_xplus) } }.sort[1]
      large_xplus_cooked = nil
      large_xplus_elapsed =
        3
          .times
          .map { Benchmark.realtime { large_xplus_cooked = PrettyText.cook(large_xplus) } }
          .sort[
          1
        ]

      expect(large_xplus_cooked.scan("OK").size).to eq(8_000)
      expect(large_xplus_elapsed).to be < 1
      expect(large_xplus_elapsed).to be < (small_xplus_elapsed * 7 + 0.05)

      WatchedWord.destroy_all
      Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "x")
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "^a.*x z|a|a.*b|q(?= +z)",
        replacement: "b",
        case_sensitive: true,
      )
      PrettyText.cook("warm up the v8 context")

      small_losing = "#{"a" * 8_000}b x z :smile:"
      large_losing = "#{"a" * 32_000}b x z :smile:"
      small_losing_elapsed =
        3.times.map { Benchmark.realtime { PrettyText.cook(small_losing) } }.sort[1]
      large_losing_cooked = nil
      large_losing_elapsed =
        3
          .times
          .map { Benchmark.realtime { large_losing_cooked = PrettyText.cook(large_losing) } }
          .sort[
          1
        ]

      expect(large_losing_cooked.count("b")).to eq(32_001)
      expect(large_losing_elapsed).to be < 1
      expect(large_losing_elapsed).to be < (small_losing_elapsed * 7 + 0.05)

      [
        {
          pattern: "^a.*x z|a|q(?= +z)|a.*b",
          small: "#{"a " * 5_900}b q z x z :smile:",
          large: "#{"a " * 23_600}b q z x z :smile:",
          expected_b: 23_602,
        },
        {
          pattern: "^a.*xz|a|a.*z(?= +end)",
          small: "#{"ax" * 5_900}z end :smile:",
          large: "#{"ax" * 23_600}z end :smile:",
          expected_b: 23_600,
        },
        {
          pattern: "^a.*xz|a|x.*z(?= +end)",
          small: "#{"ax" * 5_900}z end :smile:",
          large: "#{"ax" * 23_600}z end :smile:",
          expected_b: 23_600,
        },
        {
          pattern: "^a.*x z|a|x.*z(?= +end)",
          small: "#{"a x " * 3_000}z end :smile:",
          large: "#{"a x " * 12_000}z end :smile:",
          expected_b: 12_000,
        },
        {
          pattern: "^a.*x z|a| x.*z(?= +end)",
          small: "#{"a x " * 3_000}z end :smile:",
          large: "#{"a x " * 12_000}z end :smile:",
          expected_b: 12_000,
        },
        {
          pattern: "^a.*x z|a| x.*z(?= +end)",
          small: "#{"a  x " * 3_000}z end :smile:",
          large: "#{"a  x " * 12_000}z end :smile:",
          expected_b: 12_000,
        },
        {
          pattern: "^a.*x z|(?=a +c)a.*b|a",
          small: "#{"a " * 4_800}x z :smile:",
          large: "#{"a " * 19_200}x z :smile:",
          expected_b: 19_200,
        },
        {
          pattern: "^a.*x z|a| (?:x.*z)?(?= +end)",
          small: "#{"a x " * 3_000}z end :smile:",
          large: "#{"a x " * 12_000}z end :smile:",
          expected_b: 12_000,
        },
        {
          pattern: "^a.*x z|a|y.*z(?= +end)",
          small: "#{"a y z x " * 3_000}z end :smile:",
          large: "#{"a y z x " * 12_000}z end :smile:",
          expected_b: 12_000,
        },
        {
          pattern: "^a.*x z|a|(?<foo$bar>y.*z(?= +end))",
          small: "#{"a y z x " * 3_000}z end :smile:",
          large: "#{"a y z x " * 12_000}z end :smile:",
          expected_b: 12_000,
        },
        {
          pattern: "^a.*x z|a|q(?= +end)",
          small: "a #{"q a" * 3_000} end x z :smile:",
          large: "a #{"q a" * 12_000} end x z :smile:",
          expected_b: 12_001,
        },
        {
          pattern: "^a.*x z|a|q(?= +end)w",
          small: "a #{"q a" * 3_000} x z :smile:",
          large: "a #{"q a" * 12_000} x z :smile:",
          expected_b: 12_001,
        },
        {
          pattern: "^a.*x z|a|(?:q(?= +end)|r)",
          small: "a #{"q a" * 3_000} x z :smile:",
          large: "a #{"q a" * 12_000} x z :smile:",
          expected_b: 12_001,
        },
        {
          pattern: "a.*(?= +end)",
          small: "#{"a" * 3_000} x end :smile:",
          large: "#{"a" * 12_000} x end :smile:",
          expected_b: 1,
        },
      ].each do |entry|
        WatchedWord.where(action: WatchedWord.actions[:replace]).destroy_all
        Fabricate(
          :watched_word,
          action: WatchedWord.actions[:replace],
          word: entry[:pattern],
          replacement: "b",
          case_sensitive: true,
        )
        PrettyText.cook("warm up the v8 context")

        small_variant_elapsed =
          3.times.map { Benchmark.realtime { PrettyText.cook(entry[:small]) } }.sort[1]
        large_variant_cooked = nil
        large_variant_elapsed =
          3
            .times
            .map { Benchmark.realtime { large_variant_cooked = PrettyText.cook(entry[:large]) } }
            .sort[
            1
          ]

        expect(large_variant_cooked.count("b")).to eq(entry[:expected_b])
        expect(large_variant_elapsed).to be < 1
        expect(large_variant_elapsed).to be < (small_variant_elapsed * 7 + 0.05)
      end
    end

    it "cooks a quote header with many username attributes in roughly linear time" do
      raw = "[quote=\"a, #{(["username:x"] * 50_000).join(",")}\"]\nx\n[/quote]"
      expect(cook_duration(raw)).to be < 2
    end

    it "cooks a tag with many bare HTML attributes in roughly linear time" do
      raw = "<div #{"a " * 12_000}>x</div>"
      PrettyText.cook("warm up the v8 context")
      cooked = nil
      elapsed = Benchmark.realtime { cooked = PrettyText.cook(raw) }

      expect(cooked).to eq("<div>x</div>")
      expect(elapsed).to be < 2
    end

    it "cooks watched-word wildcards in bounded time for JS actions" do
      single_inner_raw = "f" * 4_000
      multi_inner_raw = ("a," * 15_900).chomp(",")

      %i[replace link censor].each do |action|
        WatchedWord.destroy_all
        replacement = action == :link ? "https://example.com/" : "fudge"
        Fabricate(:watched_word, action: WatchedWord.actions[action], word: "*f*ck*", replacement:)

        expect(cook_duration(single_inner_raw)).to be < 2,
        "#{action} single-inner wildcard cook exceeded budget"

        WatchedWord.destroy_all
        Fabricate(:watched_word, action: WatchedWord.actions[action], word: "*r*r*x", replacement:)

        expect(cook_duration("r" * 32_000)).to be < 2,
        "#{action} two-inner leading wildcard cook exceeded budget"
        expect(cook_duration("r和" * 16_000)).to be < 2,
        "#{action} two-inner leading wildcard CJK cook exceeded budget"

        WatchedWord.destroy_all
        Fabricate.build(
          :watched_word,
          action: WatchedWord.actions[action],
          word: "*a*a*a*a*a*b",
          replacement:,
        ).save!(validate: false)
        WordWatcher.clear_cache!

        expect(cook_duration(multi_inner_raw)).to be < 2,
        "#{action} multi-inner wildcard cook exceeded budget"

        case action
        when :replace
          expect(PrettyText.cook("aaaaab")).to match_html("<p>fudge</p>")
        when :link
          expect(PrettyText.cook("aaaaab")).to include('href="https://example.com/"')
        when :censor
          expect(PrettyText.cook("aaaaab")).to include(WordWatcher::REPLACEMENT_LETTER)
        end
      end
    end
  end
end
