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

  describe "policies in posts" do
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

    context "with a policy in the post" do
      fab!(:topic) { Fabricate(:post).topic }

      let(:policy_raw) { <<~MD }
          [policy group=#{group.name}]
          Text
          [/policy]
        MD

      it "ignores a policy nobody submitted, even after an edit changes how it is written and rendered" do
        post = create_post(user: moderator, raw: <<~MD)
          [policy group=#{group.name}]
          ## Rules
          [/policy]
        MD

        post.revise(moderator, { raw: <<~MD }, user_submitted: true)
          ## About

          [policy group="#{group.name}" version="1"]
          ## Rules
          [/policy]
        MD

        expect(PostPolicy.exists?(post: post)).to eq(false)
      end

      it "ignores a policy written over one nobody submitted" do
        post = create_post(user: moderator, raw: policy_raw)
        raw = policy_raw.sub(group.name, Fabricate(:group).name)

        post.revise(moderator, { raw: }, user_submitted: true)

        expect(PostPolicy.exists?(post: post)).to eq(false)
      end

      it "creates a policy after an ignored one is deleted" do
        post = create_post(user: moderator, raw: policy_raw)

        post.revise(moderator, { raw: "Text without a policy" }, user_submitted: true)
        post.revise(moderator, { raw: policy_raw }, user_submitted: true)

        expect(post.reload.post_policy.groups).to contain_exactly(group)
      end

      it "creates a policy after a mistyped group name is corrected" do
        raw = policy_raw.sub(group.name, "mistyped")
        post = create_post(user: moderator, raw:, user_submitted: true)

        post.revise(moderator, { raw: policy_raw }, user_submitted: true)

        expect(post.reload.post_policy.groups).to contain_exactly(group)
      end

      it "removes the group grant when the new owner cannot manage the group" do
        target_group = Fabricate(:group)
        raw = policy_raw.sub("]", " add-users-to-group=#{target_group.name}]")
        post = create_post(user: Fabricate(:admin), raw:, user_submitted: true)

        PostOwnerChanger.new(
          post_ids: [post.id],
          topic_id: post.topic_id,
          new_owner: moderator,
          acting_user: Discourse.system_user,
        ).change_owner!
        post.reload.rebake!

        expect(post.reload.post_policy).to have_attributes(add_users_to_group: nil, groups: [group])
      end

      context "when an edit adds a group grant" do
        fab!(:target_group, :group)

        let(:granting_raw) { policy_raw.sub("]", " add-users-to-group=#{target_group.name}]") }

        before { target_group.add_owner(moderator) }

        it "creates the policy when only the author and admins wrote the text" do
          post = create_post(user: moderator, user_submitted: true)
          post.revise(Fabricate(:admin), { raw: "Text edited by an admin" }, user_submitted: true)

          post.revise(moderator, { raw: granting_raw }, user_submitted: true)

          expect(post.reload.post_policy.add_users_to_group).to eq(target_group.id)
        end

        it "ignores the policy when someone else edited the text, even if they undid it" do
          post = create_post(user: moderator, user_submitted: true)
          original_raw = post.raw
          editor = Fabricate(:trust_level_4)
          post.revise(editor, { raw: "Text edited by someone else" }, user_submitted: true)
          post.revise(editor, { raw: original_raw }, user_submitted: true)

          post.revise(moderator, { raw: granting_raw }, user_submitted: true)

          expect(PostPolicy.exists?(post: post)).to eq(false)
        end

        it "ignores the policy when nobody submitted the text" do
          post = create_post(user: moderator)

          post.revise(moderator, { raw: granting_raw }, user_submitted: true)

          expect(PostPolicy.exists?(post: post)).to eq(false)
        end

        it "ignores the policy when the text was written by a previous owner" do
          post = create_post(user: Fabricate(:admin), user_submitted: true)
          PostOwnerChanger.new(
            post_ids: [post.id],
            topic_id: post.topic_id,
            new_owner: moderator,
            acting_user: Discourse.system_user,
          ).change_owner!

          post.reload.revise(moderator, { raw: granting_raw }, user_submitted: true)

          expect(PostPolicy.exists?(post: post)).to eq(false)
        end
      end

      it "adds groups to an existing policy" do
        added_group = Fabricate(:group)
        raw = policy_raw.sub("group=#{group.name}", "groups=#{group.name},#{added_group.name}")
        post = create_post(user: moderator, raw: policy_raw, user_submitted: true)

        post.revise(moderator, { raw: }, user_submitted: true)

        expect(post.reload.post_policy.groups).to contain_exactly(group, added_group)
      end

      it "does not add groups to an existing policy when the post has another policy" do
        added_group = Fabricate(:group)
        raw = "#{policy_raw}\n#{policy_raw.sub(group.name, added_group.name)}"
        post = create_post(user: moderator, raw:, user_submitted: true)

        post.revise(
          moderator,
          { raw: raw.sub("group=#{group.name}", "groups=#{group.name},#{added_group.name}") },
          user_submitted: true,
        )

        expect(post.reload.post_policy.groups).to contain_exactly(group)
      end

      it "clears the policy when its tag is replaced with HTML" do
        post = create_post(user: moderator, raw: policy_raw, user_submitted: true)

        post.revise(moderator, { raw: <<~HTML }, user_submitted: true)
          <div class="policy" data-group="#{group.name}" data-version="2">
          Text
          </div>
        HTML

        expect(PostPolicy.exists?(post: post)).to eq(false)
      end

      it "ignores a policy hidden in an HTML comment" do
        post = create_post(user: moderator, user_submitted: true, raw: <<~MD)
          <!--
          [policy group=#{Fabricate(:group).name}]
          Text
          [/policy]
          -->

          #{policy_raw}
        MD

        expect(post.post_policy.groups).to contain_exactly(group)
      end

      it "clears the policy when a rewrite nobody submitted names another group" do
        post = create_post(user: moderator, raw: policy_raw, user_submitted: true)

        post.revise(
          moderator,
          { raw: policy_raw.sub(group.name, Fabricate(:group).name) },
          skip_validations: true,
        )

        expect(PostPolicy.exists?(post: post)).to eq(false)
      end

      it "keeps the policy when a group it names is created later" do
        raw = policy_raw.sub("group=#{group.name}", "groups=#{group.name},created_later")
        post = create_post(user: moderator, raw:, user_submitted: true)
        Fabricate(:group, name: "created_later")

        post.rebake!

        expect(post.reload.post_policy.groups).to contain_exactly(group)
      end

      it "keeps a policy added while the previous text was still being processed" do
        post = create_post(user: moderator)
        stale_post = Post.find(post.id)
        post.revise(moderator, { raw: policy_raw }, user_submitted: true)

        DiscourseEvent.trigger(
          :post_process_cooked,
          Nokogiri::HTML5.fragment(stale_post.cooked),
          stale_post,
        )

        expect(PostPolicy.exists?(post: post)).to eq(true)
      end

      it "clears renewal and reminder settings removed from the policy" do
        raw = policy_raw.sub("]", " renew=monthly reminder=weekly]")
        post = create_post(user: moderator, raw:, user_submitted: true)

        post.revise(moderator, { raw: policy_raw }, user_submitted: true)

        expect(post.reload.post_policy).to have_attributes(renew_interval: nil, reminder: nil)
      end

      it "keeps the policy and its acceptances when its post is merged into a later reply" do
        post = create_post(user: moderator, topic:, raw: policy_raw, user_submitted: true)
        PolicyUser.add!(user1, post.post_policy)
        reply = create_post(user: moderator, topic:)

        PostMerger.new(moderator, [post, reply]).merge

        expect(reply.reload.post_policy).to have_attributes(
          groups: contain_exactly(group),
          accepted_by: contain_exactly(user1),
        )
      end

      it "clears the policy when a post with an ignored policy is merged above it" do
        ignored = create_post(user: moderator, topic:, raw: policy_raw)
        post =
          create_post(
            user: moderator,
            topic:,
            raw: policy_raw,
            user_submitted: true,
            skip_validations: true,
          )

        Jobs.run_later!
        PostMerger.new(moderator, [ignored, post]).merge

        expect(Post.find(post.id)).to have_attributes(
          post_policy: nil,
          custom_fields: exclude(DiscoursePolicy::HAS_POLICY),
        )
      end

      it "ignores a new policy submitted with a quote or chat transcript" do
        raws = [
          "[quote]\nText\n[/quote]\n\n#{policy_raw}",
          "[chat quote=\"user;1;2020-01-01T00:00:00Z\"]\nText\n[/chat]\n\n#{policy_raw}",
        ]

        posts = raws.map { |raw| create_post(user: moderator, raw:, user_submitted: true) }

        expect(PostPolicy.exists?(post: posts)).to eq(false)
      end

      it "keeps the policy when a quote is added later" do
        post = create_post(user: moderator, raw: policy_raw, user_submitted: true)

        post.revise(
          moderator,
          { raw: "[quote]\nText\n[/quote]\n\n#{policy_raw}" },
          user_submitted: true,
        )

        expect(PostPolicy.exists?(post: post)).to eq(true)
      end

      it "applies a removed group grant in a post with a quote" do
        target_group = Fabricate(:group)
        target_group.add_owner(moderator)
        raw = "[quote]\nText\n[/quote]\n\n#{policy_raw}"
        granting_policy = policy_raw.sub("]", " add-users-to-group=#{target_group.name}]")
        post = create_post(user: moderator, raw: granting_policy, user_submitted: true)

        post.revise(moderator, { raw: }, user_submitted: true)

        expect(post.reload.post_policy).to have_attributes(add_users_to_group: nil, groups: [group])
      end

      it "ignores a policy written as HTML" do
        post = create_post(user: moderator, user_submitted: true, raw: <<~HTML)
          <div class="policy" data-group="#{group.name}">
          Text
          </div>
        HTML

        expect(PostPolicy.exists?(post: post)).to eq(false)
      end

      it "creates the policy when a queued post is approved as submitted" do
        manager =
          NewPostManager.new(
            moderator,
            raw: policy_raw,
            topic_id: Fabricate(:topic).id,
            user_submitted: true,
          )
        reviewable = Reviewable.find(manager.enqueue.reviewable.id)

        post = reviewable.perform(Discourse.system_user, :approve_post).created_post

        expect(PostPolicy.exists?(post: post)).to eq(true)
      end

      it "ignores a policy a reviewer added to a queued post" do
        manager =
          NewPostManager.new(
            moderator,
            raw: "Text without a policy",
            topic_id: Fabricate(:topic).id,
            user_submitted: true,
          )
        reviewable = Reviewable.find(manager.enqueue.reviewable.id)
        reviewable.update_fields({ payload: { raw: policy_raw } }, Discourse.system_user)

        post = reviewable.perform(Discourse.system_user, :approve_post).created_post

        expect(PostPolicy.exists?(post: post)).to eq(false)
      end

      it "creates a policy without renewal when the renewal settings are out of range" do
        post = create_post(user: moderator, user_submitted: true, raw: <<~MD)
          [policy group=#{group.name} renew=36501 renew-start=999999-01-01]
          Text
          [/policy]
        MD

        expect(post.post_policy).to have_attributes(renew_days: nil, renew_start: nil)
      end

      it "copies the policy when the first post moves to a new topic" do
        post = create_post(user: moderator, raw: policy_raw, user_submitted: true)
        topic = post.topic

        new_topic = topic.move_posts(moderator, [post.id], title: "This is a brand new topic")

        expect(new_topic.first_post.post_policy.groups).to contain_exactly(group)
      end

      it "removes the policy when a wiki first post moves to a new topic" do
        post = create_post(user: moderator, raw: policy_raw, user_submitted: true)
        post.update_column(:wiki, true)

        Jobs.run_later!
        new_topic = post.topic.move_posts(moderator, [post.id], title: "This is a brand new topic")

        expect(new_topic.first_post.custom_fields).not_to include(DiscoursePolicy::HAS_POLICY)
      end
    end

    it "does not persist a policy in a post by the system user" do
      post = create_post(user: Discourse.system_user, user_submitted: true, raw: <<~MD)
        [policy group=#{group.name}]
        Text
        [/policy]
      MD

      expect(PostPolicy.exists?(post: post)).to eq(false)
    end

    it "does not persist a policy in a post received by email" do
      post = create_post(user: moderator, via_email: true, user_submitted: true, raw: <<~MD)
        [policy group=#{group.name}]
        Text
        [/policy]
      MD

      expect(PostPolicy.exists?(post: post)).to eq(false)
    end

    it "persists a policy in a staff whisper" do
      SiteSetting.whispers_allowed_groups = Group::AUTO_GROUPS[:staff]
      topic = Fabricate(:post).topic
      post =
        create_post(
          user: moderator,
          topic:,
          post_type: Post.types[:whisper],
          user_submitted: true,
          raw: <<~MD,
        [policy group=#{group.name}]
        Text
        [/policy]
      MD
        )

      expect(PostPolicy.exists?(post: post)).to eq(true)
    end

    it "removes a policy from an automated notice" do
      notice = create_post(user: moderator, user_submitted: true, raw: <<~MD)
        [policy group=#{group.name}]
        Text
        [/policy]
      MD
      notice.update_column(:action_code, "split_topic")

      expect { notice.rebake! }.to change { PostPolicy.exists?(post: notice) }.from(true).to(false)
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

        post.revise(moderator, { raw: updated_policy }, user_submitted: true)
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

        post.revise(moderator, { raw: updated_policy }, user_submitted: true)
        post_policy.reload

        expect(post_policy.add_users_to_group).to be_nil
      end

      it "does not persist the group that accepting users are added to when it does not exist" do
        updated_policy = <<~MD
          [policy group=#{group.name} add-users-to-group=nonexistent_group_xyz]
            Here's the new policy
          [/policy]
        MD

        post.revise(moderator, { raw: updated_policy }, user_submitted: true)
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

        post.revise(moderator, { raw: updated_policy }, user_submitted: true)
        post_policy.reload

        expect(group2.reload.users).to contain_exactly
      end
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

        wiki_post.revise(admin, { raw: policy_raw }, skip_validations: true, user_submitted: true)
        expect(wiki_post.reload.post_policy).to be_nil

        policy_post = create_post(user: admin, user_submitted: true, raw: policy_raw)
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

        policy_raw = <<~MD
          [policy group=#{group.name} add-users-to-group=#{target_group.name}]
          I agree
          [/policy]
        MD

        post.revise(editor, { raw: policy_raw }, skip_validations: true, user_submitted: true)
        expect(post.reload.post_policy).to be_nil

        audience_group = Fabricate(:group)
        policy_post = create_post(user: admin, user_submitted: true, raw: policy_raw)
        widened_raw =
          policy_raw.sub("group=#{group.name}", "group=#{audience_group.name} version=2")
        policy_post.revise(
          moderator,
          { raw: widened_raw },
          skip_validations: true,
          user_submitted: true,
        )

        expect(policy_post.reload.post_policy).to be_nil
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
