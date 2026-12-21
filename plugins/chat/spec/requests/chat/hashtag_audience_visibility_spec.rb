# frozen_string_literal: true

RSpec.describe "Chat destination audience hashtag visibility" do
  fab!(:admin)
  fab!(:member) { Fabricate(:user, trust_level: TrustLevel[1], refresh_auto_groups: true) }
  fab!(:public_category) { Fabricate(:category, name: "General", slug: "general-pub") }
  fab!(:restricted_group, :group)
  fab!(:restricted_category) do
    Fabricate(
      :private_category,
      group: restricted_group,
      name: "Confidential Merger",
      slug: "confidential-merger",
    )
  end
  fab!(:other_group, :group)
  fab!(:other_restricted_category) do
    Fabricate(:private_category, group: other_group, name: "Other Secret", slug: "other-secret")
  end
  fab!(:public_channel) do
    Fabricate(
      :category_channel,
      chatable: public_category,
      name: "Public Chat",
      slug: "public-chat",
    )
  end
  fab!(:private_channel) do
    Fabricate(
      :category_channel,
      chatable: restricted_category,
      name: "Exec Chat",
      slug: "exec-chat",
    )
  end

  before do
    SiteSetting.chat_enabled = true
    SiteSetting.enable_public_channels = true
    SiteSetting.tagging_enabled = true
  end

  it "keeps restricted categories, hidden tags, and private channels raw in automated system chat messages to public channels" do
    hidden_tag = Fabricate(:tag, name: "staff-only-tag")
    Fabricate(:tag_group, permissions: { "staff" => 1 }, tags: [hidden_tag])

    result =
      Chat::CreateMessage.call(
        guardian: Discourse.system_user.guardian,
        params: {
          chat_channel_id: public_channel.id,
          message:
            "Checking ##{public_category.slug} ##{public_channel.slug} ##{restricted_category.slug} ##{hidden_tag.name} ##{private_channel.slug}",
        },
      )
    message = result.message_instance

    expect(message.cooked).to include(public_category.name, public_channel.name)
    expect(message.cooked).to include(
      %(<span class="hashtag-raw">##{restricted_category.slug}</span>),
      %(<span class="hashtag-raw">##{hidden_tag.name}</span>),
      %(<span class="hashtag-raw">##{private_channel.slug}</span>),
    )
    expect(message.cooked).not_to include(
      restricted_category.name,
      %(data-slug="#{hidden_tag.name}"),
      private_channel.name,
    )

    message.rebake!
    expect(message.reload.cooked).not_to include(
      restricted_category.name,
      %(data-slug="#{hidden_tag.name}"),
      private_channel.name,
    )
  end

  it "keeps restricted category hashtags raw in incoming webhook chat messages" do
    webhook = Fabricate(:incoming_chat_webhook, chat_channel: public_channel)

    post "/chat/hooks/#{webhook.key}.json",
         params: {
           text: "Alert for ##{public_category.slug} and ##{restricted_category.slug}",
         }

    expect(response.status).to eq(200)
    message = Chat::Message.last
    expect(message.cooked).to include(public_category.name)
    expect(message.cooked).not_to include(restricted_category.name)
  end

  it "allows matching restricted hashtags inside private channels while hiding other restricted categories" do
    result =
      Chat::CreateMessage.call(
        guardian: Discourse.system_user.guardian,
        params: {
          chat_channel_id: private_channel.id,
          message:
            "Inside private: ##{restricted_category.slug} ##{private_channel.slug} ##{other_restricted_category.slug}",
        },
      )
    message = result.message_instance

    expect(message.cooked).to include(restricted_category.name, private_channel.name)
    expect(message.cooked).not_to include(other_restricted_category.name)
  end

  it "intersects participant permissions inside direct message channels" do
    dm_channel = Fabricate(:direct_message_channel, users: [admin, member])
    result =
      Chat::CreateMessage.call(
        guardian: admin.guardian,
        params: {
          chat_channel_id: dm_channel.id,
          message: "DM check ##{public_category.slug} ##{restricted_category.slug}",
        },
      )

    expect(result.message_instance.cooked).to include(public_category.name)
    expect(result.message_instance.cooked).not_to include(restricted_category.name)

    restricted_group.add(member)
    result_allowed =
      Chat::CreateMessage.call(
        guardian: admin.guardian,
        params: {
          chat_channel_id: dm_channel.id,
          message: "DM allowed ##{restricted_category.slug} ##{other_restricted_category.slug}",
        },
      )

    expect(result_allowed.message_instance.cooked).to include(restricted_category.name)
    expect(result_allowed.message_instance.cooked).not_to include(other_restricted_category.name)
  end

  it "keeps restricted categories, hidden tags, and private channels raw in archived chat transcripts posted to public topics" do
    hidden_tag = Fabricate(:tag, name: "hidden-transcript-tag")
    Fabricate(:tag_group, permissions: { "staff" => 1 }, tags: [hidden_tag])
    public_channel.add(member)

    src_msg =
      Chat::CreateMessage.call(
        guardian: member.guardian,
        params: {
          chat_channel_id: public_channel.id,
          message:
            "Transcript ##{public_category.slug} ##{restricted_category.slug} ##{hidden_tag.name} ##{private_channel.slug}",
        },
      ).message_instance

    transcript_raw =
      Chat::TranscriptService.new(
        public_channel,
        admin,
        messages_or_ids: [src_msg.id],
      ).generate_markdown

    archive_post = create_post(user: admin, category: public_category, raw: transcript_raw)

    expect(archive_post.cooked).to include(public_category.name)
    expect(archive_post.cooked).to include(
      %(<span class="hashtag-raw">##{restricted_category.slug}</span>),
      %(<span class="hashtag-raw">##{hidden_tag.name}</span>),
      %(<span class="hashtag-raw">##{private_channel.slug}</span>),
    )
    expect(archive_post.cooked).not_to include(
      restricted_category.name,
      %(data-slug="#{hidden_tag.name}"),
      private_channel.name,
    )
  end

  it "hides all chat channels in public topics when chat_allowed_groups is restricted to staff" do
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:staff].to_s

    post =
      create_post(
        user: admin,
        category: public_category,
        raw: "Check ##{public_channel.slug}::channel",
      )

    expect(post.cooked).not_to include(public_channel.name)
    expect(post.cooked).to include("hashtag-raw")
  end

  it "does not expose public channels to real anonymous guardians when anonymous chat access is disabled" do
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:trust_level_0].to_s
    expect(Chat.anonymous_public_channel_access_allowed?).to eq(false)
    anon_guardian = Guardian.new(nil)

    expect(Chat::ChannelFetcher.allowed_categories(anon_guardian)).to be_empty
    expect(Chat::ChannelHashtagDataSource.lookup(anon_guardian, [public_channel.slug])).to be_empty
  end

  it "resolves a restricted channel's own hashtag even when chat_allowed_groups requires a higher trust level" do
    SiteSetting.chat_allowed_groups = [
      Group::AUTO_GROUPS[:admins],
      Group::AUTO_GROUPS[:moderators],
      Group::AUTO_GROUPS[:trust_level_1],
    ].join("|")
    tl1_member =
      Fabricate(
        :user,
        trust_level: TrustLevel[1],
        groups: [restricted_group],
        refresh_auto_groups: true,
      )
    private_channel.add(tl1_member)

    message =
      Chat::CreateMessage.call(
        guardian: tl1_member.guardian,
        params: {
          chat_channel_id: private_channel.id,
          message: "See ##{private_channel.slug}::channel",
        },
      ).message_instance

    expect(message.cooked).to include(private_channel.name, %(data-type="channel"))
  end
end
