# frozen_string_literal: true

RSpec.describe SitemapController do
  describe "#index" do
    it "returns a 404 if sitemap is disabled" do
      Sitemap.touch(Sitemap::RECENT_SITEMAP_NAME)
      SiteSetting.enable_sitemap = false

      get "/sitemap.xml"

      expect(response.status).to eq(404)
    end

    it "lists no sitemaps if we haven't generated them yet" do
      get "/sitemap.xml"

      sitemaps = Nokogiri::XML::Document.parse(response.body).css("loc")

      expect(sitemaps).to be_empty
    end

    it "lists generated sitemaps" do
      Sitemap.create!(name: "recent", enabled: true, last_posted_at: 1.minute.ago)

      get "/sitemap.xml"
      sitemaps = Nokogiri::XML::Document.parse(response.body).css("loc")

      expect(sitemaps.length).to eq(1)
      expect(sitemaps.first.text).to include("recent")
    end

    it "doesn't list disabled sitemaps" do
      Sitemap.create!(name: "recent", enabled: false, last_posted_at: 1.minute.ago)

      get "/sitemap.xml"
      sitemaps = Nokogiri::XML::Document.parse(response.body).css("loc")

      expect(sitemaps).to be_empty
    end
  end

  describe "#page" do
    it "returns a 404 if the sitemap doesn't exist" do
      get "/sitemap_999.xml"

      expect(response.status).to eq(404)
    end

    it "includes the topics for that page" do
      topic = Fabricate(:topic)
      Sitemap.create!(name: "1", enabled: true, last_posted_at: 1.minute.ago)

      get "/sitemap_1.xml"
      url = Nokogiri::XML::Document.parse(response.body).css("url").last
      loc = url.at_css("loc").text
      last_mod = url.at_css("lastmod").text

      expect(response.status).to eq(200)
      expect(loc).to eq("#{Discourse.base_url}/t/#{topic.slug}/#{topic.id}")
      expect(last_mod).to eq(topic.bumped_at.xmlschema)
    end

    it "refreshes a cached page once its newest topic changes" do
      topic = Fabricate(:topic)
      topic.update_columns(updated_at: 1.hour.ago)
      Sitemap.regenerate_sitemaps
      get "/sitemap_1.xml"

      new_topic = Fabricate(:topic)
      Sitemap.regenerate_sitemaps
      get "/sitemap_1.xml"

      locs = Nokogiri::XML::Document.parse(response.body).css("loc").map(&:text)
      expect(locs).to contain_exactly(
        "#{Discourse.base_url}/t/#{topic.slug}/#{topic.id}",
        "#{Discourse.base_url}/t/#{new_topic.slug}/#{new_topic.id}",
      )
    end

    it "omits topics a sitemap_topics_query modifier drops" do
      topic = Fabricate(:topic)
      excluded_topic = Fabricate(:topic)
      plugin = Plugin::Instance.new
      modifier = Proc.new { |query| query.where.not(id: excluded_topic.id) }
      DiscoursePluginRegistry.register_modifier(plugin, :sitemap_topics_query, &modifier)
      Sitemap.regenerate_sitemaps

      get "/sitemap_1.xml"

      locs = Nokogiri::XML::Document.parse(response.body).css("loc").map(&:text)
      expect(locs).to eq(["#{Discourse.base_url}/t/#{topic.slug}/#{topic.id}"])
    ensure
      DiscoursePluginRegistry.unregister_modifier(plugin, :sitemap_topics_query, &modifier)
    end
  end

  describe "#recent" do
    let(:sitemap) { Sitemap.touch(Sitemap::RECENT_SITEMAP_NAME) }

    before { Discourse.cache.delete("sitemap/recent/#{sitemap.last_posted_at.to_i}") }

    it "returns a sitemap with topics bumped in the last three days" do
      topic = Fabricate(:topic, bumped_at: 1.minute.ago)
      old_topic = Fabricate(:topic, bumped_at: 6.days.ago)

      get "/sitemap_recent.xml"
      urls = Nokogiri::XML::Document.parse(response.body).css("url")
      loc = urls.first.at_css("loc").text
      last_mod = urls.first.at_css("lastmod").text

      expect(response.status).to eq(200)
      expect(loc).to eq("#{Discourse.base_url}/t/#{topic.slug}/#{topic.id}")
      expect(last_mod).to eq(topic.bumped_at.xmlschema)

      all_urls = urls.map { |u| u.at_css("loc").text }
      expect(all_urls).not_to include("#{Discourse.base_url}/t/#{old_topic.slug}/#{old_topic.id}")
    end

    it "generates correct page numbers based on the topic post count" do
      topic = Fabricate(:topic, bumped_at: 1.minute.ago)
      page_size = TopicView.chunk_size

      incomplete_page_size = TopicView.chunk_size - 1
      topic.update!(posts_count: incomplete_page_size, updated_at: 4.hours.ago)
      get "/sitemap_recent.xml"
      url = Nokogiri::XML::Document.parse(response.body).at_css("loc").text
      expect(url).not_to include("?page=2")

      topic.update!(posts_count: page_size, updated_at: 3.hours.ago)
      get "/sitemap_recent.xml"
      url = Nokogiri::XML::Document.parse(response.body).at_css("loc").text
      expect(url).not_to include("?page=2")

      two_page_size = page_size + 1
      topic.update!(posts_count: two_page_size, updated_at: 2.hours.ago)
      get "/sitemap_recent.xml"
      url = Nokogiri::XML::Document.parse(response.body).at_css("loc").text
      expect(url).to include("?page=2")
    end
  end

  describe "#news" do
    context "with a news sitemap" do
      let!(:sitemap) { Sitemap.touch(Sitemap::NEWS_SITEMAP_NAME) }

      before { Discourse.cache.delete("sitemap/news") }

      it "returns a sitemap with topics bumped in the last 72 hours" do
        topic = Fabricate(:topic, bumped_at: 71.hours.ago)
        old_topic = Fabricate(:topic, bumped_at: 73.hours.ago)

        get "/news.xml"
        urls = Nokogiri::XML::Document.parse(response.body).css("url")
        loc = urls.first.at_css("loc").text

        expect(response.status).to eq(200)
        expect(loc).to eq("#{Discourse.base_url}/t/#{topic.slug}/#{topic.id}")

        all_urls = urls.map { |u| u.at_css("loc").text }
        expect(all_urls).not_to include("#{Discourse.base_url}/t/#{old_topic.slug}/#{old_topic.id}")
      end
    end

    it "returns a 404 if the request does't have a format" do
      get "/news"

      expect(response.status).to eq(404)
    end
  end
end
