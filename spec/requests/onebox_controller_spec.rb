# frozen_string_literal: true

RSpec.describe OneboxController do
  before { Discourse.cache.delete(Oneboxer.onebox_failed_cache_key(url)) }

  let(:url) { "http://google.com" }

  it "requires the user to be logged in" do
    get "/onebox.json", params: { url: url }
    expect(response.status).to eq(403)
  end

  describe "logged in" do
    let(:user) { Fabricate(:user) }
    let(:html) do
      html = <<~HTML
        <html>
        <head>
          <meta property="og:title" content="Onebox1">
          <meta property="og:description" content="this is bodycontent">
        </head>
        <body>
           <p>body</p>
        </body>
        <html>
      HTML
      html
    end

    let(:html2) do
      html = <<~HTML
        <html>
        <head>
          <meta property="og:title" content="Onebox2">
          <meta property="og:description" content="this is bodycontent">
        </head>
        <body>
           <p>body</p>
        </body>
        <html>
      HTML
      html
    end

    before { sign_in(user) }

    it "invalidates the cache if refresh is passed" do
      stub_request(:head, url)
      stub_request(:get, url).to_return(status: 200, body: html).then.to_raise

      Oneboxer.onebox_previewed!(user.id)
      Discourse.cache.delete("onebox__#{url}")
      get "/onebox.json", params: { url: url }
      expect(response.status).to eq(200)
      expect(response.body).to include("Onebox1")

      Oneboxer.onebox_previewed!(user.id)
      stub_request(:get, url).to_return(status: 200, body: html2).then.to_raise
      get "/onebox.json", params: { url: url, refresh: "true" }
      expect(response.status).to eq(200)
      expect(response.body).to include("Onebox2")
    end

    describe "cached onebox" do
      it "returns the cached onebox response in the body" do
        url = "http://noodle.com/"

        stub_request(:head, url)
        stub_request(:get, url).to_return(body: html).then.to_raise

        get "/onebox.json", params: { url: url, refresh: "true" }

        expect(response.status).to eq(200)
        expect(response.body).to include("Onebox1")
        expect(response.body).to include("bodycontent")

        get "/onebox.json", params: { url: url }
        expect(response.status).to eq(200)
        expect(response.body).to include("Onebox1")
        expect(response.body).to include("bodycontent")
      end
    end

    describe "hotlinked media policy" do
      let(:url) { "https://example.com/preview-with-image" }
      let(:image_url) { "https://images.example.com/thumbnail.jpg" }
      let(:html) { <<~HTML }
          <html><head>
            <meta property="og:title" content="Image preview">
            <meta property="og:description" content="A useful summary">
            <meta property="og:image" content="#{image_url}">
          </head></html>
        HTML

      before do
        stub_request(:head, url).to_return(status: 200)
        stub_request(:get, url).to_return(status: 200, body: html)
      end

      it "honors the current hotlink policy for fresh and cached previews" do
        get "/onebox.json", params: { url: url, refresh: "true" }
        expect(response.status).to eq(200)
        expect(response.body).to have_tag("img", with: { src: image_url })

        SiteSetting.block_hotlinked_media = true
        2.times do
          get "/onebox.json", params: { url: url }
          expect(response.status).to eq(200)
          expect(response.body).not_to have_tag("img[src]")
          expect(response.body).to have_tag("h3", text: "Image preview")
        end
        expect(Oneboxer.cached_onebox(url)).to have_tag("img", with: { src: image_url })

        stub_request(:get, url).to_return(
          body: %(<html><head><link rel="icon" href="#{image_url}"></head></html>),
        )
        get "/onebox.json", params: { url: url, refresh: "true" }
        expect(response.body).to have_tag("aside.preview-error")
        expect(response.body).not_to have_tag("img[src]")

        SiteSetting.block_hotlinked_media_exceptions = "https://images.example.com"
        get "/onebox.json", params: { url: url }
        expect(response.body).to have_tag("img", with: { src: image_url })

        SiteSetting.block_hotlinked_media = false
        get "/onebox.json", params: { url: url }
        expect(response.body).to have_tag("img", with: { src: image_url })
      end
    end

    describe "only 1 outgoing preview per user" do
      it "returns 429" do
        Oneboxer.preview_onebox!(user.id)

        stub_request(:head, url)
        stub_request(:get, url).to_return(body: html).then.to_raise

        get "/onebox.json", params: { url: url, refresh: "true" }
        expect(response.status).to eq(429)
      end
    end

    describe "found onebox" do
      it "returns the onebox response in the body" do
        stub_request(:head, url)
        stub_request(:get, url).to_return(body: html).then.to_raise
        get "/onebox.json", params: { url: url, refresh: "true" }

        expect(response.status).to eq(200)
        expect(response.body).to include("Onebox1")
      end
    end

    describe "source file previews" do
      let(:file_url) { "https://github.com/discourse/example/blob/main/words.txt" }

      def preview_source_file(contents, anchor:)
        stub_request(:head, file_url)
        stub_request(
          :get,
          "https://raw.githubusercontent.com/discourse/example/main/words.txt",
        ).to_return(body: contents)

        get "/onebox.json", params: { url: "#{file_url}##{anchor}", refresh: "true" }

        expect(response.status).to eq(200)
        Nokogiri::HTML5.fragment(response.body).css("ol.lines li")
      end

      it "shows the lines around the linked line" do
        lines =
          preview_source_file((1..100).map { |number| "word #{number}\n" }.join, anchor: "L50")

        expect(lines.map(&:text)).to eq((40..60).map { |number| "word #{number}" })
        expect(lines.filter_map { |line| line.text if line["class"] == "selected" }).to eq(
          ["word 50"],
        )
      end

      it "shows the lines around the first line when the linked line is not in the file" do
        lines =
          preview_source_file((1..100).map { |number| "word #{number}\n" }.join, anchor: "L101")

        expect(lines.map(&:text)).to eq((1..11).map { |number| "word #{number}" })
      end

      it "limits the number of characters in the linked lines" do
        lines = preview_source_file("#{"a" * 10_000}\nword\n", anchor: "L1")

        expect(lines.text.size).to eq(5_000)
        expect(response.body).to include(I18n.t("onebox.github.truncated_file"))
      end
    end

    describe "missing onebox" do
      def stub_request_to_onebox_url(response_body)
        stub_request(:head, url)
        stub_request(:get, url).to_return(body: response_body).then.to_raise
      end

      it "returns preview-error if the onebox is nil" do
        stub_request_to_onebox_url(nil)
        get "/onebox.json", params: { url: url, refresh: "true" }
        expect(response.body).to include(
          "Sorry, we were unable to generate a preview for this web page",
        )
      end

      it "returns preview-error if the onebox is an empty string" do
        stub_request_to_onebox_url(" \t ")
        get "/onebox.json", params: { url: url, refresh: "true" }
        expect(response.response_code).to eq(200)
        expect(response.body).to include(
          "Sorry, we were unable to generate a preview for this web page",
        )
      end
    end

    describe "blocked domains" do
      before { SiteSetting.blocked_onebox_domains = "wikipedia.com" }

      shared_examples "refuses to onebox" do |host|
        let(:blocked_url) { "http://#{host}/amazing" }

        it "does not fetch or render a preview for #{host}" do
          stub_request(:head, blocked_url).to_return(status: 200)
          stub_request(:get, blocked_url).to_return(status: 200, body: html)

          get "/onebox.json", params: { url: blocked_url, refresh: "true" }

          expect(response.status).to eq(404)
          expect(a_request(:get, blocked_url)).not_to have_been_made
        end
      end

      it_behaves_like "refuses to onebox", "wikipedia.com"
      it_behaves_like "refuses to onebox", "WIKIPEDIA.com"
      it_behaves_like "refuses to onebox", "wikipedia.com."
      it_behaves_like "refuses to onebox", "sub.wikipedia.com."
      it_behaves_like "refuses to onebox", "Sub.Wikipedia.COM."
    end

    describe "local onebox" do
      it "does not cache local oneboxes" do
        post = create_post
        url = Discourse.base_url + post.url

        get "/onebox.json", params: { url: url, category_id: post.topic.category_id }
        expect(response.body).to include("blockquote")

        post.trash!

        get "/onebox.json", params: { url: url, category_id: post.topic.category_id }
        expect(response.body).not_to include("blockquote")
      end
    end

    it "does not onebox when you have no permission on category" do
      post = create_post(category: Fabricate(:category))
      url = Discourse.base_url + post.url

      get "/onebox.json", params: { url: url, category_id: post.topic.category_id }
      expect(response.body).to include("blockquote")

      post.topic.category.set_permissions(staff: :full)
      post.topic.category.save!

      get "/onebox.json", params: { url: url, category_id: post.topic.category_id }
      expect(response.body).not_to include("blockquote")
    end

    it "does not allow onebox of PMs" do
      post = create_post(archetype: "private_message", target_usernames: [user.username])
      url = Discourse.base_url + post.url

      get "/onebox.json", params: { url: url }
      expect(response.body).not_to include("blockquote")
    end

    it "does not allow whisper onebox" do
      post = create_post
      whisper = create_post(topic_id: post.topic_id, post_type: Post.types[:whisper])
      url = Discourse.base_url + whisper.url

      get "/onebox.json", params: { url: url }
      expect(response.body).not_to include("blockquote")
    end

    it "allows onebox to public topics/posts in PM" do
      post = create_post
      url = Discourse.base_url + post.url

      get "/onebox.json", params: { url: url }
      expect(response.body).to include("blockquote")
    end

    context "with local categories" do
      fab!(:category)

      it "oneboxes a public category" do
        get "/onebox.json", params: { url: category.url }
        expect(response.body).to include("aside")
      end

      it "includes subcategories" do
        subcategory = Fabricate(:category, name: "child", parent_category_id: category.id)

        get "/onebox.json", params: { url: subcategory.url }
        expect(response.body).not_to include("subcategories")
      end

      it "does not onebox restricted categories" do
        staff_category = Fabricate(:private_category, group: Group[:staff])

        get "/onebox.json", params: { url: staff_category.url }
        expect(response.body).not_to include("aside")
      end
    end

    context "with local user profiles" do
      fab!(:hidden_user, :user)

      before do
        hidden_user.user_profile.update!(
          bio_raw: "secret bio content",
          location: "secret location",
          website: "https://secret.example.com",
        )
        SiteSetting.allow_users_to_hide_profile = true
        hidden_user.user_option.update!(hide_profile: true)
      end

      it "does not onebox a hidden user profile" do
        url = "#{Discourse.base_url}/u/#{hidden_user.username}"

        get "/onebox.json", params: { url: url }

        expect(response.body).not_to include("secret bio content")
        expect(response.body).not_to include("secret location")
        expect(response.body).not_to include("secret.example.com")
      end

      it "does not expose a no-post user's hidden profile fields to a trust level 1 viewer" do
        new_user = Fabricate(:user, trust_level: TrustLevel[1])
        new_user.user_stat.update!(post_count: 0)
        new_user.user_profile.update!(
          bio_raw: "private new user biography",
          location: "private new user location",
          website: "https://private-new-user.example.com",
        )
        SiteSetting.hide_new_user_profiles = true

        get "/u/#{new_user.username}.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body.dig("user", "profile_hidden")).to eq(true)
        expect(response.body).not_to include(new_user.user_profile.bio_raw)
        expect(response.body).not_to include(new_user.user_profile.location)
        expect(response.body).not_to include(new_user.user_profile.website)

        get "/onebox.json", params: { url: "#{Discourse.base_url}/u/#{new_user.username}" }

        expect(response.status).to eq(200)
        expect(response.body).not_to include(new_user.user_profile.bio_raw)
        expect(response.body).not_to include(new_user.user_profile.location)
        expect(response.body).not_to include(new_user.user_profile.website)
      end

      it "oneboxes a user profile when the viewer can see the profile" do
        visible_user = Fabricate(:user)
        visible_user.user_stat.update!(post_count: 1)
        visible_user.user_profile.update!(location: "visible location")
        url = "#{Discourse.base_url}/u/#{visible_user.username}"

        get "/onebox.json", params: { url: url }

        expect(response.body).to include(visible_user.username)
        expect(response.body).to include("visible location")
      end
    end
  end
end
