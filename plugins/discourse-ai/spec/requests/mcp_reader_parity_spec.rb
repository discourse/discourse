# frozen_string_literal: true

describe "MCP and AI Agent readers" do
  fab!(:user, :user)
  fab!(:group)
  fab!(:topic)
  fab!(:hidden_post) { Fabricate(:post, topic:, hidden: true) }
  fab!(:visible_post) { Fabricate(:post, topic:, raw: "The visible reply includes 海辺の猫.") }
  fab!(:later_post) { Fabricate(:post, topic:) }
  fab!(:llm_model)
  fab!(:ai_agent) do
    Fabricate(
      :ai_agent,
      tools: [
        ["Read", { "read_private" => true }],
        "ReadPost",
        ["GetPostReplies", { "read_private" => true }],
        "ListLatestPosts",
        "GetTopicViewStats",
        "ListTopics",
        "FilterTopics",
        "SearchTopics",
        "SearchPosts",
        "ListCategories",
        "ListTags",
        "GetUser",
        "GetUserSummary",
        "ListUserPosts",
        "ListDirectoryItems",
      ],
    )
  end

  include_context "with AI bot enabled"

  before do
    SiteSetting.mcp_server_enabled = true
    group.add(user)
    %w[mcp:profile:read mcp:content:read].each { |scope| McpGroupScope.create!(group:, scope:) }
  end

  it "uses the same visible page and exact post through both entry points" do
    page_arguments = {
      topic_id: topic.id.to_f,
      start_post_number: hidden_post.post_number.to_f,
      post_limit: 1.0,
    }
    mcp_page = call_mcp_tool("discourse_read_topic", page_arguments)
    agent_page = call_agent_tool("discourse_read_topic", page_arguments)

    expect(mcp_page.fetch("posts").sole).to include(
      "id" => visible_post.id,
      "raw" => visible_post.raw,
    )
    expect(agent_page[:content]).to include(visible_post.raw, visible_post.username)
    expect(agent_page.fetch(:topic_id)).to eql(topic.id)
    expect(agent_page[:content]).not_to include(later_post.raw)
    expect(agent_page[:meta]).to eq(
      start_post: hidden_post.post_number,
      returned: 1,
      has_more: true,
      next_start_post_number: later_post.post_number,
    )

    arguments = { post_id: visible_post.id.to_f }
    mcp_post = call_mcp_tool("discourse_read_post", arguments)
    agent_post = call_agent_tool("read_post", arguments)
    expect(agent_post.fetch(:post_id)).to eql(visible_post.id)
    expect(agent_post).to include(
      status: "ok",
      post_id: mcp_post.fetch("id"),
      username: mcp_post.fetch("username"),
      content: mcp_post.fetch("raw"),
    )
  end

  it "keeps exact selections in request order and excludes invisible and cross-topic posts" do
    other_post = Fabricate(:post)
    arguments = {
      topic_id: topic.id.to_f,
      selection_mode: "post_ids",
      post_ids: [later_post.id, hidden_post.id, other_post.id, visible_post.id].map(&:to_f),
    }

    mcp = call_mcp_tool("discourse_read_topic_posts", arguments)
    agent = call_agent_tool("discourse_read_topic", arguments)

    expect(mcp.fetch("posts").pluck("id")).to eq([later_post.id, visible_post.id])
    expect(agent.fetch(:posts).pluck(:id)).to eq(mcp.fetch("posts").pluck("id"))
    expect(agent.fetch(:posts).last).to include(raw: visible_post.raw)
    expect(agent.fetch(:meta)).to include(selected: 4, returned: 2)
  end

  it "returns the same visible direct replies through both entry points" do
    hidden_reply = Fabricate(:post, topic:, hidden: true)
    PostReply.create!(post: visible_post, reply: hidden_reply)
    PostReply.create!(post: visible_post, reply: later_post)
    arguments = { post_id: visible_post.id.to_f, mode: "direct_replies" }

    mcp = call_mcp_tool("discourse_get_post_replies", arguments)
    agent = call_agent_tool("discourse_get_post_replies", arguments)

    expect(mcp.fetch("posts").pluck("id")).to eq([later_post.id])
    expect(agent.fetch(:posts).sole).to include(id: later_post.id, raw: later_post.raw)
    expect(agent.fetch(:meta)).to include(returned: 1, page_was_full: false)

    next_page = arguments.merge(after_post_number: later_post.post_number.to_f)
    expect(call_mcp_tool("discourse_get_post_replies", next_page).fetch("posts")).to be_empty
    expect(call_agent_tool("discourse_get_post_replies", next_page).fetch(:posts)).to be_empty
  end

  it "uses private read permissions only in a PM for the requester and the agent" do
    category = Fabricate(:private_category, group:)
    root = Fabricate(:post, topic: Fabricate(:topic, category:))
    reply = Fabricate(:post, topic: root.topic)
    PostReply.create!(post: root, reply:)

    direct_message = Fabricate(:private_message_topic, user:, recipient: Discourse.system_user)
    private_context =
      DiscourseAi::Agents::BotContext.new(topic: direct_message, user:, guardian: user.guardian)
    selection = { topic_id: root.topic_id, selection_mode: "post_ids", post_ids: [reply.id] }
    replies = { post_id: root.id, mode: "direct_replies" }

    expect(
      call_agent_tool("discourse_read_topic", selection, context: private_context).fetch(
        :posts,
      ).sole,
    ).to include(id: reply.id)
    expect(
      call_agent_tool("discourse_get_post_replies", replies, context: private_context).fetch(
        :posts,
      ).sole,
    ).to include(id: reply.id)

    direct_message.allowed_users << Fabricate(:user)
    expect(call_agent_tool("discourse_read_topic", selection, context: private_context)).to eq(
      topic_id: root.topic_id,
      description: "Topic not found",
    )
    expect(call_agent_tool("discourse_get_post_replies", replies, context: private_context)).to eq(
      status: "not_found",
      post_id: root.id,
    )
  end

  it "pages the latest post feed before projecting replies" do
    SiteSetting.content_localization_enabled = true
    user.user_option.update!(automatically_translate: true, understood_languages: [])
    later_post.update!(locale: "ja")
    Fabricate(
      :post_localization,
      post: later_post,
      locale: "en",
      cooked: "<p>Translated feed reply</p>",
    )
    draft = Fabricate(:topic, category: topic.category)
    Fabricate(:post, topic: draft)
    Fabricate(:shared_draft, topic: draft)
    outside = Fabricate(:private_message_post, recipient: user)
    arguments = { before_post_id: outside.id + 1, replies_only: true, limit: 2.0 }

    mcp = call_mcp_tool("discourse_list_latest_posts", arguments)
    agent = call_agent_tool("discourse_list_latest_posts", arguments)

    expect(mcp.fetch("posts").pluck("id")).to eq([later_post.id, visible_post.id])
    expect(agent.fetch(:posts).pluck(:id)).to eq(mcp.fetch("posts").pluck("id"))
    expect(mcp.fetch("posts").first.fetch("excerpt")).to eq("Translated feed reply")
    expect(agent.fetch(:posts).first.fetch(:excerpt)).to eq("Translated feed reply")
    expect(agent.fetch(:meta)).to include(
      next_before_post_id: mcp.dig("meta", "next_before_post_id"),
      page_was_full: true,
    )
  end

  it "returns the same visible daily view totals over the requested range" do
    in_range = Fabricate(:topic_view_stat, topic:, viewed_at: 2.days.ago.to_date)
    Fabricate(:topic_view_stat, topic:, viewed_at: 10.days.ago.to_date)
    arguments = { topic_id: topic.id, from: 3.days.ago.to_date.iso8601 }

    mcp = call_mcp_tool("discourse_get_topic_view_stats", arguments)
    agent = call_agent_tool("discourse_get_topic_view_stats", arguments)

    expect(mcp.fetch("view_stats").sole).to eq(
      "viewed_at" => in_range.viewed_at.iso8601,
      "views" => in_range.anonymous_views + in_range.logged_in_views,
    )
    expect(agent.fetch(:view_stats).sole.stringify_keys).to eq(mcp.fetch("view_stats").sole)
  end

  it "lists the requested number of visible topics above the site's default page size" do
    another = Fabricate(:topic)
    Fabricate(:topic, category: Fabricate(:private_category, group: Fabricate(:group)))

    stub_const(TopicQuery, :DEFAULT_PER_PAGE_COUNT, 1) do
      arguments = { limit: 2 }
      mcp =
        call_mcp_tool("discourse_list_topics", arguments, policy_identifier: "discourse_topic_list")
      agent = call_agent_tool("discourse_list_topics", arguments)

      expect(mcp.fetch("topics").pluck("id")).to contain_exactly(topic.id, another.id)
      expect(agent.fetch(:topics).map { |row| row.slice(:id, :title).stringify_keys }).to eq(
        mcp.fetch("topics").map { |row| row.slice("id", "title") },
      )
    end
  end

  it "returns the same filtered page and has-more marker" do
    another_topic = Fabricate(:topic)
    private_topic =
      Fabricate(:topic, category: Fabricate(:private_category, group: Fabricate(:group)))
    [topic, another_topic].each { |record| Fabricate(:post, topic: record) }
    arguments = { filter: "topic:#{topic.id},#{another_topic.id},#{private_topic.id}", per_page: 1 }

    first_mcp = call_mcp_tool("discourse_filter_topics", arguments)
    first_agent = call_agent_tool("discourse_filter_topics", arguments)
    first_id = first_mcp.fetch("results").sole.fetch("id")
    expect(first_agent.fetch(:results).sole.fetch(:id)).to eq(first_id)
    expect(first_agent.fetch(:meta)).to include(page: 0, has_more: true)

    last_page = arguments.merge(page: 1)
    last_mcp = call_mcp_tool("discourse_filter_topics", last_page)
    last_agent = call_agent_tool("discourse_filter_topics", last_page)
    last_id = last_mcp.fetch("results").sole.fetch("id")
    expect([first_id, last_id]).to contain_exactly(topic.id, another_topic.id)
    expect(last_agent.fetch(:results).sole.fetch(:id)).to eq(last_id)
    expect(last_agent.fetch(:meta)).to include(page: 1, has_more: false)
  end

  it "returns the same keyword topics and paged post evidence" do
    SiteSetting.search_page_size = 1
    SearchIndexer.enable
    earlier_posts = Fabricate.times(4, :post, raw: "parityneedle earlier fixture")
    first_post = Fabricate(:post, raw: "parityneedle first fixture")
    latest_post = Fabricate(:post, raw: "parityneedle latest fixture")
    hidden_topic =
      Fabricate(:topic, category: Fabricate(:private_category, group: Fabricate(:group)))
    restricted_post = Fabricate(:post, topic: hidden_topic, raw: "parityneedle hidden fixture")
    [*earlier_posts, first_post, latest_post, restricted_post].each do |post|
      SearchIndexer.index(post, force: true)
    end
    query = "parityneedle order:latest"
    arguments = { query:, max_results: 6 }

    mcp_topics =
      call_mcp_tool("discourse_search_topics", arguments, policy_identifier: "discourse_search")
    agent_topics = call_agent_tool("discourse_search_topics", arguments)
    expected_ids = [latest_post, first_post, *earlier_posts.reverse].map(&:topic_id)
    expect(agent_topics.fetch(:results).pluck(:id)).to eq(expected_ids)
    expect(agent_topics.fetch(:results).map(&:stringify_keys)).to eq(mcp_topics.fetch("results"))

    mcp_posts = call_mcp_tool("discourse_search_posts", { query:, page: 2 })
    agent_posts = call_agent_tool("discourse_search_posts", { query:, page: 2 })
    expect(agent_posts.fetch(:posts).sole).to include(id: first_post.id)
    expect(agent_posts.fetch(:posts).sole.fetch(:excerpt)).to eq(
      mcp_posts.fetch("posts").sole.fetch("excerpt"),
    )
    expect(agent_posts.fetch(:meta)).to include(has_more: true, page: 2)
  ensure
    SearchIndexer.disable
  end

  it "counts distinct topics when several matching posts share a topic" do
    SearchIndexer.enable
    other_topic = Fabricate(:topic)
    posts = [
      Fabricate(:post, topic:, raw: "likesparity fixture first", like_count: 3),
      Fabricate(:post, topic:, raw: "likesparity fixture second", like_count: 2),
      Fabricate(:post, topic: other_topic, raw: "likesparity fixture other", like_count: 2),
      Fabricate(:post, topic:, raw: "likesparity fixture across partitions", like_count: 1),
    ]
    SiteSetting.search_recent_regular_posts_offset_post_id = posts.last.id
    posts.each { |post| SearchIndexer.index(post, force: true) }
    arguments = { query: "likesparity order:likes", max_results: 2 }

    mcp = call_mcp_tool("discourse_search_topics", arguments, policy_identifier: "discourse_search")
    agent = call_agent_tool("discourse_search_topics", arguments)

    expect(mcp.fetch("results").pluck("id")).to eq([topic.id, other_topic.id])
    expect(agent.fetch(:results).map(&:stringify_keys)).to eq(mcp.fetch("results"))
    expect(agent.fetch(:meta)).to include(has_more: false)

    first_page = arguments.merge(max_results: 1)
    mcp =
      call_mcp_tool("discourse_search_topics", first_page, policy_identifier: "discourse_search")
    agent = call_agent_tool("discourse_search_topics", first_page)
    expect(agent.fetch(:results).sole.fetch(:id)).to eq(topic.id)
    expect(agent.fetch(:meta)).to include(has_more: true)
    expect(mcp.fetch("meta")).to include("has_more" => true)
  ensure
    SearchIndexer.disable
  end

  it "uses a separate opt-in for only the requester's private messages" do
    SearchIndexer.enable
    requester = Fabricate(:admin)
    context_topic =
      Fabricate(:private_message_topic, user: requester, recipient: ai_agent.ensure_user!)
    context =
      DiscourseAi::Agents::BotContext.new(
        topic: context_topic,
        user: requester,
        guardian: requester.guardian,
      )
    own_message =
      Fabricate(
        :private_message_post,
        recipient: requester,
        raw: "privatekeyword fixture for the requester",
      )
    unrelated_message = Fabricate(:private_message_post, raw: "privatekeyword unrelated fixture")
    [own_message, unrelated_message].each { |post| SearchIndexer.index(post, force: true) }
    arguments = { query: "in:all-pms privatekeyword" }

    ai_agent.update!(tools: [["SearchPosts", { "read_private" => true }]])
    expect(call_agent_tool("discourse_search_posts", arguments, context:).fetch(:posts)).to be_empty

    ai_agent.update!(
      tools:
        %w[SearchPosts SearchTopics].map do |tool|
          [tool, { "read_private" => true, "search_private_messages" => true }]
        end,
    )
    expect(
      call_agent_tool("discourse_search_posts", arguments, context:).fetch(:posts).pluck(:id),
    ).to eq([own_message.id])
    expect(
      call_agent_tool("discourse_search_topics", arguments, context:).fetch(:results).pluck(:id),
    ).to eq([own_message.topic_id])
    ai_agent.update!(
      tools:
        ai_agent.tools +
          [["Read", { "read_private" => true }], ["ReadPost", { "read_private" => true }]],
    )
    expect(
      call_agent_tool("read", { topic_id: own_message.topic_id }, context:).fetch(:content),
    ).to include(own_message.raw)

    external_bot = Fabricate(:bot, interactive_bot: true)
    Fabricate(:ai_agent, external_bot: true, user: external_bot)
    context_topic.allowed_users << external_bot

    expect(call_agent_tool("discourse_search_posts", arguments, context:)).to include(
      status: "error",
    )
    expect(call_agent_tool("read", { topic_id: own_message.topic_id }, context:)).to include(
      description: "Topic not found",
    )
    expect(
      call_agent_tool(
        "read_post",
        { topic_id: own_message.topic_id, post_number: own_message.post_number },
        context:,
      ),
    ).to include(status: "not_found")
  ensure
    SearchIndexer.disable
  end

  it "shares category listing while preserving the public Agent response and the old name" do
    parent = Fabricate(:category)
    child = Fabricate(:category, parent_category: parent)
    hidden = Fabricate(:private_category, group: Fabricate(:group))

    mcp =
      call_mcp_tool("discourse_list_categories", {}, policy_identifier: "discourse_category_list")
    agent = call_agent_tool("categories", {})

    expect(mcp.fetch("categories").find { |row| row["id"] == child.id }).to include(
      "parent_category_id" => parent.id,
    )
    expect(agent.fetch(:rows).find { |row| row[-2] == child.id }.last).to eq(parent.id)
    expect(agent.fetch(:rows).pluck(-2)).not_to include(hidden.id)
  end

  it "keeps public tag counts in the legacy Agent response" do
    SiteSetting.tagging_enabled = true
    SiteSetting.include_secure_categories_in_tag_counts = true
    tag = Fabricate(:tag, public_topic_count: 2, staff_topic_count: 5)

    mcp = call_mcp_tool("discourse_list_tags", {}, policy_identifier: "discourse_tag_list")
    agent = call_agent_tool("tags", {})

    expect(mcp.fetch("tags").find { |row| row["id"] == tag.id }).to include(
      "name" => tag.name,
      "topic_count" => 5,
    )
    expect(agent.fetch(:rows)).to include([tag.name, 2])
  end

  it "looks up the same user profile and summary through both surfaces" do
    SiteSetting.hide_user_profiles_from_public = false
    profile = Fabricate(:user, trust_level: TrustLevel[2])
    profile_topic = Fabricate(:topic, user: profile)
    Fabricate(:post, topic: profile_topic, user: profile)
    badge = Fabricate(:user_badge, user: profile).badge
    arguments = { username: profile.username }
    mcp = call_mcp_tool("discourse_get_user", arguments)
    agent = call_agent_tool("discourse_get_user", arguments)
    expect(agent).to include(id: mcp.fetch("id"), username: profile.username)

    mcp_summary = call_mcp_tool("discourse_get_user_summary", arguments)
    agent_summary = call_agent_tool("discourse_get_user_summary", arguments)
    expect(agent_summary.fetch(:username)).to eq(profile.username)
    expect(agent_summary.fetch(:user_summary)).to include(
      topic_count: mcp_summary.fetch("topic_count"),
      post_count: mcp_summary.fetch("post_count"),
    )
    expect(mcp_summary.fetch("top_topics").sole).to include("id" => profile_topic.id)
    expect(agent_summary.fetch(:topics).sole).to include(id: profile_topic.id)
    expect(agent_summary.fetch(:badges).pluck(:id)).to include(badge.id)

    SiteSetting.hide_user_profiles_from_public = true
    expect(call_agent_tool("discourse_get_user_summary", arguments)).to include(status: "not_found")

    SiteSetting.show_inactive_accounts = false
    profile.update!(active: false)
    expect(UserProfileReadQuery.find(username: profile.username, guardian: user.guardian)).to be_nil
  end

  it "pages through visible user activity without returning private message posts" do
    SiteSetting.hide_user_profiles_from_public = false
    profile = Fabricate(:user, trust_level: TrustLevel[2])
    first = Fabricate(:post, topic:, user: profile, created_at: 2.minutes.ago)
    latest = Fabricate(:post, topic:, user: profile, created_at: 1.minute.ago)
    private_post = Fabricate(:private_message_post, user: profile, recipient: user)
    [first, latest, private_post].each do |post|
      UserAction.create!(
        action_type: UserAction::REPLY,
        user: profile,
        acting_user: profile,
        target_topic: post.topic,
        target_post: post,
        created_at: post.created_at,
      )
    end

    [latest, first].each_with_index do |post, page|
      arguments = { username: profile.username, page:, limit: 1 }
      mcp = call_mcp_tool("discourse_list_user_posts", arguments)
      agent = call_agent_tool("discourse_list_user_posts", arguments)

      expect(mcp.fetch("posts").sole).to include("id" => post.id, "topic_id" => topic.id)
      expect(agent.fetch(:posts).sole).to include(id: post.id, topic_id: topic.id)
      expect(agent.fetch(:meta)).to include(has_more: page.zero?)
      expect(agent.fetch(:meta).fetch(:has_more)).to eq(mcp.dig("meta", "has_more"))
    end
  end

  it "checks category visibility before paging through a user's posts" do
    SiteSetting.suppress_secured_categories_from_admin = true
    requester = Fabricate(:admin)
    group.add(requester)
    context_topic =
      Fabricate(:private_message_topic, user: requester, recipient: Discourse.system_user)
    context =
      DiscourseAi::Agents::BotContext.new(
        topic: context_topic,
        user: requester,
        guardian: requester.guardian,
      )
    ai_agent.update!(tools: [["ListUserPosts", { "read_private" => true }]])

    author = Fabricate(:user)
    visible = Fabricate(:post, user: author)
    category = Fabricate(:private_category, group: Fabricate(:group))
    restricted = Fabricate(:post, user: author, topic: Fabricate(:topic, category:))
    [visible, restricted].each do |post|
      UserAction.create!(
        action_type: UserAction::REPLY,
        user: author,
        acting_user: author,
        target_topic: post.topic,
        target_post: post,
        created_at: post.created_at,
      )
    end

    arguments = { username: author.username, limit: 1 }
    mcp = call_mcp_tool("discourse_list_user_posts", arguments, actor: requester)
    agent = call_agent_tool("discourse_list_user_posts", arguments, context:)

    expect(mcp.fetch("posts").sole.fetch("id")).to eq(visible.id)
    expect(agent.fetch(:posts).sole.fetch(:id)).to eq(visible.id)
    expect(agent.fetch(:meta)).to include(has_more: false)
    expect(mcp.fetch("meta")).to include("has_more" => false)
  end

  it "returns the same ranked user directory entries and continuation" do
    SiteSetting.hide_user_profiles_from_public = false
    first = Fabricate(:user)
    second = Fabricate(:user)
    period_type = DirectoryItem.period_types[:all]
    counters = { likes_given: 0, topics_entered: 0, topic_count: 0, post_count: 0 }
    DirectoryItem.create!(period_type:, user: first, likes_received: 9, **counters)
    DirectoryItem.create!(period_type:, user: second, likes_received: 3, **counters)
    arguments = { period: "all", order: "likes_received", limit: 1 }

    mcp = call_mcp_tool("discourse_list_directory_items", arguments)
    agent = call_agent_tool("discourse_list_directory_items", arguments)

    expect(mcp.fetch("directory_items").sole).to include("id" => first.id, "likes_received" => 9)
    expect(agent.fetch(:directory_items).sole).to include(id: first.id, likes_received: 9)
    expect(agent.fetch(:meta)).to include(total: 2, has_more: true)
    expect(mcp.fetch("meta")).to include("total" => 2, "next_page" => 1)

    stub_const(DirectoryItemsQuery, :PAGE_LIMIT, 0) do
      expect(call_agent_tool("discourse_list_directory_items", arguments).fetch(:meta)).to include(
        has_more: false,
      )
      expect(call_mcp_tool("discourse_list_directory_items", arguments).fetch("meta")).to include(
        "has_more" => false,
        "next_page" => nil,
      )
    end

    SiteSetting.hide_user_profiles_from_public = true
    expect(call_agent_tool("discourse_list_directory_items", arguments)).to include(
      error: I18n.t("invalid_access"),
    )
    expect(
      call_mcp_tool("discourse_list_directory_items", arguments).fetch("directory_items").sole,
    ).to include("id" => first.id)
  end

  it "lists the requester's most recent bookmark only in a private conversation" do
    ai_agent.update!(tools: [["ListBookmarks", { "read_private" => true }]])
    conversation = Fabricate(:private_message_topic, user:, recipient: Discourse.system_user)
    context =
      DiscourseAi::Agents::BotContext.new(topic: conversation, user:, guardian: user.guardian)
    Fabricate(:bookmark, user:, pinned: true, updated_at: 2.hours.ago)
    bookmark = Fabricate(:bookmark, user:, updated_at: 1.hour.ago)
    Fabricate(:bookmark)
    arguments = { limit: 1 }

    mcp =
      call_mcp_tool(
        "discourse_list_bookmarks",
        arguments,
        policy_identifier: "discourse_bookmark_list",
      )
    agent = call_agent_tool("discourse_list_bookmarks", arguments, context:)
    expect(mcp.fetch("bookmarks").sole.fetch("id")).to eq(bookmark.id)
    expect(agent.deep_stringify_keys).to eq(mcp)

    conversation.allowed_users << Fabricate(:user)
    expect(call_agent_tool("discourse_list_bookmarks", arguments, context:)).to include(
      status: "error",
    )
  end

  it "includes the requester's visible chat bookmarks only with the chat read scope" do
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
    bookmarkables =
      Bookmark.registered_bookmarkables | [RegisteredBookmarkable.new(Chat::MessageBookmarkable)]
    Bookmark.stubs(:registered_bookmarkables).returns(bookmarkables)
    McpGroupScope.create!(group:, scope: "chat:read")
    channel = Fabricate(:category_channel)
    channel.add(user)
    message = Fabricate(:chat_message, chat_channel: channel)
    chat_bookmark = Fabricate(:bookmark, user:, bookmarkable: message)
    forum_bookmark = Fabricate(:bookmark, user:)
    name = "discourse_list_bookmarks"
    policy_identifier = "discourse_bookmark_list"

    expect(call_mcp_tool(name, {}, policy_identifier:).fetch("bookmarks").pluck("id")).to eq(
      [forum_bookmark.id],
    )
    result =
      call_mcp_tool(
        name,
        {},
        policy_identifier:,
        scopes: [DiscourseMcp::INITIAL_SCOPE, "mcp:content:read", "chat:read"],
      )
    expect(result.fetch("bookmarks").pluck("id")).to contain_exactly(
      forum_bookmark.id,
      chat_bookmark.id,
    )
  end

  it "pages the same public activity through both tools even when newer activity is private" do
    ai_agent.update!(tools: [["ListUserActions", { "read_private" => true }]])
    conversation = Fabricate(:private_message_topic, user:, recipient: Discourse.system_user)
    context =
      DiscourseAi::Agents::BotContext.new(topic: conversation, user:, guardian: user.guardian)
    public_posts = Fabricate.times(2, :post, user:)
    posts = [*public_posts, Fabricate(:private_message_post, user:)]
    posts.each_with_index do |post, index|
      UserAction.create!(
        user:,
        acting_user: user,
        target_post: post,
        target_topic: post.topic,
        action_type: UserAction::REPLY,
        created_at: (3 - index).hours.ago,
      )
    end
    arguments = { username: user.username, action_types: ["replies"], limit: 1 }

    mcp = call_mcp_tool("discourse_list_user_actions", arguments)
    agent = call_agent_tool("discourse_list_user_actions", arguments, context:).deep_stringify_keys
    expect(mcp.fetch("actions").sole.fetch("post_id")).to eq(public_posts.last.id)
    expect(agent.fetch("actions").sole.fetch("post_id")).to eq(public_posts.last.id)
    expect(agent.fetch("meta")).to eq(mcp.fetch("meta"))
    expect(agent.fetch("meta")).to include("has_more" => true, "next_offset" => 1)
  end

  it "shares review queue visibility and requires a human Agent requester" do
    ai_agent.update!(tools: ["GetReviewQueueCount"])
    staff = Fabricate(:admin)
    group.add(staff)
    McpGroupScope.create!(group:, scope: "mcp:moderation:read")
    Fabricate(:reviewable_flagged_post, score: 100)
    private_post = Fabricate(:private_message_post)
    Fabricate(:reviewable_flagged_post, score: 100, target: private_post, topic: private_post.topic)
    Fabricate(
      :reviewable_queued_post_topic,
      payload: {
        title: "Synthetic queued message",
        raw: "Synthetic message",
        archetype: Archetype.private_message,
      },
    )

    system = Discourse.system_user
    conversation = Fabricate(:private_message_topic, user: staff, recipient: system)
    human_context =
      DiscourseAi::Agents::BotContext.new(
        topic: conversation,
        user: staff,
        guardian: staff.guardian,
      )
    mcp =
      call_mcp_tool(
        "discourse_get_review_queue_count",
        {},
        actor: staff,
        scopes: [DiscourseMcp::INITIAL_SCOPE, DiscourseMcp::Scopes::MODERATION_READ],
      )
    expect(mcp.fetch("count")).to eq(1)
    expect(
      call_agent_tool("discourse_get_review_queue_count", {}, context: human_context),
    ).to include(count: mcp.fetch("count"))

    bot_conversation = Fabricate(:private_message_topic, user: system, recipient: Fabricate(:bot))
    system_context = DiscourseAi::Agents::BotContext.new(topic: bot_conversation, user: system)
    expect(
      call_agent_tool("discourse_get_review_queue_count", {}, context: system_context),
    ).to include(status: "error")
  end

  it "hides post revisions in categories suppressed for administrators" do
    staff = Fabricate(:admin)
    category = Fabricate(:private_category, group:)
    hidden_post = Fabricate(:post, topic: Fabricate(:topic, category:))
    hidden_post.revise(
      Discourse.system_user,
      { raw: "Revised content for moderation" },
      force_new_version: true,
    )
    conversation = Fabricate(:private_message_topic, user: staff, recipient: Discourse.system_user)
    context = DiscourseAi::Agents::BotContext.new(topic: conversation, user: staff)
    ai_agent.update!(tools: ["GetPostRevision"])
    arguments = { post_id: hidden_post.id }

    expect(call_agent_tool("discourse_get_post_revision", arguments, context:)).to include(
      post_id: hidden_post.id,
    )

    SiteSetting.suppress_secured_categories_from_admin = true
    expect(call_agent_tool("discourse_get_post_revision", arguments, context:)).to include(
      error: I18n.t("mcp.errors.post_not_found"),
    )
  end

  it "rejects review queue topic offsets outside the database range" do
    staff = Fabricate(:admin)
    conversation = Fabricate(:private_message_topic, user: staff, recipient: Discourse.system_user)
    context = DiscourseAi::Agents::BotContext.new(topic: conversation, user: staff)
    ai_agent.update!(tools: ["ListReviewableTopics"])

    expect(
      call_agent_tool("discourse_list_reviewable_topics", { offset: 2**63 }, context:),
    ).to include(error: I18n.t("discourse_ai.ai_bot.moderation_read.invalid_page"))
  end

  it "lets an administrator read built-in Data Explorer queries through the Agent" do
    SiteSetting.data_explorer_enabled = true
    staff = Fabricate(:admin)
    group.add(staff)
    scope = DiscourseDataExplorer::McpTools::READ_SCOPE
    McpGroupScope.find_or_create_by!(group:, scope:)
    query = DiscourseDataExplorer::Query.unpersisted_defaults.find { |item| !item.hidden }
    conversation = Fabricate(:private_message_topic, user: staff, recipient: Discourse.system_user)
    context = DiscourseAi::Agents::BotContext.new(topic: conversation, user: staff)
    ai_agent.update!(tools: [["GetQuery", { "read_private" => true }]])

    expect(call_agent_tool("discourse_get_query", { id: query.id }, context:)).to include(
      id: query.id,
      name: query.name,
    )

    call_mcp_tool(
      "discourse_get_query",
      { id: query.id },
      actor: staff,
      scopes: [DiscourseMcp::INITIAL_SCOPE, scope],
      expected_status: 400,
    )
    expect(response.parsed_body.dig("error", "code")).to eq(-32_602)
  end

  it "keeps private signup fields out of an Agent moderation result" do
    staff = Fabricate(:admin)
    applicant = Fabricate(:user)
    field = Fabricate(:user_field)
    private_signup_value = "Applicant-only signup detail"
    applicant.custom_fields["user_field_#{field.id}"] = private_signup_value
    applicant.save_custom_fields
    reviewable =
      Fabricate(
        :reviewable_user,
        created_by: staff,
        target: applicant,
        payload: {
          username: applicant.username,
          email: applicant.email,
        },
      )
    conversation = Fabricate(:private_message_topic, user: staff, recipient: Discourse.system_user)
    context = DiscourseAi::Agents::BotContext.new(topic: conversation, user: staff)
    ai_agent.update!(tools: ["GetReviewable"])

    result = call_agent_tool("discourse_get_reviewable", { reviewable_id: reviewable.id }, context:)

    expect(result[:reviewable]).to include(id: reviewable.id, username: applicant.username)
    expect(result.to_json).not_to include(applicant.email, private_signup_value)
  end

  it "returns queued post content without the original email in Agent moderation results" do
    staff = Fabricate(:admin, refresh_auto_groups: true)
    SiteSetting.view_raw_email_allowed_groups = Group::AUTO_GROUPS[:admins]
    raw_email =
      "From: sender@example.com

This is the original email."
    reviewable =
      Fabricate(
        :reviewable_queued_post,
        payload: {
          raw: "The processed reply",
          raw_email:,
          via_email: true,
        },
      )
    conversation = Fabricate(:private_message_topic, user: staff, recipient: Discourse.system_user)
    context = DiscourseAi::Agents::BotContext.new(topic: conversation, user: staff)
    ai_agent.update!(tools: ["GetReviewable"])

    expect(staff.guardian.can_view_raw_emails?).to eq(true)
    result = call_agent_tool("discourse_get_reviewable", { reviewable_id: reviewable.id }, context:)

    expect(result[:reviewable]).to include(id: reviewable.id)
    expect(result[:reviewable][:payload]).to include("raw" => reviewable.payload["raw"])
    expect(result[:reviewable][:payload]).not_to have_key("raw_email")
  end

  it "excludes flagged chat direct messages when private message inclusion is disabled" do
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
    staff = Fabricate(:admin)
    channel = Fabricate(:direct_message_channel, users: [staff, user])
    message = Fabricate(:chat_message, chat_channel: channel, user:)
    reviewable = Fabricate(:chat_reviewable_message, target: message, created_by: staff)
    conversation = Fabricate(:private_message_topic, user: staff, recipient: Discourse.system_user)
    context = DiscourseAi::Agents::BotContext.new(topic: conversation, user: staff)
    ai_agent.update!(tools: [["GetReviewable", { "include_private_messages" => false }]])

    expect(
      call_agent_tool("discourse_get_reviewable", { reviewable_id: reviewable.id }, context:),
    ).to include(status: "error", error: I18n.t("mcp.errors.reviewable_not_found"))

    ai_agent.update!(tools: [["GetReviewable", { "include_private_messages" => true }]])
    result = call_agent_tool("discourse_get_reviewable", { reviewable_id: reviewable.id }, context:)
    expect(result[:reviewable]).to include(id: reviewable.id)
  end

  it "filters flagged direct-message review mentions from Agent notifications when PMs are disabled" do
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
    staff = Fabricate(:admin)
    channel = Fabricate(:direct_message_channel, users: [staff, user])
    message = Fabricate(:chat_message, chat_channel: channel, user:)
    reviewable = Fabricate(:chat_reviewable_message, target: message, created_by: staff)
    ReviewableNote.create!(reviewable:, user:, content: "@#{staff.username} please review")
    conversation = Fabricate(:private_message_topic, user: staff, recipient: Discourse.system_user)
    context = DiscourseAi::Agents::BotContext.new(topic: conversation, user: staff)
    options = { "read_private" => true, "include_chat" => true, "include_moderation" => true }
    ai_agent.update!(tools: [["ListNotifications", options]])
    result = call_agent_tool("discourse_list_notifications", {}, context:)
    expect(result[:notifications]).to be_empty

    ai_agent.update!(
      tools: [["ListNotifications", options.merge("include_private_messages" => true)]],
    )
    result = call_agent_tool("discourse_list_notifications", {}, context:)
    expect(result[:notifications].sole.dig(:data, :reviewable_id)).to eq(reviewable.id)
  end

  it "keeps Chat DM approvals out of the MCP queue without the Chat scope" do
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
    staff = Fabricate(:admin)
    group.add(staff)
    scopes = %w[mcp:profile:read mcp:moderation:read mcp:private-messages:read]
    (scopes + ["chat:read"]).each { |scope| McpGroupScope.find_or_create_by!(group:, scope:) }
    channel = Fabricate(:direct_message_channel, users: [staff, user])
    message = Fabricate(:chat_message, chat_channel: channel, user:)
    action =
      AiToolAction.create!(
        tool_name: "create_post",
        bot_user_id: Discourse.system_user.id,
        ai_agent:,
        tool_parameters: {
          raw: "A proposed reply for review",
        },
      )
    approval =
      ReviewableAiToolAction.needs_review!(
        target: action,
        created_by: Discourse.system_user,
        reviewable_by_moderator: true,
        payload: {
          chat_message_id: message.id,
        },
      )
    approval.add_score(
      Discourse.system_user,
      ReviewableScore.types[:needs_approval],
      force_review: true,
    )

    list = call_mcp_tool("discourse_list_reviewables", {}, actor: staff, scopes:)
    expect(list.fetch("reviewables").pluck("id")).not_to include(approval.id)

    approved_result =
      call_mcp_tool(
        "discourse_get_reviewable",
        { reviewable_id: approval.id },
        actor: staff,
        scopes: scopes + ["chat:read"],
      )
    expect(approved_result.dig("reviewable", "id")).to eq(approval.id)
  end

  it "requires the Chat scope for both listing and reading an approval from a public channel" do
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
    staff = Fabricate(:admin)
    group.add(staff)
    scopes = %w[mcp:profile:read mcp:moderation:read mcp:private-messages:read]
    (scopes + ["chat:read"]).each { |scope| McpGroupScope.find_or_create_by!(group:, scope:) }
    source = Fabricate(:chat_message, chat_channel: Fabricate(:category_channel), user: staff)
    action =
      AiToolAction.create!(
        tool_name: "create_post",
        bot_user_id: Discourse.system_user.id,
        ai_agent:,
        tool_parameters: {
          raw: "A proposed reply for review",
        },
      )
    approval =
      ReviewableAiToolAction.needs_review!(
        target: action,
        created_by: Discourse.system_user,
        reviewable_by_moderator: true,
        payload: {
          chat_message_id: source.id,
        },
      )
    approval.add_score(
      Discourse.system_user,
      ReviewableScore.types[:needs_approval],
      force_review: true,
    )

    list = call_mcp_tool("discourse_list_reviewables", {}, actor: staff, scopes:)
    expect(list.fetch("reviewables").pluck("id")).not_to include(approval.id)

    lookup = { reviewable_id: approval.id }
    call_mcp_tool("discourse_get_reviewable", lookup, actor: staff, scopes:, expected_status: 403)
    expect(response.parsed_body.dig("error", "data", "required_scopes")).to eq(["chat:read"])

    scopes += ["chat:read"]
    list = call_mcp_tool("discourse_list_reviewables", {}, actor: staff, scopes:)
    expect(list.fetch("reviewables").pluck("id")).to include(approval.id)
    detail = call_mcp_tool("discourse_get_reviewable", lookup, actor: staff, scopes:)
    expect(detail.dig("reviewable", "id")).to eq(approval.id)
  end

  it "hides historical Chat reviewables from both moderation tools when Chat is disabled" do
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
    staff = Fabricate(:admin)
    group.add(staff)
    scopes = %w[mcp:profile:read mcp:moderation:read mcp:private-messages:read chat:read]
    scopes.each { |scope| McpGroupScope.find_or_create_by!(group:, scope:) }
    channel = Fabricate(:direct_message_channel, users: [staff, user])
    message = Fabricate(:chat_message, chat_channel: channel, user:)
    reviewable =
      ReviewableAiChatMessage.needs_review!(
        target: message,
        created_by: staff,
        reviewable_by_moderator: true,
        payload: {
          message_cooked: message.cooked,
        },
      )
    reviewable.add_score(staff, ReviewableScore.types[:needs_approval], force_review: true)
    conversation = Fabricate(:private_message_topic, user: staff, recipient: Discourse.system_user)
    context = DiscourseAi::Agents::BotContext.new(topic: conversation, user: staff)
    ai_agent.update!(tools: [["GetReviewable", { "include_private_messages" => true }]])

    list = call_mcp_tool("discourse_list_reviewables", {}, actor: staff, scopes:)
    expect(list.fetch("reviewables").pluck("id")).to include(reviewable.id)
    lookup = { reviewable_id: reviewable.id }
    expect(
      call_agent_tool("discourse_get_reviewable", lookup, context:).dig(:reviewable, :id),
    ).to eq(reviewable.id)

    SiteSetting.chat_enabled = false

    list = call_mcp_tool("discourse_list_reviewables", {}, actor: staff, scopes:)
    expect(list.fetch("reviewables").pluck("id")).not_to include(reviewable.id)
    expect(call_agent_tool("discourse_get_reviewable", lookup, context:)).to include(
      status: "error",
    )
  end

  it "requires an Agent to opt into each direct message capability" do
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
    McpGroupScope.create!(group:, scope: "chat:read")
    channel = Fabricate(:direct_message_channel, users: [user, Fabricate(:user)])
    message =
      Fabricate(:chat_message, chat_channel: channel, user:, message: "Synthetic chat message")
    conversation = Fabricate(:private_message_topic, user:, recipient: Discourse.system_user)
    context =
      DiscourseAi::Agents::BotContext.new(topic: conversation, user:, guardian: user.guardian)
    arguments = { channel_id: channel.id, page_size: 1 }

    ai_agent.update!(tools: [["GetChatMessages", { "read_private" => true }]])
    expect(call_agent_tool("discourse_get_chat_messages", arguments, context:)).to include(
      status: "error",
    )

    ai_agent.update!(
      tools: [
        ["GetChatMessages", { "read_private" => true, "include_direct_messages" => true }],
        "CreateChatMessage",
      ],
    )
    native = nil
    expect {
      native = call_agent_tool("discourse_get_chat_messages", arguments, context:)
    }.not_to change {
      [
        channel.membership_for(user).last_viewed_at,
        user.reload.custom_fields[Chat::LAST_CHAT_CHANNEL_ID],
      ]
    }
    mcp =
      call_mcp_tool(
        "discourse_get_chat_messages",
        arguments,
        scopes: [DiscourseMcp::INITIAL_SCOPE, "chat:read"],
      )
    expect(mcp.fetch("messages").sole.fetch("id")).to eq(message.id)
    expect(native.deep_stringify_keys).to eq(mcp)

    write_arguments = { channel_id: channel.id, message: "Synthetic chat reply" }
    expect(call_agent_tool("discourse_create_chat_message", write_arguments, context:)).to include(
      status: "error",
    )
    draft = Fabricate(:chat_draft, user:, chat_channel: channel)
    ai_agent.update!(tools: [["CreateChatMessage", { "include_direct_messages" => true }]])
    written = call_agent_tool("discourse_create_chat_message", write_arguments, context:)
    expect(channel.chat_messages.find(written.fetch(:id))).to have_attributes(
      user_id: user.id,
      message: write_arguments[:message],
    )
    expect(Chat::Draft.exists?(draft.id)).to eq(true)

    McpGroupScope.create!(group:, scope: "chat:write")
    mcp_message = "A separate MCP reply"
    mcp =
      call_mcp_tool(
        "discourse_create_chat_message",
        write_arguments.merge(message: mcp_message),
        policy_identifier: "chat_message_create",
        scopes: [DiscourseMcp::INITIAL_SCOPE, "chat:write"],
      )
    expect(channel.chat_messages.find(mcp.fetch("id")).message).to eq(mcp_message)
    expect(Chat::Draft.exists?(draft.id)).to eq(true)
  end

  it "fills a centered Chat page when its locator is a thread-only message" do
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
    McpGroupScope.find_or_create_by!(group:, scope: "chat:read")
    channel = Fabricate(:category_channel, threading_enabled: true)
    anchor = Fabricate(:chat_message, chat_channel: channel, created_at: 3.minutes.ago)
    thread = Fabricate(:chat_thread, channel:, original_message: anchor)
    locator = Fabricate(:chat_message, chat_channel: channel, thread:, created_at: 2.minutes.ago)
    Fabricate(:chat_message, chat_channel: channel, created_at: 1.minute.ago)
    pm = Fabricate(:private_message_topic, user:, recipient: Discourse.system_user)
    context = DiscourseAi::Agents::BotContext.new(topic: pm, user:)
    ai_agent.update!(tools: [["GetChatMessages", { "read_private" => true }]])
    arguments = { channel_id: channel.id, target_message_id: locator.id, page_size: 1 }

    agent = call_agent_tool("discourse_get_chat_messages", arguments, context:)
    mcp =
      call_mcp_tool(
        "discourse_get_chat_messages",
        arguments,
        scopes: [DiscourseMcp::INITIAL_SCOPE, "chat:read"],
      )

    expect(agent.fetch(:messages).pluck(:id)).to eq([anchor.id])
    expect(mcp.fetch("messages").pluck("id")).to eq([anchor.id])
  end

  it "marks deleted chat messages in moderator Agent reads" do
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
    moderator = Fabricate(:moderator)
    channel = Fabricate(:category_channel)
    message = Fabricate(:chat_message, chat_channel: channel)
    message.trash!
    conversation =
      Fabricate(:private_message_topic, user: moderator, recipient: Discourse.system_user)
    context = DiscourseAi::Agents::BotContext.new(topic: conversation, user: moderator)
    ai_agent.update!(tools: [["GetChatMessages", { "read_private" => true }]])

    result = call_agent_tool("discourse_get_chat_messages", { channel_id: channel.id }, context:)

    expect(result.fetch(:messages).sole).to include(
      id: message.id,
      deleted_at: message.deleted_at.iso8601,
    )
  end

  def call_mcp_tool(
    name,
    arguments,
    policy_identifier: name,
    actor: user,
    scopes: %w[mcp:profile:read mcp:content:read],
    expected_status: 200
  )
    McpPrimitive.find_or_create_by!(kind: "tool", identifier: policy_identifier).update!(
      enabled: true,
    )
    client =
      McpOauthClient.create!(
        client_id: SecureRandom.hex,
        name: "Reader parity test client",
        registration_type: "pre_registered",
        trust_state: "approved",
        redirect_uris: ["http://127.0.0.1/callback"],
      )
    authorization =
      DiscourseMcp::OAuth::AuthorizationGrant.create!(
        user: actor,
        client:,
        redirect_uri: client.redirect_uris.first,
        requested_scopes: scopes,
      )
    token = McpOauthAccessToken.issue!(authorization:)
    post "/mcp",
         params: {
           jsonrpc: "2.0",
           id: 1,
           method: "tools/call",
           params: {
             name:,
             arguments:,
           },
         }.to_json,
         headers: {
           "HTTP_AUTHORIZATION" => "Bearer #{token}",
           "CONTENT_TYPE" => "application/json",
           "HTTP_ACCEPT" => "application/json, text/event-stream",
           "HTTP_MCP_PROTOCOL_VERSION" => DiscourseMcp::LEGACY_PROTOCOL_VERSION,
         }

    expect(response.status).to eq(expected_status), response.body
    response.parsed_body.fetch("result").fetch("structuredContent") if expected_status == 200
  end

  def call_agent_tool(name, arguments, context: nil)
    context ||= DiscourseAi::Agents::BotContext.new(user:, guardian: user.guardian)
    call = DiscourseAi::Completions::ToolCall.new(id: "read-1", name:, parameters: arguments)
    llm = DiscourseAi::Completions::Llm.proxy(llm_model)
    ai_agent.class_instance.new.find_tool(call, bot_user: ai_agent.user, llm:, context:).invoke
  end
end
