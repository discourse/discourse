# frozen_string_literal: true

RSpec.describe "Topics orphaned by a deleted read-restricted category" do
  fab!(:admin)
  fab!(:group)
  fab!(:other_category, :category)
  fab!(:trust_level_4)
  fab!(:moderator)

  fab!(:private_category) { Fabricate(:private_category, group: group) }

  def create_topic_with_secret(category, secret)
    with_search_indexer_enabled do
      topic = Fabricate(:topic, category: category, title: "Confidential #{secret} title")
      Fabricate(:post, topic: topic, raw: "The confidential offer is #{secret} per share.")
      topic
    end
  end

  # Unlisting a topic and moving it out are ordinary staff operations. Together they
  # take the cached counter to zero while the other topics remain in the category,
  # which is the state the category edit page uses to offer deletion.
  def leave_counter_at_zero(category)
    filler = create_topic_with_secret(category, "movedgold")

    sign_in(admin)
    put "/t/#{filler.id}/status.json", params: { status: "visible", enabled: "false" }
    expect(response.status).to eq(200)
    put "/t/#{filler.id}.json", params: { category_id: other_category.id }
    expect(response.status).to eq(200)
    reset!

    expect(category.reload.topic_count).to eq(0)
  end

  def delete_category_as_admin(category)
    sign_in(admin)
    delete "/categories/#{category.id}.json"
    expect(response.status).to eq(200)
    expect(Category.exists?(category.id)).to be(false)
    reset!
  end

  it "does not expose a listed orphan to anonymous visitors through search, lists or feeds" do
    listed = create_topic_with_secret(private_category, "listedsilver")
    leave_counter_at_zero(private_category)
    delete_category_as_admin(private_category)
    expect(listed.reload.category_id).to eq(private_category.id)

    get "/t/#{listed.id}.json"
    expect(response.status).to eq(404)

    get "/search/query.json", params: { term: "listedsilver" }
    expect(response.status).to eq(200)
    expect(response.parsed_body["posts"].map { |p| p["blurb"].to_s }.join(" ")).not_to include(
      "listedsilver",
    )

    get "/latest.json"
    expect(response.status).to eq(200)
    expect(
      response.parsed_body.dig("topic_list", "topics").to_a.map { |topic| topic["id"] },
    ).not_to include(listed.id)

    get "/latest.rss"
    expect(response.status).to eq(200)
  end

  it "does not expose a listed orphan's title through user activity" do
    author = Fabricate(:trust_level_2)
    group.add(author)
    UserActionManager.enable

    sign_in(author)
    post "/posts.json",
         params: {
           title: "Confidential activityjade title",
           raw: "The confidential offer is activityjade per share.",
           category: private_category.id,
         }
    expect(response.status).to eq(200)
    listed = Topic.find(response.parsed_body["topic_id"])

    leave_counter_at_zero(private_category)
    delete_category_as_admin(private_category)
    expect(listed.reload.category_id).to eq(private_category.id)

    get "/user_actions.json", params: { username: author.username }
    expect(response.status).to eq(200)
    expect(
      response.parsed_body["user_actions"].to_a.map { |action| action["title"].to_s },
    ).not_to include(listed.title)

    member_group = Fabricate(:group)
    member = Fabricate(:user)
    member_group.add(member)
    Fabricate(:private_category, group: member_group)

    sign_in(member)
    expect(Guardian.new(member).secure_category_ids).to be_present
    get "/user_actions.json", params: { username: author.username }
    expect(response.status).to eq(200)
    expect(
      response.parsed_body["user_actions"].to_a.map { |action| action["title"].to_s },
    ).not_to include(listed.title)
  end

  it "does not expose an unlisted orphan to trust level 4 users through search or lists" do
    unlisted = create_topic_with_secret(private_category, "unlistedzloty")
    kept_category = Fabricate(:private_category, group: group)
    control = create_topic_with_secret(kept_category, "keptkroner")

    accessible_group = Fabricate(:group)
    accessible_group.add(trust_level_4)
    Fabricate(:private_category, group: accessible_group)

    sign_in(admin)
    put "/t/#{unlisted.id}/status.json", params: { status: "visible", enabled: "false" }
    expect(response.status).to eq(200)
    put "/t/#{control.id}/status.json", params: { status: "visible", enabled: "false" }
    expect(response.status).to eq(200)
    reset!

    expect(private_category.reload.topic_count).to eq(0)
    expect(kept_category.reload.topic_count).to eq(0)

    sign_in(trust_level_4)
    get "/search/query.json", params: { term: "keptkroner include:unlisted" }
    expect(response.status).to eq(200)
    expect(response.parsed_body["posts"]).to be_empty
    reset!

    delete_category_as_admin(private_category)

    sign_in(trust_level_4)
    expect(trust_level_4.in_any_groups?([group.id])).to eq(false)
    expect(Guardian.new(trust_level_4).secure_category_ids).to be_present

    get "/t/#{unlisted.id}.json"
    expect(response.status).to eq(404)

    get "/search/query.json", params: { term: "unlistedzloty include:unlisted" }
    expect(response.status).to eq(200)
    expect(response.parsed_body["posts"].map { |p| p["blurb"].to_s }.join(" ")).not_to include(
      "unlistedzloty",
    )

    get "/latest.json"
    expect(response.status).to eq(200)
    expect(
      response.parsed_body.dig("topic_list", "topics").to_a.map { |topic| topic["id"] },
    ).not_to include(unlisted.id)
  end

  it "does not expose a trashed orphan to moderators through the filtered topic list" do
    trashed = create_topic_with_secret(private_category, "deletedjade")

    sign_in(admin)
    delete "/t/#{trashed.id}.json"
    expect(response.status).to eq(200)
    expect(trashed.reload.deleted_at).to be_present
    expect(private_category.reload.topic_count).to eq(0)
    reset!

    sign_in(moderator)
    get "/filter.json", params: { q: "status:deleted" }
    expect(response.status).to eq(200)
    expect(
      response.parsed_body.dig("topic_list", "topics").to_a.map { |topic| topic["title"] },
    ).to be_empty
    reset!

    delete_category_as_admin(private_category)

    sign_in(moderator)
    get "/filter.json", params: { q: "status:deleted" }
    expect(response.status).to eq(200)
    expect(
      response.parsed_body.dig("topic_list", "topics").to_a.map { |topic| topic["title"] },
    ).to be_empty
  end

  it "does not let a moderator banner an orphan nor publish its content to anonymous visitors" do
    orphan = create_topic_with_secret(private_category, "bannerpewter")
    leave_counter_at_zero(private_category)
    delete_category_as_admin(private_category)
    expect(orphan.reload.category_id).to eq(private_category.id)

    sign_in(moderator)
    expect(Guardian.new(moderator).can_see_topic?(orphan)).to eq(false)

    put "/t/#{orphan.id}/make-banner.json"
    expect(response.status).to eq(403)

    reset!
    get "/site/banner.json"
    expect(response.status).to eq(200)
    expect(response.parsed_body).to eq({})
  end

  it "does not expose a banner whose category was deleted to anonymous visitors" do
    banner_topic = Fabricate(:topic, category: private_category, archetype: Archetype.banner)
    Fabricate(:post, topic: banner_topic, raw: "The confidential offer is bannerregent per share.")

    sign_in(admin)
    put "/t/#{banner_topic.id}/status.json", params: { status: "visible", enabled: "false" }
    expect(response.status).to eq(200)
    expect(private_category.reload.topic_count).to eq(0)
    reset!

    get "/site/banner.json"
    expect(response.parsed_body).to eq({})

    delete_category_as_admin(private_category)
    expect(banner_topic.reload.category_id).to eq(private_category.id)
    ApplicationLayoutPreloader.banner_json_cache.clear

    get "/site/banner.json"
    expect(response.status).to eq(200)
    expect(response.parsed_body).to eq({})
  end

  it "does not expose an orphaned topic's title through link counts" do
    target = create_topic_with_secret(private_category, "linkcountpearl")
    source_topic = Fabricate(:topic)
    source_post =
      Fabricate(
        :post,
        topic: source_topic,
        raw: "#{Discourse.base_url_no_prefix}#{target.relative_url}",
      )
    TopicLink.extract_from(source_post)
    leave_counter_at_zero(private_category)

    reset!
    get "/t/#{source_topic.slug}/#{source_topic.id}.json"
    expect(response.status).to eq(200)
    expect(link_titles_from_response).not_to include(target.title)

    sign_in(admin)
    delete "/categories/#{private_category.id}.json"
    expect(response.status).to eq(200)
    reset!

    expect(target.reload.deleted_at).to be_nil
    get "/t/#{source_topic.slug}/#{source_topic.id}.json"
    expect(response.status).to eq(200)
    expect(link_titles_from_response).not_to include(target.title)
  end

  def link_titles_from_response
    response
      .parsed_body
      .dig("post_stream", "posts")
      .map { |post| post["link_counts"].to_a }
      .flatten
      .map { |link| link["title"].to_s }
  end
end
