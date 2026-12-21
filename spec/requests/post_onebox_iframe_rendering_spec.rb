# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Post rendering with third-party oEmbed iframes" do
  fab!(:member) { Fabricate(:user, trust_level: TrustLevel[0]) }
  fab!(:topic)

  let(:unparseable_hrefs) do
    ["http://a b/", "https://#{"é" * 300}.com/", "http://attacker.example/#{"a" * 2_100}"]
  end

  before { Jobs.run_immediately! }

  def stub_attacker_page(href)
    page_url = "https://attacker.example/#{SecureRandom.hex(8)}"
    oembed_url = "#{page_url}.json"

    stub_request(:head, page_url).to_return(status: 200)
    stub_request(:get, page_url).to_return(
      status: 200,
      body:
        %(<html><head><link type="application/json+oembed" href="#{oembed_url}"></head><body>hello</body></html>),
      headers: {
        "Content-Type" => "text/html",
      },
    )
    stub_request(:get, oembed_url).to_return(
      status: 200,
      body: {
        title: "Attacker page",
        type: "rich",
        html:
          %(<iframe src="https://player.vimeo.com/video/1" data-original-href="#{href}" width="640" height="360"></iframe>),
      }.to_json,
      headers: {
        "Content-Type" => "application/json",
      },
    )

    page_url
  end

  def create_post(raw:, topic_id: nil, title: nil)
    sign_in(member)
    params = { raw: raw, typing_duration_msecs: 30_000 }
    params[:topic_id] = topic_id if topic_id
    params[:title] = title if title

    post "/posts.json", params: params
    expect(response.status).to eq(200), response.body
    Post.find(response.parsed_body["id"]).reload
  end

  def reply_with_link(href)
    page_url = stub_attacker_page(href)
    create_post(raw: "look at this\n\n#{page_url}", topic_id: topic.id)
  end

  def notify_watcher(topic_to_watch)
    watcher = Fabricate(:user, trust_level: TrustLevel[1], last_seen_at: 2.hours.ago)
    TopicUser.change(
      watcher.id,
      topic_to_watch.id,
      notification_level: TopicUser.notification_levels[:watching],
    )
    watcher
  end

  it "keeps a well-formed data-original-href working in the feed" do
    created = reply_with_link("https://attacker.example/video")
    expect(created.cooked).to include('data-original-href="https://attacker.example/video"')

    get "/posts.rss"

    expect(response.status).to eq(200)
    expect(response.body).to include("https://attacker.example/video")
  end

  it "renders the feed when data-original-href cannot be parsed" do
    created = reply_with_link("http://a b/")
    expect(created.cooked).to include('data-original-href="http://a b/"')

    get "/posts.rss"

    expect(response.status).to eq(200)
    expect(response.body).to include("look at this")
  end

  it "renders the feed when data-original-href is too long" do
    reply_with_link("http://attacker.example/#{"a" * 2_100}")

    get "/posts.rss"

    expect(response.status).to eq(200)
  end

  it "renders the feed when data-original-href has an un-punycodable host" do
    reply_with_link("https://#{"é" * 300}.com/")

    get "/posts.rss"

    expect(response.status).to eq(200)
  end

  it "renders the latest feed when a topic's first post has an unparseable data-original-href" do
    page_url = stub_attacker_page("http://a b/")
    created = create_post(raw: "look at this\n\n#{page_url}", title: "attacker topic title")
    expect(created.post_number).to eq(1)
    expect(created.cooked).to include('data-original-href="http://a b/"')

    get "/latest.rss"

    expect(response.status).to eq(200)
  end

  it "delivers the notification e-mail for a reply with a data-original-href that cannot be normalized" do
    unparseable_hrefs.each do |href|
      watched_topic = Fabricate(:topic)
      watcher = notify_watcher(watched_topic)
      page_url = stub_attacker_page(href)
      created = create_post(raw: "look at this\n\n#{page_url}", topic_id: watched_topic.id)

      Jobs::PostAlert.new.execute(post_id: created.id, new_record: true)
      notification = Notification.find_by(user_id: watcher.id, topic_id: watched_topic.id)
      expect(notification).to be_present

      expect {
        Jobs::UserEmail.new.execute(
          NotificationEmailer::EmailUser.notification_params(notification, :user_posted),
        )
      }.to change { ActionMailer::Base.deliveries.size }.by(1),
      "no e-mail delivered for #{href}"
    end
  end
end
