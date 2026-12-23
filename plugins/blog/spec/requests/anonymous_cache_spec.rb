# frozen_string_literal: true

RSpec.describe "Blog anonymous response caching", type: :request do
  fab!(:admin)
  fab!(:category)
  fab!(:drafts) { Fabricate(:private_category, group: Group[:staff]) }
  fab!(:topic) { Fabricate(:topic, category: drafts, user: admin) }
  fab!(:first_post) { Fabricate(:post, topic:, user: admin) }

  before do
    enable_blog!(category:, drafts:, custom_domain: false)
    global_setting :anon_cache_store_threshold, 1
    Middleware::AnonymousCache.enable_anon_cache
  end

  after { Middleware::AnonymousCache.disable_anon_cache }

  let!(:publication) { publish_blog_draft(Blog::Publication.for_topic(topic), admin) }

  def cache_state
    response.headers["X-Discourse-Cached"]
  end

  def script_nonce
    Nokogiri.HTML5(response.body).at_css("script[nonce]")["nonce"]
  end

  it "caches anonymous article, index and feed responses for one minute" do
    [publication.url, "/blog", "/blog/feed.xml"].each do |url|
      get url
      expect(response).to have_http_status(:ok)
      expect(response.headers["Cache-Control"]).to eq("private, no-store")
      expect(cache_state).to eq("store")
      cache = Middleware::AnonymousCache::Helper.new(request.env)
      expect(Discourse.redis.ttl(cache.cache_key_body)).to be_between(59, 60)

      get url
      expect(cache_state).to eq("true")
    end
  end

  it "gives each cached article response a fresh CSP nonce" do
    get publication.url
    stored_nonce = script_nonce
    get publication.url
    served_nonce = script_nonce

    expect(cache_state).to eq("true")
    expect(served_nonce).not_to eq(stored_nonce)
    expect(response.headers["Content-Security-Policy"]).to include("'nonce-#{served_nonce}'")
  end

  it "invalidates the article and feed on republish and unpublish" do
    get publication.url
    get "/blog/feed.xml"
    first_post.revise(admin, raw: "The corrected body is ready for publication.")
    get publication.url
    expect(cache_state).to eq("true")
    expect(response.body).not_to include(first_post.raw)

    publish_blog_draft(publication, admin)
    [publication.url, "/blog/feed.xml"].each do |url|
      get url
      expect(cache_state).to eq("store")
      expect(response.body).to include(first_post.raw)
    end

    unpublish_blog_article(publication, admin)
    get publication.url
    expect(response).to have_http_status(:not_found)
    get "/blog/feed.xml"
    expect(Nokogiri.XML(response.body).xpath("//item")).to be_empty
  end

  it "serves a cached public article after its discussion becomes restricted until expired" do
    get publication.url
    publication.discussion_topic.change_category_to_id(drafts.id)

    get publication.url
    expect(cache_state).to eq("true")
    expect(response.body).to include(first_post.raw)

    Blog::AnonymousResponses.expire!
    get publication.url
    expect(response).to have_http_status(:not_found)
    expect(response.body).not_to include(first_post.raw)
  end

  it "invalidates blog responses when the blog configuration changes" do
    get "/blog"
    expect(cache_state).to eq("store")

    blog = update_default_blog(name: "New blog name")
    get "/blog"
    expect(cache_state).to eq("store")
    expect(Nokogiri.HTML5(response.body).title).to eq(blog.name)
  end

  it "replaces full names with usernames when names are disabled, even on cached pages" do
    urls = [publication.url, "/blog/author/#{admin.username_lower}"]
    urls.each do |url|
      get url
      expect(cache_state).to eq("store")
      expect(response.body).to include(admin.name)
    end

    SiteSetting.enable_names = false
    urls.each do |url|
      get url
      expect(response.body).to include(admin.username)
      expect(response.body).not_to include(admin.name)
    end
  end

  it "stops serving cached pages when anonymous blog access is disabled" do
    get publication.url
    expect(cache_state).to eq("store")

    SiteSetting.prevent_anons_from_downloading_files = true
    get publication.url
    expect(response).to have_http_status(:not_found)
    expect(response.body).not_to include(first_post.raw)
  end

  it "caches the custom domain without caching its forum-path redirect" do
    enable_blog!(category:, drafts:)
    publication.reload

    get publication.url
    expect(response).to have_http_status(:ok)
    expect(cache_state).to eq("store")
    get publication.url
    expect(cache_state).to eq("true")

    get "#{Discourse.base_url}/blog#{publication.path}"
    expect(response).to redirect_to(publication.url)
    expect(cache_state).to be_nil
  end

  it "does not cache a path that resolves to the blog only after Rails normalizes it" do
    path = URI(publication.url).path
    get path, env: { "PATH_INFO" => "/#{path}" }

    expect(response).to have_http_status(:ok)
    expect(cache_state).to be_nil
  end

  it "keeps the sitemap out of the cache" do
    get "/blog/sitemap.xml"
    expect(response).to have_http_status(:ok)
    expect(cache_state).to be_nil
  end

  it "keeps previews, safe mode, bypass cookies, typed GETs and signed-in requests out of the cache" do
    preview =
      Blog::ThemePreview.store_working_copy(
        { "name" => "Cache spec preview" },
        user: admin,
        blog: publication.blog,
      )

    [{ blog_theme_preview: preview }, { blog_safe_mode: "1" }].each do |parameters|
      get publication.url, params: parameters
      expect(response).to have_http_status(:ok)
      expect(cache_state).to be_nil
    end

    get publication.url
    expect(cache_state).to eq("store")
    %w[_bypass_cache=1 theme_ids=1 authentication_data=pending].each do |cookie|
      get publication.url, headers: { "Cookie" => cookie }
      expect(response).to have_http_status(:ok)
      expect(cache_state).to be_nil
    end

    get publication.url, headers: { "Content-Type" => "application/json" }
    expect(response).to have_http_status(:ok)
    expect(cache_state).to be_nil

    sign_in(admin)
    get publication.url
    expect(response).to have_http_status(:ok)
    expect(cache_state).to be_nil
  end
end
