# frozen_string_literal: true

RSpec.describe "discourse-presence" do
  describe "PresenceChannel configuration" do
    fab!(:user)
    fab!(:user2, :user)
    fab!(:admin)

    fab!(:group) do
      group = Fabricate(:group)
      group.add(user)
      group
    end

    fab!(:category) { Fabricate(:private_category, group: group) }
    fab!(:private_topic) { Fabricate(:topic, category: category) }
    fab!(:public_topic) { Fabricate(:topic, first_post: Fabricate(:post)) }

    fab!(:private_message) { Fabricate(:private_message_topic, allowed_groups: [group]) }

    before { PresenceChannel.clear_all! }

    it "handles invalid topic IDs" do
      expect do PresenceChannel.new("/discourse-presence/reply/-999").config end.to raise_error(
        PresenceChannel::NotFound,
      )

      expect do PresenceChannel.new("/discourse-presence/reply/blah").config end.to raise_error(
        PresenceChannel::NotFound,
      )
    end

    it "handles deleted topics" do
      public_topic.trash!

      expect do
        PresenceChannel.new("/discourse-presence/reply/#{public_topic.id}").config
      end.to raise_error(PresenceChannel::NotFound)

      expect do
        PresenceChannel.new("/discourse-presence/whisper/#{public_topic.id}").config
      end.to raise_error(PresenceChannel::NotFound)

      expect do
        PresenceChannel.new("/discourse-presence/edit/#{public_topic.first_post.id}").config
      end.to raise_error(PresenceChannel::NotFound)
    end

    it "handles secure category permissions for reply" do
      c = PresenceChannel.new("/discourse-presence/reply/#{private_topic.id}")
      expect(c.can_view?(user_id: user.id)).to eq(true)
      expect(c.can_enter?(user_id: user.id)).to eq(true)

      group.remove(user)

      c = PresenceChannel.new("/discourse-presence/reply/#{private_topic.id}", use_cache: false)
      expect(c.can_view?(user_id: user.id)).to eq(false)
      expect(c.can_enter?(user_id: user.id)).to eq(false)
    end

    it "handles secure category permissions for edit" do
      group.add(private_topic.user)
      p = Fabricate(:post, topic: private_topic, user: private_topic.user)
      c = PresenceChannel.new("/discourse-presence/edit/#{p.id}")
      expect(c.can_view?(user_id: user.id)).to eq(false)
      expect(c.can_view?(user_id: private_topic.user.id)).to eq(true)
    end

    it "handles category moderators for edit" do
      SiteSetting.edit_all_post_groups = ""
      p = Fabricate(:post, topic: private_topic, user: private_topic.user)

      c = PresenceChannel.new("/discourse-presence/edit/#{p.id}")
      expect(c.config.allowed_group_ids).to contain_exactly(
        Group::AUTO_GROUPS[:admins],
        Group::AUTO_GROUPS[:moderators],
      )

      SiteSetting.enable_category_group_moderation = true
      Fabricate(:category_moderation_group, category:, group:)

      c = PresenceChannel.new("/discourse-presence/edit/#{p.id}", use_cache: false)
      expect(c.config.allowed_group_ids).to contain_exactly(
        Group::AUTO_GROUPS[:admins],
        Group::AUTO_GROUPS[:moderators],
        group.id,
      )
    end

    it "adds edit_all_post_groups to the presence channel" do
      p = Fabricate(:post, topic: public_topic, user: user)
      g = Fabricate(:group)

      SiteSetting.edit_all_post_groups = "#{Group::AUTO_GROUPS[:trust_level_1]}|#{g.id}"

      c = PresenceChannel.new("/discourse-presence/edit/#{p.id}")
      expect(c.config.allowed_group_ids).to contain_exactly(
        Group::AUTO_GROUPS[:admins],
        Group::AUTO_GROUPS[:moderators],
        Group::AUTO_GROUPS[:trust_level_1],
        g.id,
      )
    end

    it "handles permissions for a public topic" do
      c = PresenceChannel.new("/discourse-presence/reply/#{public_topic.id}")
      expect(c.config.public).to eq(false)
      expect(c.config.allowed_group_ids).to contain_exactly(::Group::AUTO_GROUPS[:trust_level_0])
    end

    it "handles permissions for secure category topics" do
      c = PresenceChannel.new("/discourse-presence/reply/#{private_topic.id}")
      expect(c.config.public).to eq(false)
      expect(c.config.allowed_group_ids).to contain_exactly(group.id, Group::AUTO_GROUPS[:admins])
      expect(c.config.allowed_user_ids).to eq(nil)
    end

    it "handles permissions for private messages" do
      c = PresenceChannel.new("/discourse-presence/reply/#{private_message.id}")
      expect(c.config.public).to eq(false)
      expect(c.config.allowed_group_ids).to contain_exactly(
        group.id,
        Group::AUTO_GROUPS[:admins],
        Group::AUTO_GROUPS[:moderators],
      )
      expect(c.config.allowed_user_ids).to contain_exactly(
        *private_message.topic_allowed_users.pluck(:user_id),
      )
    end

    it "handles permissions for whispers" do
      c = PresenceChannel.new("/discourse-presence/whisper/#{public_topic.id}")
      expect(c.config.public).to eq(false)
      expect(c.config.allowed_group_ids).to contain_exactly(
        *SiteSetting.whispers_allowed_groups_map,
      )
      expect(c.config.allowed_user_ids).to eq(nil)
    end

    it "correctly allows whisperers when editing whispers" do
      SiteSetting.whispers_allowed_groups = group.id.to_s
      p = Fabricate(:whisper, topic: public_topic, user: admin)
      c = PresenceChannel.new("/discourse-presence/edit/#{p.id}")
      expect(c.config.public).to eq(false)
      expect(c.config.allowed_group_ids).to contain_exactly(group.id, Group::AUTO_GROUPS[:admins])
      expect(c.config.allowed_user_ids).to eq(nil)
    end

    it "requires hidden whisper visibility for edit and translation presence" do
      group.add(user2)
      whisper_group = Fabricate(:group, users: [user, user2])
      SiteSetting.whispers_allowed_groups = whisper_group.id.to_s
      SiteSetting.content_localization_enabled = true
      SiteSetting.content_localization_allowed_groups = whisper_group.id.to_s
      SiteSetting.hidden_post_visible_groups = Group::AUTO_GROUPS[:staff].to_s
      post = Fabricate(:whisper, topic: private_topic, user: user2, hidden: true)

      expect(user.guardian.can_see_post?(post)).to eq(false)
      expect(user2.guardian.can_see_post?(post)).to eq(true)

      %w[edit translate].each do |operation|
        channel = PresenceChannel.new("/discourse-presence/#{operation}/#{post.id}")
        expect(channel.can_view?(user_id: user.id)).to eq(false)
        expect(channel.can_enter?(user_id: user.id)).to eq(false)
        expect(channel.can_view?(user_id: user2.id)).to eq(true)
        expect(channel.can_enter?(user_id: user2.id)).to eq(true)
        expect(channel.can_view?(user_id: admin.id)).to eq(true)
      end

      SiteSetting.hidden_post_visible_groups = whisper_group.id.to_s

      %w[edit translate].each do |operation|
        channel = PresenceChannel.new("/discourse-presence/#{operation}/#{post.id}")
        expect(channel.can_view?(user_id: user.id)).to eq(true)
        expect(channel.can_enter?(user_id: user.id)).to eq(true)
      end
    end

    it "preserves admin whisper presence when whispers are enabled for a custom group" do
      SiteSetting.whispers_allowed_groups = group.id.to_s
      post = Fabricate(:whisper, topic: public_topic, user: user)
      post.update!(locked_by_id: Discourse.system_user.id)
      channels = [
        "/discourse-presence/whisper/#{public_topic.id}",
        "/discourse-presence/edit/#{post.id}",
        "/discourse-presence/translate/#{post.id}",
      ]

      expect(admin.whisperer?).to eq(true)
      channels.each do |name|
        channel = PresenceChannel.new(name)
        expect(channel.can_view?(user_id: admin.id)).to eq(true)
        expect(channel.can_enter?(user_id: admin.id)).to eq(true)
      end

      SiteSetting.whispers_allowed_groups = ""
      expect(admin.whisperer?).to eq(false)
      channels.each do |name|
        channel = PresenceChannel.new(name, use_cache: false)
        expect(channel.can_view?(user_id: admin.id)).to eq(false)
        expect(channel.can_enter?(user_id: admin.id)).to eq(false)
      end
    end

    it "keeps admin whisper presence subject to suppressed category and shared draft access" do
      SiteSetting.whispers_allowed_groups = group.id.to_s
      SiteSetting.shared_drafts_allowed_groups = group.id.to_s
      SiteSetting.shared_drafts_category = category.id
      draft_topic = Fabricate(:topic, category: category)
      Fabricate(:shared_draft, topic: draft_topic, category: Fabricate(:category))

      [[false, true], [true, true], [false, false]].each do |suppress, whispers_enabled|
        SiteSetting.suppress_secured_categories_from_admin = suppress
        SiteSetting.whispers_allowed_groups = whispers_enabled ? group.id.to_s : ""
        [private_topic, draft_topic].each do |topic|
          post = Fabricate(:whisper, topic: topic, user: user)
          %w[edit translate].each do |operation|
            channel = PresenceChannel.new("/discourse-presence/#{operation}/#{post.id}")
            expect(channel.can_view?(user_id: admin.id)).to eq(whispers_enabled && !suppress)
            expect(channel.can_enter?(user_id: admin.id)).to eq(whispers_enabled && !suppress)
          end
        end
      end
    end

    it "publishes restricted whisper presence to actual members when admin visibility is suppressed" do
      SiteSetting.whispers_allowed_groups = group.id.to_s
      SiteSetting.suppress_secured_categories_from_admin = true
      SiteSetting.shared_drafts_allowed_groups = group.id.to_s
      SiteSetting.shared_drafts_category = category.id
      draft_topic = Fabricate(:topic, category: category)
      Fabricate(:shared_draft, topic: draft_topic, category: Fabricate(:category))

      [private_topic, private_message, draft_topic].each do |topic|
        post = Fabricate(:whisper, topic: topic, user: user)
        channel_names = [
          "/discourse-presence/whisper/#{topic.id}",
          "/discourse-presence/edit/#{post.id}",
          "/discourse-presence/translate/#{post.id}",
        ]

        channel_names.each do |name|
          channel = PresenceChannel.new(name)
          expect(channel.can_enter?(user_id: user.id)).to eq(true)
          messages =
            MessageBus.track_publish(channel.message_bus_channel_name) do
              channel.present(user_id: user.id, client_id: "restricted-whisper")
            end

          expect(messages.size).to eq(1)
          expect(messages.first.group_ids).to be_blank
          expect(messages.first.user_ids).to include(user.id)
          expect(messages.first.user_ids).not_to include(admin.id)
        end
      end
    end

    it "recomputes restricted whisper audiences after group membership changes" do
      SiteSetting.whispers_allowed_groups = group.id.to_s
      SiteSetting.suppress_secured_categories_from_admin = true
      group.add(user2)
      post = Fabricate(:whisper, topic: private_topic, user: user2)
      names = [
        "/discourse-presence/whisper/#{private_topic.id}",
        "/discourse-presence/edit/#{post.id}",
        "/discourse-presence/translate/#{post.id}",
      ]

      names.each do |name|
        expect(PresenceChannel.new(name).can_view?(user_id: user.id)).to eq(true)
      end

      group.remove(user)

      names.each do |name|
        channel = PresenceChannel.new(name)
        expect(channel.can_view?(user_id: user.id)).to eq(false)
        expect(channel.can_enter?(user_id: user.id)).to eq(false)
        messages =
          MessageBus.track_publish(channel.message_bus_channel_name) do
            channel.present(user_id: user2.id, client_id: "current-member")
          end

        expect(messages.size).to eq(1)
        expect(messages.first.user_ids).to include(user2.id)
        expect(messages.first.user_ids).not_to include(user.id)
        expect(messages.first.group_ids).to be_blank
      end
    end

    it "publishes only refresh notifications for restricted whisper presence" do
      SiteSetting.whispers_allowed_groups = group.id.to_s
      SiteSetting.suppress_secured_categories_from_admin = true
      post = Fabricate(:whisper, topic: private_topic, user: user)
      names = [
        "/discourse-presence/whisper/#{private_topic.id}",
        "/discourse-presence/edit/#{post.id}",
        "/discourse-presence/translate/#{post.id}",
      ]

      names.each do |name|
        channel = PresenceChannel.new(name)
        messages =
          MessageBus.track_publish(channel.message_bus_channel_name) do
            channel.present(user_id: user.id, client_id: "whisper-refresh")
            channel.leave(user_id: user.id, client_id: "whisper-refresh")
          end

        expect(messages.map(&:data)).to eq([{ "refresh" => true }, { "refresh" => true }])
      end
    end

    it "filters retained identity-bearing whisper messages at delivery" do
      SiteSetting.whispers_allowed_groups = group.id.to_s
      SiteSetting.suppress_secured_categories_from_admin = true
      post = Fabricate(:whisper, topic: private_topic, user: user)
      client =
        MessageBus::Client.new(
          client_id: "whisper-viewer",
          user_id: user.id,
          message_bus: MessageBus,
        )
      names = [
        "/discourse-presence/whisper/#{private_topic.id}",
        "/discourse-presence/edit/#{post.id}",
        "/discourse-presence/translate/#{post.id}",
      ]

      names.each do |name|
        message = MessageBus::Message.new(1, 1, "/presence#{name}", { "refresh" => true })
        message.user_ids = [user.id]
        expect(client.allowed?(message)).to eq(true)
        message.data = { "entering_users" => [{ "id" => user.id }] }
        expect(client.allowed?(message)).to eq(false)
        message.data = { "leaving_user_ids" => [user.id] }
        expect(client.allowed?(message)).to eq(false)
      end
    end

    it "refreshes cached edit and translation configs when a post becomes a whisper" do
      SiteSetting.whispers_allowed_groups = group.id.to_s
      post = Fabricate(:post, topic: public_topic, user: user)
      names = ["/discourse-presence/edit/#{post.id}", "/discourse-presence/translate/#{post.id}"]
      names.each { |name| expect(PresenceChannel.new(name).config.invalidate_only).to eq(false) }

      post.update!(post_type: Post.types[:whisper])

      names.each do |name|
        channel = PresenceChannel.new(name)
        expect(channel.config.invalidate_only).to eq(true)
        expect(channel.can_enter?(user_id: admin.id)).to eq(true)
        messages =
          MessageBus.track_publish(channel.message_bus_channel_name) do
            channel.present(user_id: admin.id, client_id: "converted-whisper")
          end
        expect(messages.map(&:data)).to eq([{ "refresh" => true }])
      end
    end

    it "refreshes cached configs when a type-only revision is undone in the grace period" do
      SiteSetting.whispers_allowed_groups = group.id.to_s
      SiteSetting.editing_grace_period = 1.minute
      post = Fabricate(:whisper, topic: public_topic, user: user)
      names = ["/discourse-presence/edit/#{post.id}", "/discourse-presence/translate/#{post.id}"]

      expect(post.revise(admin, post_type: Post.types[:regular])).to eq(true)
      names.each { |name| expect(PresenceChannel.new(name).config.invalidate_only).to eq(false) }
      expect(post.revisions.count).to eq(1)

      expect(post.revise(admin, post_type: Post.types[:whisper])).to eq(true)
      expect(post.revisions.count).to eq(0)

      names.each { |name| expect(PresenceChannel.new(name).config.invalidate_only).to eq(true) }
    end

    it "uses current whisper permissions even if an earlier lookup repopulates the cache" do
      SiteSetting.whispers_allowed_groups = group.id.to_s
      post = Fabricate(:whisper, topic: public_topic, user: user)
      moderator = Fabricate(:moderator)
      client =
        MessageBus::Client.new(
          client_id: "current-whisper-viewer",
          user_id: moderator.id,
          group_ids: [Group::AUTO_GROUPS[:moderators]],
          message_bus: MessageBus,
        )

      %w[edit translate].each do |operation|
        name = "/discourse-presence/#{operation}/#{post.id}"
        stale_config =
          PresenceChannel::Config.new(allowed_group_ids: [Group::AUTO_GROUPS[:moderators]])
        PresenceChannel.redis.set(PresenceChannel.redis_key_config(name), stale_config.to_json)

        channel = PresenceChannel.new(name)
        expect(channel.can_view?(user_id: moderator.id)).to eq(false)
        expect(channel.can_enter?(user_id: admin.id)).to eq(true)
        expect(channel.config.invalidate_only).to eq(true)

        messages =
          MessageBus.track_publish(channel.message_bus_channel_name) do
            channel.present(user_id: admin.id, client_id: "current-whisper-editor")
          end
        expect(messages.map(&:data)).to eq([{ "refresh" => true }])

        message =
          MessageBus::Message.new(
            1,
            1,
            channel.message_bus_channel_name,
            { "entering_users" => [{ "id" => admin.id }] },
          )
        message.group_ids = [Group::AUTO_GROUPS[:moderators]]
        expect(client.allowed?(message)).to eq(false)
      end
    end

    it "uses refresh-only delivery for public whisper edits" do
      SiteSetting.whispers_allowed_groups = group.id.to_s
      post = Fabricate(:whisper, topic: public_topic, user: user)
      channel = PresenceChannel.new("/discourse-presence/edit/#{post.id}")
      moderator = Fabricate(:moderator)
      expect(channel.can_view?(user_id: moderator.id)).to eq(false)

      messages =
        MessageBus.track_publish(channel.message_bus_channel_name) do
          channel.present(user_id: user.id, client_id: "public-whisper-editor")
        end
      expect(messages.map(&:data)).to eq([{ "refresh" => true }])

      client =
        MessageBus::Client.new(
          client_id: "public-whisper-viewer",
          user_id: moderator.id,
          group_ids: [Group::AUTO_GROUPS[:moderators]],
          message_bus: MessageBus,
        )
      message =
        MessageBus::Message.new(
          1,
          1,
          channel.message_bus_channel_name,
          { "entering_users" => [{ "id" => user.id }] },
        )
      message.group_ids = [Group::AUTO_GROUPS[:moderators]]
      expect(client.allowed?(message)).to eq(false)
    end

    it "requires both message participation and whisper access for post presence" do
      whisperers = Fabricate(:group)
      participants = Fabricate(:group)
      direct_whisperer = Fabricate(:user)
      group_whisperer = Fabricate(:user)
      group_participant = Fabricate(:user)
      outside_whisperer = Fabricate(:user)
      [direct_whisperer, group_whisperer, outside_whisperer].each do |whisperer|
        whisperers.add(whisperer)
      end
      participants.add(group_whisperer)
      participants.add(group_participant)
      private_message.allowed_groups << participants
      private_message.allowed_users << direct_whisperer
      private_message.allowed_users << user2
      SiteSetting.whispers_allowed_groups = "#{group.id}|#{whisperers.id}"
      SiteSetting.content_localization_enabled = true
      SiteSetting.content_localization_allow_author_localization = true
      SiteSetting.content_localization_allowed_groups = participants.id.to_s
      post = Fabricate(:whisper, topic: private_message, user: user2)

      %w[edit translate].each do |operation|
        channel = PresenceChannel.new("/discourse-presence/#{operation}/#{post.id}")
        [user, direct_whisperer, group_whisperer, admin].each do |viewer|
          expect(channel.can_view?(user_id: viewer.id)).to eq(true)
          expect(channel.can_enter?(user_id: viewer.id)).to eq(true)
        end
        [user2, group_participant, outside_whisperer].each do |viewer|
          expect(channel.can_view?(user_id: viewer.id)).to eq(false)
          expect(channel.can_enter?(user_id: viewer.id)).to eq(false)
        end
      end
    end

    it "intersects whisper post presence with category and shared draft audiences" do
      whisperers = Fabricate(:group)
      draft_viewers = Fabricate(:group)
      whisperers.add(user)
      whisperers.add(user2)
      draft_viewers.add(user)
      SiteSetting.whispers_allowed_groups = whisperers.id.to_s
      SiteSetting.content_localization_enabled = true
      SiteSetting.content_localization_allowed_groups = whisperers.id.to_s
      SiteSetting.content_localization_allow_author_localization = true
      SiteSetting.shared_drafts_allowed_groups = draft_viewers.id.to_s
      SiteSetting.shared_drafts_category = category.id
      draft_topic = Fabricate(:topic, category: category)
      Fabricate(:shared_draft, topic: draft_topic, category: Fabricate(:category))
      category_only_user = Fabricate(:user)
      group.add(category_only_user)
      group.add(user2)
      posts =
        [private_topic, draft_topic].map do |topic|
          Fabricate(:whisper, topic: topic, user: category_only_user)
        end

      posts.each do |post|
        %w[edit translate].each do |operation|
          channel = PresenceChannel.new("/discourse-presence/#{operation}/#{post.id}")
          expect(channel.can_view?(user_id: user.id)).to eq(true)
          expect(channel.can_enter?(user_id: user.id)).to eq(true)
          expect(channel.can_view?(user_id: user2.id)).to eq(post.topic_id == private_topic.id)
          expect(channel.can_view?(user_id: category_only_user.id)).to eq(false)
        end
      end
    end

    it "restricts staff to the whisper audience, including locked edits" do
      participant = Fabricate(:moderator)
      outsider = Fabricate(:moderator)
      private_message.allowed_users << participant
      SiteSetting.whispers_allowed_groups = "#{group.id}|#{Group::AUTO_GROUPS[:staff]}"
      post = Fabricate(:whisper, topic: private_message, user: participant)

      %w[edit translate].each do |operation|
        channel = PresenceChannel.new("/discourse-presence/#{operation}/#{post.id}")
        expect(channel.can_view?(user_id: participant.id)).to eq(true)
        expect(channel.can_enter?(user_id: participant.id)).to eq(true)
        expect(channel.can_view?(user_id: outsider.id)).to eq(false)
        expect(channel.can_enter?(user_id: outsider.id)).to eq(false)
      end

      post.update!(locked_by_id: Discourse.system_user.id)
      channel = PresenceChannel.new("/discourse-presence/edit/#{post.id}", use_cache: false)
      expect(channel.can_view?(user_id: participant.id)).to eq(true)
      expect(channel.can_enter?(user_id: participant.id)).to eq(true)
      [outsider, user].each do |viewer|
        expect(channel.can_view?(user_id: viewer.id)).to eq(false)
        expect(channel.can_enter?(user_id: viewer.id)).to eq(false)
      end
    end

    it "preserves localization groups and author grants for public whispers" do
      whisperers = Fabricate(:group)
      [user, user2].each { |viewer| whisperers.add(viewer) }
      SiteSetting.whispers_allowed_groups = whisperers.id.to_s
      SiteSetting.content_localization_enabled = true
      SiteSetting.content_localization_allowed_groups = group.id.to_s
      SiteSetting.content_localization_allow_author_localization = false
      post = Fabricate(:whisper, topic: public_topic, user: user2)
      channel_name = "/discourse-presence/translate/#{post.id}"
      channel = PresenceChannel.new(channel_name)
      expect(channel.can_view?(user_id: user.id)).to eq(true)
      expect(channel.can_enter?(user_id: user.id)).to eq(true)
      expect(channel.can_view?(user_id: user2.id)).to eq(false)
      expect(channel.can_enter?(user_id: user2.id)).to eq(false)

      SiteSetting.content_localization_allow_author_localization = true
      channel = PresenceChannel.new(channel_name, use_cache: false)
      expect(channel.can_view?(user_id: user2.id)).to eq(true)
      expect(channel.can_enter?(user_id: user2.id)).to eq(true)

      SiteSetting.content_localization_allow_author_localization = false
      SiteSetting.content_localization_enabled = false
      channel = PresenceChannel.new(channel_name, use_cache: false)
      expect(channel.can_view?(user_id: user.id)).to eq(false)
      expect(channel.can_enter?(user_id: user.id)).to eq(false)
    end

    it "keeps public whisper translation refresh-only after either group membership changes" do
      %i[whisper localization].each do |revoked_access|
        whisperers = Fabricate(:group)
        whisperers.add(user)
        SiteSetting.whispers_allowed_groups = whisperers.id.to_s
        SiteSetting.content_localization_enabled = true
        SiteSetting.content_localization_allowed_groups = group.id.to_s
        SiteSetting.content_localization_allow_author_localization = false
        post = Fabricate(:whisper, topic: public_topic, user: user2)
        name = "/discourse-presence/translate/#{post.id}"
        channel = PresenceChannel.new(name)
        expect(channel.config.allowed_user_ids).to include(user.id)
        expect(channel.can_view?(user_id: user.id)).to eq(true)

        messages =
          MessageBus.track_publish(channel.message_bus_channel_name) do
            channel.present(user_id: user.id, client_id: "public-whisper-translation")
            channel.leave(user_id: user.id, client_id: "public-whisper-translation")
          end
        expect(messages.map(&:data)).to eq([{ "refresh" => true }, { "refresh" => true }])

        (revoked_access == :whisper ? whisperers : group).remove(user)
        channel = PresenceChannel.new(name)
        expect(channel.can_view?(user_id: user.id)).to eq(false)
        expect(channel.config.invalidate_only).to eq(true)

        client =
          MessageBus::Client.new(
            client_id: "public-whisper-viewer",
            user_id: user.id,
            message_bus: MessageBus,
          )
        message =
          MessageBus::Message.new(
            1,
            1,
            "/presence#{name}",
            { "entering_users" => [{ "id" => user2.id }] },
          )
        message.user_ids = [user.id]
        expect(client.allowed?(message)).to eq(false)
      end
    end

    it "treats logged-in category access as unrestricted without bypassing whisper access" do
      category.set_permissions(logged_in_users: :full)
      category.save!
      SiteSetting.whispers_allowed_groups = group.id.to_s
      SiteSetting.content_localization_enabled = true
      SiteSetting.content_localization_allowed_groups = group.id.to_s
      SiteSetting.content_localization_allow_author_localization = false
      SiteSetting.shared_drafts_allowed_groups = group.id.to_s
      SiteSetting.shared_drafts_category = category.id
      draft_topic = Fabricate(:topic, category: category)
      Fabricate(:shared_draft, topic: draft_topic, category: Fabricate(:category))

      [private_topic, draft_topic].each do |topic|
        post = Fabricate(:whisper, topic: topic, user: user)
        %w[edit translate].each do |operation|
          channel = PresenceChannel.new("/discourse-presence/#{operation}/#{post.id}")
          expect(channel.can_view?(user_id: user.id)).to eq(true)
          expect(channel.can_enter?(user_id: user.id)).to eq(true)
          expect(channel.can_view?(user_id: user2.id)).to eq(false)
          expect(channel.can_enter?(user_id: user2.id)).to eq(false)
        end
      end
    end

    it "only allows staff when editing a locked post" do
      p = Fabricate(:post, topic: public_topic, user: admin, locked_by_id: Discourse.system_user.id)
      c = PresenceChannel.new("/discourse-presence/edit/#{p.id}")
      expect(c.config.public).to eq(false)
      expect(c.config.allowed_group_ids).to contain_exactly(
        Group::AUTO_GROUPS[:admins],
        Group::AUTO_GROUPS[:moderators],
      )
      expect(c.config.allowed_user_ids).to eq(nil)
    end

    it "allows author, staff, TL4 when editing a public post" do
      p = Fabricate(:post, topic: public_topic, user: user)
      c = PresenceChannel.new("/discourse-presence/edit/#{p.id}")
      expect(c.config.public).to eq(false)
      expect(c.config.allowed_group_ids).to contain_exactly(
        Group::AUTO_GROUPS[:trust_level_4],
        Group::AUTO_GROUPS[:admins],
        Group::AUTO_GROUPS[:moderators],
      )
      expect(c.config.allowed_user_ids).to contain_exactly(user.id)
    end

    it "follows the wiki edit allowed groups site setting" do
      p = Fabricate(:post, topic: public_topic, user: user, wiki: true)
      SiteSetting.edit_wiki_post_allowed_groups = Group::AUTO_GROUPS[:trust_level_3]

      c = PresenceChannel.new("/discourse-presence/edit/#{p.id}")
      expect(c.config.public).to eq(false)
      expect(c.config.allowed_group_ids).to include(Group::AUTO_GROUPS[:trust_level_3])
      expect(c.config.allowed_user_ids).to contain_exactly(user.id)
    end

    it "allows author and staff when editing a private message" do
      post = Fabricate(:post, topic: private_message, user: user)

      c = PresenceChannel.new("/discourse-presence/edit/#{post.id}")
      expect(c.config.public).to eq(false)
      expect(c.config.allowed_group_ids).to contain_exactly(
        Group::AUTO_GROUPS[:admins],
        Group::AUTO_GROUPS[:moderators],
      )
      expect(c.config.allowed_user_ids).to contain_exactly(user.id)
    end

    it "includes all message participants for PM wiki" do
      post = Fabricate(:post, topic: private_message, user: user, wiki: true)

      c = PresenceChannel.new("/discourse-presence/edit/#{post.id}")
      expect(c.config.public).to eq(false)
      expect(c.config.allowed_group_ids).to contain_exactly(
        Group::AUTO_GROUPS[:admins],
        Group::AUTO_GROUPS[:moderators],
        *private_message.allowed_groups.pluck(:id),
      )
      expect(c.config.allowed_user_ids).to contain_exactly(
        user.id,
        *private_message.allowed_users.pluck(:id),
      )
    end

    describe "content_localization_enabled" do
      before { SiteSetting.content_localization_allow_author_localization = false }

      it "handles permissions for translate channel on public topics" do
        post = Fabricate(:post, topic: public_topic, user: user)
        SiteSetting.content_localization_enabled = true
        SiteSetting.content_localization_allowed_groups = group.id

        c = PresenceChannel.new("/discourse-presence/translate/#{post.id}")
        expect(c.config.public).to eq(false)
        expect(c.config.allowed_group_ids).to contain_exactly(
          Group::AUTO_GROUPS[:admins],
          Group::AUTO_GROUPS[:moderators],
          group.id,
        )
        expect(c.config.allowed_user_ids).to eq([])
      end

      it "handles permissions for translate channel on secure category topics" do
        post = Fabricate(:post, topic: private_topic, user: user)
        SiteSetting.content_localization_enabled = true

        c = PresenceChannel.new("/discourse-presence/translate/#{post.id}")
        expect(c.config.public).to eq(false)
        expect(c.config.allowed_group_ids).to contain_exactly(
          Group::AUTO_GROUPS[:admins],
          Group::AUTO_GROUPS[:moderators],
          group.id,
        )
        expect(c.config.allowed_user_ids).to eq([])
      end

      it "handles permissions for translate channel on private messages" do
        post = Fabricate(:post, topic: private_message, user: user)
        SiteSetting.content_localization_enabled = true

        c = PresenceChannel.new("/discourse-presence/translate/#{post.id}")
        expect(c.config.public).to eq(false)
        expect(c.config.allowed_group_ids).to contain_exactly(
          Group::AUTO_GROUPS[:admins],
          Group::AUTO_GROUPS[:moderators],
          group.id,
        )
        expect(c.config.allowed_user_ids).to contain_exactly(
          *private_message.topic_allowed_users.pluck(:user_id),
        )
      end

      it "allows only staff for translate channel when content localization is disabled" do
        post = Fabricate(:post, topic: public_topic, user: user)
        SiteSetting.content_localization_enabled = false

        c = PresenceChannel.new("/discourse-presence/translate/#{post.id}")
        expect(c.config.public).to eq(false)
        expect(c.config.allowed_group_ids).to contain_exactly(
          Group::AUTO_GROUPS[:admins],
          Group::AUTO_GROUPS[:moderators],
        )
        expect(c.config.allowed_user_ids).to eq([])
      end

      it "adds post author to allowed_user_ids for translate channel" do
        post = Fabricate(:post, topic: public_topic, user: user)
        SiteSetting.content_localization_enabled = true
        SiteSetting.content_localization_allow_author_localization = true

        c = PresenceChannel.new("/discourse-presence/translate/#{post.id}")
        expect(c.config.allowed_user_ids).to contain_exactly(user.id)
      end
    end
  end

  describe "PresenceController#get" do
    fab!(:editor, :trust_level_1)
    fab!(:attacker, :trust_level_1)
    fab!(:outside_user, :trust_level_1)

    fab!(:private_group) { Fabricate(:group).tap { |private_group| private_group.add(editor) } }

    fab!(:private_category) { Fabricate(:private_category, group: private_group) }
    fab!(:private_topic) { Fabricate(:topic, category: private_category, user: editor) }
    fab!(:wiki_post) { Fabricate(:post, topic: private_topic, user: editor, wiki: true) }

    before do
      PresenceChannel.clear_all!
      SiteSetting.edit_wiki_post_allowed_groups = Group::AUTO_GROUPS[:trust_level_1]
    end

    after { PresenceChannel.clear_all! }

    it "hides private wiki edit presence from outsiders" do
      channel_name = "/discourse-presence/edit/#{wiki_post.id}"

      sign_in(editor)
      post "/presence/update.json",
           params: {
             client_id: SecureRandom.hex,
             present_channels: [channel_name],
           }
      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(channel_name => true)

      sign_in(attacker)
      get "/presence/get", params: { channels: [channel_name] }
      expect(response.status).to eq(200)
      expect(response.parsed_body[channel_name]).to eq(nil)
    end

    it "hides topic-backed presence from capability groups without topic access" do
      capability_group = Fabricate(:group)
      capability_group.add(editor)
      capability_group.add(outside_user)
      whisper_post = Fabricate(:whisper, topic: private_topic, user: editor)
      editable_post = Fabricate(:post, topic: private_topic, user: editor)
      translation_post = Fabricate(:post, topic: private_topic, user: editor)
      private_message = Fabricate(:private_message_topic, user: editor)
      private_message_whisper = Fabricate(:whisper, topic: private_message, user: editor)
      channel_names = [
        "/discourse-presence/whisper/#{private_topic.id}",
        "/discourse-presence/edit/#{whisper_post.id}",
        "/discourse-presence/edit/#{editable_post.id}",
        "/discourse-presence/translate/#{translation_post.id}",
        "/discourse-presence/whisper/#{private_message.id}",
        "/discourse-presence/edit/#{private_message_whisper.id}",
      ]

      Fabricate(:category_moderation_group, category: private_category, group: capability_group)
      SiteSetting.enable_category_group_moderation = true
      SiteSetting.whispers_allowed_groups = "#{capability_group.id}|#{private_group.id}"
      SiteSetting.content_localization_enabled = true
      SiteSetting.content_localization_allowed_groups = "#{capability_group.id}|#{private_group.id}"

      expect(editor.guardian.can_see?(private_topic)).to eq(true)
      expect(outside_user.guardian.can_see?(private_topic)).to eq(false)

      sign_in(editor)
      post "/presence/update.json",
           params: {
             client_id: SecureRandom.hex,
             present_channels: channel_names,
           }
      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(channel_names.to_h { |channel_name| [channel_name, true] })

      sign_in(outside_user)
      get "/presence/get", params: { channels: channel_names }
      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(channel_names.to_h { |channel_name| [channel_name, nil] })
    end

    it "removes edit and translate presence access when post authors lose topic access" do
      private_group.add(outside_user)
      private_category_post = Fabricate(:post, topic: private_topic, user: outside_user, wiki: true)
      private_message = Fabricate(:private_message_topic, user: editor, recipient: outside_user)
      private_message_post =
        Fabricate(:post, topic: private_message, user: outside_user, wiki: true)
      channel_names = [
        "/discourse-presence/edit/#{private_category_post.id}",
        "/discourse-presence/translate/#{private_category_post.id}",
        "/discourse-presence/edit/#{private_message_post.id}",
        "/discourse-presence/translate/#{private_message_post.id}",
      ]

      SiteSetting.edit_wiki_post_allowed_groups = private_group.id
      SiteSetting.content_localization_enabled = true
      SiteSetting.content_localization_allowed_groups = private_group.id
      SiteSetting.content_localization_allow_author_localization = true

      expect(outside_user.guardian.can_see?(private_topic)).to eq(true)
      expect(outside_user.guardian.can_see?(private_message)).to eq(true)

      sign_in(outside_user)
      post "/presence/update.json",
           params: {
             client_id: SecureRandom.hex,
             present_channels: channel_names,
           }
      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(channel_names.to_h { |channel_name| [channel_name, true] })

      private_group.remove(outside_user)
      private_message.remove_allowed_user(editor, outside_user)
      PresenceChannel.clear_all!

      expect(outside_user.guardian.can_see?(private_topic)).to eq(false)
      expect(outside_user.guardian.can_see?(private_message)).to eq(false)

      sign_in(editor)
      post "/presence/update.json",
           params: {
             client_id: SecureRandom.hex,
             present_channels: channel_names,
           }
      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(channel_names.to_h { |channel_name| [channel_name, true] })

      sign_in(outside_user)
      get "/presence/get", params: { channels: channel_names }
      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(channel_names.to_h { |channel_name| [channel_name, nil] })

      post "/presence/update.json",
           params: {
             client_id: SecureRandom.hex,
             present_channels: channel_names,
           }
      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(
        channel_names.to_h { |channel_name| [channel_name, false] },
      )
    end
  end
end
