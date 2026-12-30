# frozen_string_literal: true

RSpec.describe PresenceController do
  describe "#get" do
    fab!(:whisperers_group, :group)
    fab!(:private_group, :group)

    fab!(:authorized_whisperer) do
      Fabricate(:user).tap do |user|
        whisperers_group.add(user)
        private_group.add(user)
      end
    end

    fab!(:unauthorized_whisperer) { Fabricate(:user).tap { |user| whisperers_group.add(user) } }
    fab!(:private_category_user) { Fabricate(:user).tap { |user| private_group.add(user) } }

    fab!(:private_category) { Fabricate(:private_category, group: private_group) }
    fab!(:private_topic) { Fabricate(:topic, category: private_category) }

    before do
      PresenceChannel.clear_all!
      SiteSetting.whispers_allowed_groups = whisperers_group.id.to_s
    end

    after { PresenceChannel.clear_all! }

    it "only shows whisper presence to users who can whisper and see the topic" do
      whisper_channel_name = "/discourse-presence/whisper/#{private_topic.id}"
      PresenceChannel.new(whisper_channel_name).present(
        user_id: authorized_whisperer.id,
        client_id: SecureRandom.hex,
      )

      sign_in(unauthorized_whisperer)

      get "/presence/get", params: { channels: [whisper_channel_name] }

      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(whisper_channel_name => nil)

      post "/presence/update.json",
           params: {
             client_id: SecureRandom.hex,
             present_channels: [whisper_channel_name],
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(whisper_channel_name => false)

      sign_in(private_category_user)

      get "/presence/get", params: { channels: [whisper_channel_name] }

      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(whisper_channel_name => nil)

      post "/presence/update.json",
           params: {
             client_id: SecureRandom.hex,
             present_channels: [whisper_channel_name],
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(whisper_channel_name => false)

      sign_in(authorized_whisperer)

      get "/presence/get", params: { channels: [whisper_channel_name] }

      expect(response.status).to eq(200)
      presence = response.parsed_body[whisper_channel_name]
      expect(presence["count"]).to eq(1)
      expect(presence["users"].map { |present_user| present_user["id"] }).to contain_exactly(
        authorized_whisperer.id,
      )
      expect(PresenceChannel.new(whisper_channel_name).config.allowed_user_ids).to contain_exactly(
        authorized_whisperer.id,
      )

      post "/presence/update.json",
           params: {
             client_id: SecureRandom.hex,
             present_channels: [whisper_channel_name],
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(whisper_channel_name => true)
    end

    it "requires shared draft visibility for whisper presence" do
      shared_drafts_group = Fabricate(:group)
      shared_draft_viewer =
        Fabricate(:user).tap do |user|
          whisperers_group.add(user)
          private_group.add(user)
          shared_drafts_group.add(user)
        end
      shared_draft_topic = Fabricate(:topic, category: private_category)
      Fabricate(:shared_draft, topic: shared_draft_topic, category: Fabricate(:category))
      SiteSetting.shared_drafts_category = private_category.id
      SiteSetting.shared_drafts_allowed_groups = shared_drafts_group.id.to_s
      whisper_channel_name = "/discourse-presence/whisper/#{shared_draft_topic.id}"

      PresenceChannel.new(whisper_channel_name).present(
        user_id: shared_draft_viewer.id,
        client_id: SecureRandom.hex,
      )

      expect(authorized_whisperer.guardian.can_see?(shared_draft_topic)).to eq(false)
      expect(shared_draft_viewer.guardian.can_see?(shared_draft_topic)).to eq(true)

      sign_in(authorized_whisperer)
      get "/presence/get", params: { channels: [whisper_channel_name] }

      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(whisper_channel_name => nil)

      post "/presence/update.json",
           params: {
             client_id: SecureRandom.hex,
             present_channels: [whisper_channel_name],
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(whisper_channel_name => false)

      sign_in(shared_draft_viewer)
      get "/presence/get", params: { channels: [whisper_channel_name] }

      expect(response.status).to eq(200)
      expect(response.parsed_body[whisper_channel_name]["count"]).to eq(1)

      post "/presence/update.json",
           params: {
             client_id: SecureRandom.hex,
             present_channels: [whisper_channel_name],
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(whisper_channel_name => true)
    end

    it "allows whisperers who can see shared drafts through a logged-in user group" do
      shared_draft_topic = Fabricate(:topic, category: private_category)
      Fabricate(:shared_draft, topic: shared_draft_topic, category: Fabricate(:category))
      SiteSetting.shared_drafts_category = private_category.id
      SiteSetting.shared_drafts_allowed_groups = Group::AUTO_GROUPS[:logged_in_users].to_s
      whisper_channel_name = "/discourse-presence/whisper/#{shared_draft_topic.id}"

      expect(authorized_whisperer.guardian.can_see?(shared_draft_topic)).to eq(true)

      sign_in(authorized_whisperer)
      post "/presence/update.json",
           params: {
             client_id: SecureRandom.hex,
             present_channels: [whisper_channel_name],
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(whisper_channel_name => true)
    end

    it "denies a whisper-enabled moderator outside a private message" do
      participant = Fabricate(:user)
      whisperers_group.add(participant)
      moderator = Fabricate(:moderator)
      whisperers_group.add(moderator)
      private_message = Fabricate(:private_message_topic, user: participant)
      whisper_channel_name = "/discourse-presence/whisper/#{private_message.id}"

      PresenceChannel.new(whisper_channel_name).present(
        user_id: participant.id,
        client_id: SecureRandom.hex,
      )

      sign_in(moderator)
      get "/presence/get", params: { channels: [whisper_channel_name] }

      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(whisper_channel_name => nil)

      post "/presence/update.json",
           params: {
             client_id: SecureRandom.hex,
             present_channels: [whisper_channel_name],
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(whisper_channel_name => false)

      sign_in(participant)
      get "/presence/get", params: { channels: [whisper_channel_name] }

      expect(response.status).to eq(200)
      expect(
        response.parsed_body[whisper_channel_name]["users"].map { |user| user["id"] },
      ).to contain_exactly(participant.id)

      post "/presence/update.json",
           params: {
             client_id: SecureRandom.hex,
             present_channels: [whisper_channel_name],
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(whisper_channel_name => true)

      admin = Fabricate(:admin)
      whisperers_group.add(admin)
      PresenceChannel.clear_all!
      PresenceChannel.new(whisper_channel_name).present(
        user_id: participant.id,
        client_id: SecureRandom.hex,
      )
      sign_in(admin)
      get "/presence/get", params: { channels: [whisper_channel_name] }

      expect(response.status).to eq(200)
      expect(response.parsed_body[whisper_channel_name]["count"]).to eq(1)

      SiteSetting.suppress_secured_categories_from_admin = true
      PresenceChannel.clear_all!
      PresenceChannel.new(whisper_channel_name).present(
        user_id: participant.id,
        client_id: SecureRandom.hex,
      )

      get "/presence/get", params: { channels: [whisper_channel_name] }

      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(whisper_channel_name => nil)

      post "/presence/update.json",
           params: {
             client_id: SecureRandom.hex,
             present_channels: [whisper_channel_name],
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(whisper_channel_name => false)
    end

    it "allows whisperers who receive private message access through an allowed group" do
      participant_group = Fabricate(:group)
      participant = Fabricate(:user)
      participant_group.add(participant)
      whisperers_group.add(participant)
      private_message = Fabricate(:private_message_topic, allowed_groups: [participant_group])
      whisper_channel_name = "/discourse-presence/whisper/#{private_message.id}"

      PresenceChannel.new(whisper_channel_name).present(
        user_id: participant.id,
        client_id: SecureRandom.hex,
      )

      sign_in(participant)
      get "/presence/get", params: { channels: [whisper_channel_name] }

      expect(response.status).to eq(200)
      expect(response.parsed_body[whisper_channel_name]["count"]).to eq(1)

      post "/presence/update.json",
           params: {
             client_id: SecureRandom.hex,
             present_channels: [whisper_channel_name],
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(whisper_channel_name => true)
    end

    it "honors suppressed category visibility for whisper-enabled admins" do
      admin = Fabricate(:admin)
      whisperers_group.add(admin)
      whisper_channel_name = "/discourse-presence/whisper/#{private_topic.id}"
      SiteSetting.suppress_secured_categories_from_admin = true

      PresenceChannel.new(whisper_channel_name).present(
        user_id: authorized_whisperer.id,
        client_id: SecureRandom.hex,
      )

      sign_in(admin)
      get "/presence/get", params: { channels: [whisper_channel_name] }

      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(whisper_channel_name => nil)

      post "/presence/update.json",
           params: {
             client_id: SecureRandom.hex,
             present_channels: [whisper_channel_name],
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(whisper_channel_name => false)
    end

    it "allows whisper-enabled moderators to view and enter flagged and official-warning PM channels" do
      participant = Fabricate(:user)
      moderator = Fabricate(:moderator)
      whisperers_group.add(participant)
      whisperers_group.add(moderator)

      flagged_private_message = Fabricate(:private_message_topic, user: participant)
      flagged_post = Fabricate(:post, topic: flagged_private_message, user: participant)
      Fabricate(:reviewable_flagged_post, topic: flagged_private_message, target: flagged_post)

      official_warning_private_message =
        Fabricate(
          :private_message_topic,
          user: participant,
          subtype: TopicSubtype.moderator_warning,
        )

      [flagged_private_message, official_warning_private_message].each do |private_message|
        channel_name = "/discourse-presence/whisper/#{private_message.id}"
        PresenceChannel.new(channel_name).present(
          user_id: participant.id,
          client_id: SecureRandom.hex,
        )

        expect(moderator.guardian.can_see?(private_message)).to eq(true)

        sign_in(moderator)
        get "/presence/get", params: { channels: [channel_name] }

        expect(response.status).to eq(200)
        expect(response.parsed_body[channel_name]["count"]).to eq(1)

        post "/presence/update.json",
             params: {
               client_id: SecureRandom.hex,
               present_channels: [channel_name],
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body).to eq(channel_name => true)
      end
    end

    it "keeps public whisper presence available only to whisperers" do
      public_topic = Fabricate(:topic)
      outsider = Fabricate(:user)
      whisper_channel_name = "/discourse-presence/whisper/#{public_topic.id}"

      PresenceChannel.new(whisper_channel_name).present(
        user_id: authorized_whisperer.id,
        client_id: SecureRandom.hex,
      )

      sign_in(authorized_whisperer)
      get "/presence/get", params: { channels: [whisper_channel_name] }

      expect(response.status).to eq(200)
      presence = response.parsed_body[whisper_channel_name]
      expect(presence["count"]).to eq(1)
      expect(presence["users"].map { |user| user["id"] }).to contain_exactly(
        authorized_whisperer.id,
      )

      sign_in(outsider)
      get "/presence/get", params: { channels: [whisper_channel_name] }

      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(whisper_channel_name => nil)

      post "/presence/update.json",
           params: {
             client_id: SecureRandom.hex,
             present_channels: [whisper_channel_name],
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(whisper_channel_name => false)
    end

    it "uses matching groups without materializing their members for restricted channels" do
      shared_group = Fabricate(:group)
      users = Fabricate.times(10, :user)
      users.each { |user| shared_group.add(user) }
      topics =
        Fabricate.times(
          50,
          :topic,
          user: users.first,
          category: Fabricate(:private_category, group: shared_group),
        )
      channel_names = topics.map { |topic| "/discourse-presence/whisper/#{topic.id}" }
      SiteSetting.whispers_allowed_groups = shared_group.id.to_s

      sign_in(users.first)
      get "/presence/get", params: { channels: channel_names }

      expect(response.status).to eq(200)
      expect(response.parsed_body.values).to all(be_truthy)
      expect(
        channel_names.map { |name| PresenceChannel.new(name).config.allowed_user_ids }.uniq,
      ).to eq([nil])
      expect(
        channel_names.map { |name| PresenceChannel.new(name).config.allowed_group_ids }.uniq,
      ).to eq([[shared_group.id]])
    end

    it "hides edit, translate and private message reply presence from moderators without access" do
      moderator = Fabricate(:moderator)
      private_category_post = Fabricate(:post, topic: private_topic, user: private_category_user)
      locked_private_post =
        Fabricate(
          :post,
          topic: private_topic,
          user: private_category_user,
          locked_by_id: Discourse.system_user.id,
        )
      private_message = Fabricate(:private_message_topic, user: private_category_user)
      private_message_post = Fabricate(:post, topic: private_message, user: private_category_user)
      channel_names = [
        "/discourse-presence/edit/#{private_category_post.id}",
        "/discourse-presence/edit/#{locked_private_post.id}",
        "/discourse-presence/translate/#{private_category_post.id}",
        "/discourse-presence/reply/#{private_message.id}",
        "/discourse-presence/edit/#{private_message_post.id}",
        "/discourse-presence/translate/#{private_message_post.id}",
      ]

      expect(moderator.guardian.can_see?(private_topic)).to eq(false)
      expect(moderator.guardian.can_see?(private_message)).to eq(false)

      sign_in(private_category_user)
      post "/presence/update.json",
           params: {
             client_id: SecureRandom.hex,
             present_channels:
               channel_names - ["/discourse-presence/edit/#{locked_private_post.id}"],
           }
      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(
        (channel_names - ["/discourse-presence/edit/#{locked_private_post.id}"]).index_with(true),
      )

      admin = Fabricate(:admin)
      PresenceChannel.new("/discourse-presence/edit/#{locked_private_post.id}").present(
        user_id: admin.id,
        client_id: SecureRandom.hex,
      )

      sign_in(moderator)
      get "/presence/get", params: { channels: channel_names }
      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(channel_names.index_with(nil))

      post "/presence/update.json",
           params: {
             client_id: SecureRandom.hex,
             present_channels: channel_names,
           }
      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(channel_names.index_with(false))
    end

    it "allows moderators who can see restricted categories and participating private messages" do
      visible_moderator = Fabricate(:moderator)
      private_group.add(visible_moderator)
      private_category_post = Fabricate(:post, topic: private_topic, user: private_category_user)
      private_message =
        Fabricate(:private_message_topic, user: private_category_user, recipient: visible_moderator)
      private_message_post = Fabricate(:post, topic: private_message, user: private_category_user)
      logged_in_category =
        Fabricate(:private_category, group: Group.find(Group::AUTO_GROUPS[:logged_in_users]))
      logged_in_topic = Fabricate(:topic, category: logged_in_category, user: private_category_user)
      logged_in_post = Fabricate(:post, topic: logged_in_topic, user: private_category_user)
      channel_names = [
        "/discourse-presence/edit/#{private_category_post.id}",
        "/discourse-presence/translate/#{private_category_post.id}",
        "/discourse-presence/reply/#{private_message.id}",
        "/discourse-presence/edit/#{private_message_post.id}",
        "/discourse-presence/translate/#{private_message_post.id}",
        "/discourse-presence/edit/#{logged_in_post.id}",
        "/discourse-presence/translate/#{logged_in_post.id}",
      ]

      SiteSetting.content_localization_enabled = true

      channel_names.each do |channel_name|
        PresenceChannel.new(channel_name).present(
          user_id: private_category_user.id,
          client_id: SecureRandom.hex,
        )
      end

      sign_in(visible_moderator)
      get "/presence/get", params: { channels: channel_names }
      expect(response.status).to eq(200)
      expect(channel_names.map { |name| response.parsed_body[name]["count"] }).to eq(
        Array.new(channel_names.length, 1),
      )

      post "/presence/update.json",
           params: {
             client_id: SecureRandom.hex,
             present_channels: channel_names,
           }
      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(channel_names.index_with(true))
    end

    it "hides presence channels on topics with a missing category from moderators" do
      moderator = Fabricate(:moderator)
      admin = Fabricate(:admin)
      whisperers_group.add(moderator)
      orphaned_topic = Fabricate(:topic, user: admin)
      orphaned_post = Fabricate(:post, topic: orphaned_topic, user: admin)
      orphaned_topic.update_columns(category_id: -999)
      channel_names = [
        "/discourse-presence/reply/#{orphaned_topic.id}",
        "/discourse-presence/whisper/#{orphaned_topic.id}",
        "/discourse-presence/edit/#{orphaned_post.id}",
        "/discourse-presence/translate/#{orphaned_post.id}",
      ]

      SiteSetting.content_localization_enabled = true

      sign_in(moderator)
      get "/presence/get", params: { channels: channel_names }
      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(channel_names.index_with(nil))

      post "/presence/update.json",
           params: {
             client_id: SecureRandom.hex,
             present_channels: channel_names,
           }
      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(channel_names.index_with(false))
    end

    it "revokes official-warning and flagged private message presence immediately after revoke_moderation!" do
      moderator = Fabricate(:moderator)
      participant = Fabricate(:user)
      official_warning =
        Fabricate(
          :private_message_topic,
          user: participant,
          subtype: TopicSubtype.moderator_warning,
        )
      official_warning_post = Fabricate(:post, topic: official_warning, user: participant)
      flagged_message = Fabricate(:private_message_topic, user: participant)
      flagged_post = Fabricate(:post, topic: flagged_message, user: participant)
      Fabricate(:reviewable_flagged_post, topic: flagged_message, target: flagged_post)
      channel_names = [
        "/discourse-presence/reply/#{official_warning.id}",
        "/discourse-presence/edit/#{official_warning_post.id}",
        "/discourse-presence/translate/#{official_warning_post.id}",
        "/discourse-presence/reply/#{flagged_message.id}",
        "/discourse-presence/edit/#{flagged_post.id}",
        "/discourse-presence/translate/#{flagged_post.id}",
      ]

      SiteSetting.content_localization_enabled = true

      channel_names.each do |channel_name|
        PresenceChannel.new(channel_name).present(
          user_id: participant.id,
          client_id: SecureRandom.hex,
        )
      end

      sign_in(moderator)
      get "/presence/get", params: { channels: channel_names }
      expect(response.status).to eq(200)
      expect(channel_names.map { |name| response.parsed_body[name]["count"] }).to eq(
        Array.new(channel_names.length, 1),
      )

      moderator.revoke_moderation!

      get "/presence/get", params: { channels: channel_names }
      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(channel_names.index_with(nil))

      post "/presence/update.json",
           params: {
             client_id: SecureRandom.hex,
             present_channels: channel_names,
           }
      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(channel_names.index_with(false))
    end

    it "keeps whisper-enabled moderators in edit presence for flagged and official-warning PM whispers" do
      moderator = Fabricate(:moderator)
      whisperers_group.add(moderator)
      participant = Fabricate(:user)

      flagged_message = Fabricate(:private_message_topic, user: participant)
      flagged_post = Fabricate(:post, topic: flagged_message, user: participant)
      Fabricate(:reviewable_flagged_post, topic: flagged_message, target: flagged_post)
      flagged_whisper = Fabricate(:whisper, topic: flagged_message, user: participant)

      warning_message =
        Fabricate(
          :private_message_topic,
          user: participant,
          subtype: TopicSubtype.moderator_warning,
        )
      Fabricate(:post, topic: warning_message, user: participant)
      warning_whisper = Fabricate(:whisper, topic: warning_message, user: participant)
      channel_names = [
        "/discourse-presence/edit/#{flagged_whisper.id}",
        "/discourse-presence/edit/#{warning_whisper.id}",
      ]

      channel_names.each do |channel_name|
        PresenceChannel.new(channel_name).present(
          user_id: participant.id,
          client_id: SecureRandom.hex,
        )
      end

      sign_in(moderator)
      get "/presence/get", params: { channels: channel_names }
      expect(response.status).to eq(200)
      expect(channel_names.map { |name| response.parsed_body[name]["count"] }).to eq([1, 1])

      post "/presence/update.json",
           params: {
             client_id: SecureRandom.hex,
             present_channels: channel_names,
           }
      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(channel_names.index_with(true))
    end

    it "requires shared draft visibility for edit, translate and reply presence" do
      shared_drafts_group = Fabricate(:group)
      editor = Fabricate(:user)
      private_group.add(editor)
      shared_drafts_group.add(editor)
      category_moderator = Fabricate(:moderator)
      private_group.add(category_moderator)
      shared_draft_moderator = Fabricate(:moderator)
      private_group.add(shared_draft_moderator)
      shared_drafts_group.add(shared_draft_moderator)

      shared_draft_topic = Fabricate(:topic, category: private_category)
      shared_draft_post = Fabricate(:post, topic: shared_draft_topic, user: editor)
      Fabricate(:shared_draft, topic: shared_draft_topic, category: Fabricate(:category))
      SiteSetting.shared_drafts_category = private_category.id
      SiteSetting.shared_drafts_allowed_groups = shared_drafts_group.id.to_s
      SiteSetting.content_localization_enabled = true
      SiteSetting.content_localization_allowed_groups = private_group.id.to_s
      SiteSetting.edit_all_post_groups =
        "#{Group::AUTO_GROUPS[:admins]}|#{Group::AUTO_GROUPS[:moderators]}|#{private_group.id}"
      channel_names = [
        "/discourse-presence/reply/#{shared_draft_topic.id}",
        "/discourse-presence/edit/#{shared_draft_post.id}",
        "/discourse-presence/translate/#{shared_draft_post.id}",
      ]

      expect(category_moderator.guardian.can_see?(shared_draft_topic)).to eq(false)
      expect(shared_draft_moderator.guardian.can_see?(shared_draft_topic)).to eq(true)
      expect(editor.guardian.can_see?(shared_draft_topic)).to eq(true)

      sign_in(editor)
      post "/presence/update.json",
           params: {
             client_id: SecureRandom.hex,
             present_channels: channel_names,
           }
      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(channel_names.index_with(true))

      sign_in(category_moderator)
      get "/presence/get", params: { channels: channel_names }
      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(channel_names.index_with(nil))

      post "/presence/update.json",
           params: {
             client_id: SecureRandom.hex,
             present_channels: channel_names,
           }
      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(channel_names.index_with(false))

      sign_in(shared_draft_moderator)
      get "/presence/get", params: { channels: channel_names }
      expect(response.status).to eq(200)
      expect(channel_names.map { |name| response.parsed_body[name]["count"] }).to eq([1, 1, 1])
    end

    it "requires shared draft visibility for presence on a shared draft in a public category" do
      shared_drafts_group = Fabricate(:group)
      editor = Fabricate(:user, refresh_auto_groups: true)
      shared_drafts_group.add(editor)
      moderator = Fabricate(:moderator)
      public_category = Fabricate(:category)
      shared_draft_topic = Fabricate(:topic, category: public_category)
      shared_draft_post = Fabricate(:post, topic: shared_draft_topic, user: editor)
      Fabricate(:shared_draft, topic: shared_draft_topic, category: Fabricate(:category))
      SiteSetting.shared_drafts_category = public_category.id
      SiteSetting.shared_drafts_allowed_groups = shared_drafts_group.id.to_s
      channel_names = [
        "/discourse-presence/reply/#{shared_draft_topic.id}",
        "/discourse-presence/edit/#{shared_draft_post.id}",
        "/discourse-presence/translate/#{shared_draft_post.id}",
      ]

      expect(moderator.guardian.can_see?(shared_draft_topic)).to eq(false)
      expect(editor.guardian.can_see?(shared_draft_topic)).to eq(true)

      sign_in(editor)
      post "/presence/update.json",
           params: {
             client_id: SecureRandom.hex,
             present_channels: channel_names,
           }
      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(channel_names.index_with(true))

      reply_channel = PresenceChannel.new("/discourse-presence/reply/#{shared_draft_topic.id}")
      expect(reply_channel.config.allowed_user_ids).to eq(nil)
      expect(reply_channel.config.allowed_group_ids).to contain_exactly(
        shared_drafts_group.id,
        Group::AUTO_GROUPS[:admins],
      )

      sign_in(moderator)
      get "/presence/get", params: { channels: channel_names }
      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(channel_names.index_with(nil))

      post "/presence/update.json",
           params: {
             client_id: SecureRandom.hex,
             present_channels: channel_names,
           }
      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(channel_names.index_with(false))
    end

    it "does not scale moderator membership queries with the moderator roster" do
      participant = Fabricate(:user)
      private_messages = Fabricate.times(3, :private_message_topic, user: participant)
      channel_names =
        private_messages.flat_map do |private_message|
          private_message_post = Fabricate(:post, topic: private_message, user: participant)
          [
            "/discourse-presence/reply/#{private_message.id}",
            "/discourse-presence/edit/#{private_message_post.id}",
            "/discourse-presence/translate/#{private_message_post.id}",
          ]
        end

      SiteSetting.content_localization_enabled = true
      Fabricate.times(2, :moderator)

      PresenceChannel.clear_all!
      small_roster_queries =
        track_sql_queries do
          get "/presence/get", params: { channels: channel_names }
          expect(response.status).to eq(200)
        end

      Fabricate.times(8, :moderator)

      PresenceChannel.clear_all!
      large_roster_queries =
        track_sql_queries do
          get "/presence/get", params: { channels: channel_names }
          expect(response.status).to eq(200)
        end

      expect(large_roster_queries.length).to be <= small_roster_queries.length + 2
    end
  end
end
