# frozen_string_literal: true

describe DiscoursePolicy do
  fab!(:user1, :user)

  before { enable_current_plugin }

  describe "after_initialize" do
    before { Jobs.run_immediately! }

    it "serializes user options correctly" do
      user1.user_option.update(
        policy_email_frequency: UserOption.policy_email_frequencies[:when_away],
      )

      @plugin = Plugin::Instance.new
      @plugin.add_to_serializer(:user_option, :policy_email_frequency) do
        object.policy_email_frequency
      end

      json = UserSerializer.new(user1, scope: Guardian.new(user1), root: false).as_json

      expect(json[:user_option][:policy_email_frequency]).to eq("when_away")
    end
  end

  describe "post_process_cooked event" do
    before { Jobs.run_immediately! }

    fab!(:group)
    fab!(:moderator)

    it "sets next_renew_at when removing renew-start but not renew" do
      renew_days = 10
      renew_start = 1.day.from_now.to_date
      raw = <<~MD
        [policy group=#{group.name} renew="#{renew_days}" renew-start="#{renew_start.strftime("%F")}"]
          Here's the new policy
        [/policy]
      MD

      post = create_post(user_submitted: true, raw: raw, user: Fabricate(:admin))
      policy = PostPolicy.find_by(post: post)

      expect(policy.renew_days).to eq(renew_days)
      expect(policy.renew_start).to eq(renew_start)
      expect(policy.next_renew_at.to_date).to eq(renew_start)

      updated_policy = <<~MD
        [policy group=#{group.name} renew="#{renew_days}"]
          Here's the new policy
        [/policy]
      MD

      post.revise(post.user, { raw: updated_policy }, user_submitted: true)
      policy = policy.reload

      expect(policy.renew_days).to eq(renew_days)
      expect(policy.renew_start).to be_nil
      expect(policy.next_renew_at).to be_nil
    end

    context "when a policy is inside a blockquote" do
      fab!(:target_group, :group)

      it "does not persist a policy placed inside a blockquote" do
        raw = <<~MD
          [quote="someone, post:1, topic:1"]
          [policy group=#{group.name} add-users-to-group=#{target_group.name}]
            Here's the new policy
          [/policy]
          [/quote]
        MD

        post = create_post(user_submitted: true, raw: raw, user: moderator)

        expect(PostPolicy.find_by(post: post)).to be_nil
      end
    end

    context "when a policy is in a system message" do
      let(:system_message) do
        SystemMessage.create(user1, :plugin_notice, message_title: "Notice", message_raw: <<~MD)
          [policy group=#{group.name}]
          Text
          [/policy]
        MD
      end

      it "does not persist the policy" do
        expect(PostPolicy.find_by(post: system_message)).to be_nil
      end
    end

    context "with add_users_to_group present" do
      fab!(:group2, :group)
      fab!(:post) { Fabricate(:post, user: moderator) }
      fab!(:post_policy) do
        policy = Fabricate(:post_policy, post: post, add_users_to_group: group2.id)
        PostPolicyGroup.create!(post_policy_id: policy.id, group_id: group.id)
        policy
      end

      before { group.add(user1) }

      it "persists the group that accepting users are added to when the post author can manage it" do
        group2.add_owner(moderator)
        updated_policy = <<~MD
          [policy group=#{group.name} add-users-to-group=#{group2.name}]
            Here's the new policy
          [/policy]
        MD

        post.revise(post.user, { raw: updated_policy }, user_submitted: true)
        post_policy.reload

        expect(post_policy.add_users_to_group).to eq(group2.id)
      end

      it "does not persist the group that accepting users are added to when the post author cannot manage it" do
        auto_group = Group.find(Group::AUTO_GROUPS[:admins])

        updated_policy = <<~MD
          [policy group=#{group.name} add-users-to-group=#{auto_group.name}]
            Here's the new policy
          [/policy]
        MD

        post.revise(post.user, { raw: updated_policy }, user_submitted: true)
        post_policy.reload

        expect(post_policy.add_users_to_group).to be_nil
      end

      it "does not persist the group that accepting users are added to when it does not exist" do
        updated_policy = <<~MD
          [policy group=#{group.name} add-users-to-group=nonexistent_group_xyz]
            Here's the new policy
          [/policy]
        MD

        post.revise(post.user, { raw: updated_policy }, user_submitted: true)
        post_policy.reload

        expect(post_policy.add_users_to_group).to be_nil
      end

      it "removes all users from the group upon version change" do
        group2.add(user1)
        PolicyUser.add!(user1, post_policy)

        updated_policy = <<~MD
          [policy group=#{group.name} version=2 add-users-to-group=#{group2.name}]
            Here's the new policy
          [/policy]
        MD

        post.revise(post.user, { raw: updated_policy }, user_submitted: true)
        post_policy.reload

        expect(group2.reload.users).to contain_exactly
      end
    end

    it "does not announce group removals when the version change is rejected" do
      target_group = Fabricate(:group)
      accepted_user = Fabricate(:user, groups: [group, target_group])
      admin = Fabricate(:admin)
      raw = <<~MD
        [policy group=#{group.name} add-users-to-group=#{target_group.name}]
        I agree
        [/policy]
      MD
      post = create_post(user: admin, raw: raw, user_submitted: true)
      PolicyUser.add!(accepted_user, post.post_policy)
      watched_word = Fabricate(:watched_word, action: WatchedWord.actions[:block])

      events =
        DiscourseEvent.track_events(:user_removed_from_group) do
          post.revise(
            admin,
            { raw: "#{raw.sub("[policy", "[policy version=2")}\n#{watched_word.word}" },
            user_submitted: true,
          )
        end

      expect(post.errors).to be_present
      expect(events).to be_empty
    end

    context "when nobody submitted the policy" do
      fab!(:admin)

      let(:policy_raw) { <<~MD }
          [policy group=#{group.name}]
          I agree
          [/policy]
        MD

      it "ignores a policy in generated text, even after the author edits the text around it" do
        post = create_post(user: admin, raw: policy_raw)

        post.revise(admin, { raw: "Introduction\n\n#{policy_raw}" }, user_submitted: true)

        expect(PostPolicy.exists?(post: post)).to eq(false)
      end

      it "ignores a policy that was never applied, even when an edit changes its options" do
        post = create_post(user: admin, raw: policy_raw.sub("group=", "reminder=weekly group="))

        post.revise(admin, { raw: policy_raw }, user_submitted: true)

        expect(PostPolicy.exists?(post: post)).to eq(false)
      end

      it "ignores a quoted policy after an edit removes the quote" do
        post =
          create_post(user: admin, raw: "[quote]\n#{policy_raw}\n[/quote]", user_submitted: true)

        post.revise(admin, { raw: policy_raw }, user_submitted: true)

        expect(PostPolicy.exists?(post: post)).to eq(false)
      end

      it "ignores a policy placed after a quote" do
        post =
          create_post(
            user: admin,
            raw: "[quote]\nText\n[/quote]\n\n#{policy_raw}",
            user_submitted: true,
          )

        expect(PostPolicy.exists?(post: post)).to eq(false)
      end

      it "ignores a policy placed after a quote header that renders as nothing" do
        post = create_post(user: admin, raw: <<~MD, user_submitted: true)
          [quote="a]: /b (, post:1, topic:1"]
          )
          #{policy_raw}
          [quote]
          [/quote]
        MD

        expect(PostPolicy.exists?(post: post)).to eq(false)
      end

      it "ignores a policy placed after a quote, even below an HTML comment with the same policy" do
        post = create_post(user: admin, raw: <<~MD, user_submitted: true)
          <!--
          #{policy_raw}
          -->

          [quote]
          Text
          [/quote]

          #{policy_raw}
        MD

        expect(PostPolicy.exists?(post: post)).to eq(false)
      end

      it "ignores a policy in an AI conversation" do
        post = create_post(user: admin, raw: <<~MD, user_submitted: true)
          [details="Summary" ai]
          #{policy_raw}
          [/details]
        MD

        expect(PostPolicy.exists?(post: post)).to eq(false)
      end

      it "ignores a generated group grant when the author changes the version" do
        target_group = Fabricate(:group)
        post = create_post(user: admin, raw: policy_raw, user_submitted: true)
        generated_raw = policy_raw.sub("]", " add-users-to-group=#{target_group.name}]")
        post.revise(Discourse.system_user, raw: generated_raw)

        post.revise(
          admin,
          { raw: generated_raw.sub("[policy", "[policy version=2") },
          user_submitted: true,
        )

        expect(post.reload.post_policy.add_users_to_group).to eq(nil)
      end

      it "ignores a policy written as HTML" do
        html_policy = "<div class='policy' data-group='#{group.name}'>I agree</div>"

        post = create_post(user: admin, raw: html_policy, user_submitted: true)

        expect(PostPolicy.exists?(post: post)).to eq(false)
      end

      it "ignores a policy in a code block that contains a quote, even after an unrelated edit" do
        hidden = "[code]\n#{policy_raw}\n[quote]\nText\n[/quote]\n[/code]"
        post = create_post(user: admin, raw: hidden)

        post.revise(admin, { raw: "Introduction\n\n#{hidden}" }, user_submitted: true)

        expect(PostPolicy.exists?(post: post)).to eq(false)
      end
    end

    it "applies a policy that follows a link and contains a quote" do
      post = create_post(user: Fabricate(:admin), raw: <<~MD, user_submitted: true)
        Read the [Chat guidelines](https://example.com), the [Quote: pricing](https://example.com) form and `[chat]` first.

        [policy group=#{group.name} version="Orders < $100"]
        [quote]
        Text
        [/quote]
        [/policy]
      MD

      expect(post.reload.post_policy).to have_attributes(groups: [group], version: "Orders < $100")
    end

    it "applies an edit that restores the policy from before the previous edit" do
      admin = Fabricate(:admin)
      raw = "[policy group=#{group.name}]\nI agree\n[/policy]"
      post = create_post(user: admin, raw: raw, user_submitted: true)
      post.revise(admin, { raw: raw.sub(group.name, Fabricate(:group).name) }, user_submitted: true)

      post.revise(admin, { raw: raw, edit_reason: "Correction" }, user_submitted: true)

      expect(post.reload.post_policy.groups).to contain_exactly(group)
    end

    it "applies a version change when a quote below has the same policy" do
      admin = Fabricate(:admin)
      raw = "[policy group=#{group.name} version=2]\nI agree\n[/policy]"
      new_raw = raw.sub("version=2", "version=3")
      quote = "\n\n[quote]\n#{new_raw}\n[/quote]"
      post = create_post(user: admin, raw: raw + quote, user_submitted: true)

      post.revise(admin, { raw: new_raw + quote }, user_submitted: true)

      expect(post.reload.post_policy.version).to eq("3")
    end

    it "clears the policy when an edit leaves only another policy that was never applied" do
      admin = Fabricate(:admin)
      other_policy = "[policy group=#{Fabricate(:group).name}]\nI agree\n[/policy]"
      raw = "[policy group=#{group.name}]\nI agree\n[/policy]\n\n#{other_policy}"
      post = create_post(user: admin, raw: raw, user_submitted: true)

      post.revise(admin, { raw: other_policy }, user_submitted: true)

      expect(PostPolicy.exists?(post: post)).to eq(false)
    end

    it "clears the reminder and the renewal when an edit removes them" do
      admin = Fabricate(:admin)
      raw = "[policy group=#{group.name} reminder=weekly renew=monthly]\nI agree\n[/policy]"
      post = create_post(user: admin, raw: raw, user_submitted: true)

      post.revise(
        admin,
        { raw: raw.sub(" reminder=weekly renew=monthly", "") },
        user_submitted: true,
      )

      expect(post.reload.post_policy).to have_attributes(reminder: nil, renew_interval: nil)
    end

    it "keeps a policy submitted while an earlier version of the post is processed" do
      post = create_post(user: moderator, raw: "Text without a policy", user_submitted: true)
      earlier_post = Post.find(post.id)
      post.revise(
        moderator,
        { raw: "[policy group=#{group.name}]\nI agree\n[/policy]" },
        user_submitted: true,
      )

      CookedPostProcessor.new(earlier_post).post_process

      expect(PostPolicy.exists?(post: post)).to eq(true)
    end

    it "keeps the policy when the first post moves to a new topic" do
      target_group = Fabricate(:group)
      admin = Fabricate(:admin)
      post = create_post(user: admin, raw: <<~MD, user_submitted: true)
        [policy group=#{group.name} add-users-to-group=#{target_group.name}]
        I agree
        [/policy]
      MD

      new_topic = post.topic.move_posts(admin, [post.id], title: "A new topic for the policy")
      new_post = new_topic.first_post
      new_post.rebake!

      expect(new_post.reload.post_policy).to have_attributes(
        add_users_to_group: target_group.id,
        groups: [group],
      )
    end

    context "when a post is a wiki" do
      fab!(:admin)
      fab!(:target_group, :group)

      it "does not persist a policy introduced via an unvalidated revision and cleans up legacy wiki policies" do
        wiki_post = Fabricate(:post, user: admin, wiki: true, raw: "Wiki body")
        policy_raw = <<~MD
          [policy group=#{group.name} add-users-to-group=#{target_group.name}]
          I agree
          [/policy]
        MD

        wiki_post.revise(Discourse.system_user, { raw: policy_raw }, skip_validations: true)
        expect(wiki_post.reload.post_policy).to be_nil

        policy_post = create_post(user_submitted: true, user: admin, raw: policy_raw)
        policy_post.update_column(:wiki, true)
        policy_post.rebake!
        expect(policy_post.reload.post_policy).to be_nil
      end
    end

    context "when a post is edited by another user" do
      fab!(:admin)
      fab!(:editor, :trust_level_4)
      fab!(:target_group, :group)

      it "blocks editors without permission from creating a policy or widening a target group grant via unvalidated revision" do
        post = Fabricate(:post, user: admin, raw: "Original text")
        post.revise(editor, { raw: "Edited text" })

        policy_raw = <<~MD
          [policy group=#{group.name} add-users-to-group=#{target_group.name}]
          I agree
          [/policy]
        MD

        post.revise(Discourse.system_user, { raw: policy_raw }, skip_validations: true)
        expect(post.reload.post_policy).to be_nil

        audience_group = Fabricate(:group)
        policy_post = create_post(user_submitted: true, user: admin, raw: policy_raw)
        policy_post.revise(moderator, { raw: "#{policy_raw}\nExtra line" })

        widened_raw =
          policy_raw.sub("group=#{group.name}", "group=#{audience_group.name} version=2")
        policy_post.revise(Discourse.system_user, { raw: widened_raw }, skip_validations: true)

        policy_post.reload
        expect(policy_post.post_policy.groups).to contain_exactly(group)
        expect(policy_post.post_policy.version).to be_nil

        policy_node = Nokogiri::HTML5.fragment(policy_post.cooked).at_css(".policy")
        expect(policy_node["data-groups"]).to eq(group.name)
        expect(policy_node["data-group"]).to be_nil
        expect(policy_node["data-version"]).to eq("1")
      end
    end
  end

  describe "policy validation" do
    fab!(:policy_group, :group)
    fab!(:moderator)
    fab!(:acting_user, :user)

    let(:policy_raw) { <<~MD }
        [policy group=#{policy_group.name}]
        I agree
        [/policy]
      MD

    before do
      Jobs.run_immediately!
      SiteSetting.create_policy_allowed_groups = "#{policy_group.id}"
    end

    it "blocks unauthorized users from modifying policy blocks" do
      policy_group.add(moderator)
      post = create_post(raw: "Original content", user: moderator)

      result = post.revise(acting_user, { raw: policy_raw })

      expect(result).to eq(false)
      expect(post.errors[:base]).to include(I18n.t("discourse_policy.errors.no_policy_permission"))
    end
  end

  describe "current user serializer extensions" do
    let(:serializer) { CurrentUserSerializer.new(user1, scope: Guardian.new(user1)) }

    fab!(:group)

    before { SiteSetting.create_policy_allowed_groups = "1|2|#{group.id}" }

    it "returns false when user is not in a policy creation group" do
      expect(serializer.can_create_policy).to be_falsey
    end

    it "returns true when user is in a policy creation group" do
      group.add(user1)

      expect(serializer.can_create_policy).to be_truthy
    end
  end

  describe "deprecated settings" do
    let(:fake_logger) { FakeLogger.new }

    before { Rails.logger.broadcast_to(fake_logger) }

    after { Rails.logger.stop_broadcasting_to(fake_logger) }

    it "logs deprecation warning" do
      SiteSetting.policy_restrict_to_staff_posts

      expect(fake_logger.warnings[0]).to include(
        "DEPRECATION NOTICE: `SiteSetting.policy_restrict_to_staff_posts` has been deprecated. Please use `SiteSetting.create_policy_allowed_groups` instead. (removal in Discourse 3.7.0)",
      )
    end
  end
end
