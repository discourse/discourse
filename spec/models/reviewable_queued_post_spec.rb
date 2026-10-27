# frozen_string_literal: true

RSpec.describe ReviewableQueuedPost, type: :model do
  fab!(:category)
  fab!(:moderator) { Fabricate(:moderator, refresh_auto_groups: true) }
  fab!(:admin)

  describe "#cooked" do
    it "renders raw content when present" do
      reviewable = ReviewableQueuedPost.new(payload: { "raw" => "**Hello**" })

      expect(reviewable.cooked).to eq("<p><strong>Hello</strong></p>")

      reviewable.payload = {}
      expect(reviewable.cooked).to be_nil
      reviewable.payload = nil
      expect(reviewable.cooked).to be_nil
    end
  end

  describe "#actions_for" do
    it "requires classification for rejecting queued content or restricting its author" do
      reviewable = Fabricate(:reviewable_queued_post_topic)

      actions = reviewable.actions_for(admin.guardian).to_a

      expect(actions.select(&:dsa_classification_required).map(&:server_action)).to contain_exactly(
        "reject_post",
        "reject_and_suspend",
        "reject_and_silence",
        "delete_user",
        "delete_user_block",
      )
    end

    it "names the approve action outright once the queued post is rejected, with consistent answers" do
      SiteSetting.review_queue_consistent_answers = true
      reviewable = Fabricate(:reviewable_queued_post, status: Reviewable.statuses[:rejected])

      actions = reviewable.actions_for(admin.guardian).to_a

      expect(actions.map { |action| [action.server_action, action.label] }).to include(
        %w[approve_post reviewables.actions.approve_post.action_title],
      )
    end

    it "names both actions for a new topic" do
      SiteSetting.review_queue_consistent_answers = true
      reviewable = Fabricate(:reviewable_queued_post_topic)

      actions = reviewable.actions_for(moderator.guardian)

      expect(actions.bundles.first.label).to eq("reviewables.actions.deny_topic.title")
      expect(actions.to_a.find { |action| action.server_action == "approve_post" }.label).to eq(
        "reviewables.actions.approve_topic.title",
      )
    end

    it "keeps the closed-topic confirmation on Approve post" do
      SiteSetting.review_queue_consistent_answers = true
      reviewable = Fabricate(:reviewable_queued_post, topic: Fabricate(:topic, closed: true))

      action =
        reviewable
          .actions_for(moderator.guardian)
          .to_a
          .find { |candidate| candidate.server_action == "approve_post_closed" }

      expect(action.label).to eq("reviewables.actions.approve_post.action_title")
      expect(action.confirm_message).to eq("reviewables.actions.approve_post_closed.confirm")
    end
  end

  describe "#save!" do
    it "retains uploads in rendered output and omitted form answers while pending review" do
      rendered_upload = Fabricate(:upload)
      omitted_upload = Fabricate(:upload)
      template =
        Fabricate(
          :form_template,
          template: [{ id: "attachment", type: "upload" }].as_json.to_yaml,
          output_template: "A submission with ![image](#{rendered_upload.short_url})",
        )
      submission =
        FormTemplate::Submission.from_template(
          template,
          answers: {
            "attachment" => "![attachment](#{omitted_upload.short_url})",
          },
        )

      reviewable =
        Fabricate(
          :reviewable_queued_post_topic,
          payload: {
            raw: submission.render,
            form_data: submission.to_h,
            title: "A form submission awaiting review",
          },
        )

      expect(
        UploadReference.where(target_type: "ReviewableQueuedPost", target_id: reviewable.id).pluck(
          :upload_id,
        ),
      ).to contain_exactly(rendered_upload.id, omitted_upload.id)
    end
  end

  describe "creating a post" do
    fab!(:topic) { Fabricate(:topic, category: category) }
    let(:reviewable) { Fabricate(:reviewable_queued_post, topic: topic) }

    context "when creating" do
      it "triggers queued_post_created" do
        event = DiscourseEvent.track(:queued_post_created) { reviewable.save! }
        expect(event).to be_present
        expect(event[:params][0]).to eq(reviewable)
      end

      it "returns the appropriate create options" do
        create_options = reviewable.create_options

        expect(create_options[:topic_id]).to eq(topic.id)
        expect(create_options[:raw]).to eq("hello world post contents.")
        expect(create_options[:reply_to_post_number]).to eq(1)
        expect(create_options[:via_email]).to eq(true)
        expect(create_options[:raw_email]).to eq("store_me")
        expect(create_options[:auto_track]).to eq(true)
        expect(create_options[:custom_fields]).to eq("hello" => "world")
        expect(create_options[:cooking_options]).to eq(cat: "hat")
        expect(create_options[:cook_method]).to eq(Post.cook_methods[:raw_html])
        expect(create_options[:not_create_option]).to eq(nil)
        expect(create_options[:image_sizes]).to eq(
          "http://foo.bar/image.png" => {
            "width" => 0,
            "height" => 222,
          },
        )
      end
    end

    describe "actions" do
      context "with approve_post" do
        it "triggers an extensibility event" do
          event =
            DiscourseEvent.track(:approved_post) { reviewable.perform(moderator, :approve_post) }
          expect(event).to be_present
          expect(event[:params].first).to eq(reviewable)
        end

        it "creates a post" do
          topic_count, post_count = Topic.count, Post.count
          result = nil

          Jobs.run_immediately!
          event =
            DiscourseEvent.track(:before_create_notifications_for_users) do
              result = reviewable.perform(moderator, :approve_post)
            end

          expect(result.success?).to eq(true)
          expect(result.created_post).to be_present
          expect(event).to be_present
          expect(result.created_post).to be_valid
          expect(result.created_post.topic).to eq(topic)
          expect(result.created_post.custom_fields["hello"]).to eq("world")
          expect(result.created_post_topic).to eq(topic)
          expect(result.created_post.user).to eq(reviewable.target_created_by)
          expect(reviewable.target_id).to eq(result.created_post.id)

          expect(Topic.count).to eq(topic_count)
          expect(Post.count).to eq(post_count + 1)

          notifications =
            Notification.where(
              user: reviewable.target_created_by,
              notification_type: Notification.types[:post_approved],
            )
          expect(notifications).to be_present

          # We can't approve twice
          expect { reviewable.perform(moderator, :approve_post) }.to raise_error(
            Reviewable::InvalidAction,
          )
        end

        it "skips validations" do
          reviewable.payload["raw"] = "x"
          result = reviewable.perform(moderator, :approve_post)
          expect(result.created_post).to be_present
        end

        it "Allows autosilenced users to post" do
          newuser = reviewable.created_by
          newuser.update!(trust_level: 0)
          post = Fabricate(:post, user: newuser)
          PostActionCreator.spam(moderator, post)
          Reviewable.set_priorities(high: 1.0)
          SiteSetting.silence_new_user_sensitivity = Reviewable.sensitivities[:low]
          SiteSetting.num_users_to_silence_new_user = 1
          expect(Guardian.new(newuser).can_create_post?(topic)).to eq(false)

          result = reviewable.perform(moderator, :approve_post)
          expect(result.success?).to eq(true)
        end

        context "when the author is silenced" do
          let(:author) { reviewable.target_created_by }

          it "unsilences the author when a staff member approves" do
            UserSilencer.silence(author, admin, reason: "unrelated")

            reviewable.perform(moderator, :approve_post)

            expect(author.reload).not_to be_silenced
          end

          context "with a category group moderator" do
            fab!(:group_user)

            let(:category_moderator) { group_user.user }

            before do
              SiteSetting.enable_category_group_moderation = true
              Fabricate(:category_moderation_group, category:, group: group_user.group)
              reviewable.update!(category:)
            end

            it "lifts the auto-silence triggered by the queued post" do
              UserSilencer.auto_silence(
                author,
                Discourse.system_user,
                keep_posts: true,
                reviewable_id: reviewable.id,
              )

              reviewable.perform(category_moderator, :approve_post)

              expect(author.reload).not_to be_silenced
            end

            it "keeps an unrelated silence" do
              UserSilencer.silence(author, admin, reason: "unrelated")

              result = reviewable.perform(category_moderator, :approve_post)

              expect(result.success?).to eq(true)
              expect(author.reload).to be_silenced
            end

            it "keeps a silence imposed by staff rejecting the queued post" do
              reviewable.perform(
                admin,
                :reject_and_silence,
                reason: "spam",
                silenced_till: 2.days.from_now,
              )

              result = reviewable.reload.perform(category_moderator, :approve_post)

              expect(result.success?).to eq(true)
              expect(author.reload).to be_silenced
            end

            it "keeps a silence imposed after the auto-silence" do
              UserSilencer.auto_silence(
                author,
                Discourse.system_user,
                keep_posts: true,
                reviewable_id: reviewable.id,
              )
              author.update!(silenced_till: nil)
              UserSilencer.silence(author, admin, reason: "unrelated")

              reviewable.perform(category_moderator, :approve_post)

              expect(author.reload).to be_silenced
            end
          end
        end

        it "logs a staff action linked to the reviewable" do
          expect { reviewable.perform(moderator, :approve_post) }.to change {
            UserHistory.where(
              action: UserHistory.actions[:post_approved],
              reviewable_id: reviewable.id,
            ).count
          }.by(1)
        end
      end

      context "with reject_post" do
        it "triggers an extensibility event" do
          event =
            DiscourseEvent.track(:rejected_post) { reviewable.perform(moderator, :reject_post) }
          expect(event).to be_present
          expect(event[:params].first).to eq(reviewable)
        end

        it "doesn't create a post" do
          post_count = Post.count
          result = reviewable.perform(moderator, :reject_post)
          expect(result.success?).to eq(true)
          expect(result.created_post).to be_nil
          expect(Post.count).to eq(post_count)

          # We can't reject twice
          expect { reviewable.perform(moderator, :reject_post) }.to raise_error(
            Reviewable::InvalidAction,
          )
        end

        it "logs a staff action linked to the reviewable" do
          expect { reviewable.perform(moderator, :reject_post) }.to change {
            UserHistory.where(
              action: UserHistory.actions[:post_rejected],
              reviewable_id: reviewable.id,
            ).count
          }.by(1)
        end
      end

      context "with revise_and_reject_post" do
        fab!(:contact_group, :group)
        fab!(:contact_user, :moderator)

        before do
          SiteSetting.site_contact_group_name = contact_group.id.to_s
          SiteSetting.site_contact_username = contact_user.username
        end

        it "doesn't create the post the user intended" do
          post_count = Post.public_posts.count
          result = reviewable.perform(moderator, :revise_and_reject_post)
          expect(result.success?).to eq(true)
          expect(result.created_post).to be_nil
          expect(Post.public_posts.count).to eq(post_count)
        end

        context "when the dsa_reporting_enabled site setting is enabled" do
          before do
            enable_dsa_reporting
            SiteSetting.dsa_moderation_appeal_email = "appeals@example.com"
          end

          it "includes appeal instructions in the feedback message" do
            reviewable.perform(
              moderator,
              :revise_and_reject_post,
              revise_reason: "Duplicate",
              revise_feedback: "This is old news",
            )

            expect(Post.last.raw).to include("To appeal this decision, contact appeals@example.com")
          end
        end

        it "creates a private message to the creator of the post" do
          args = { revise_reason: "Duplicate", revise_feedback: "This is old news" }
          expect { reviewable.perform(moderator, :revise_and_reject_post, args) }.to change {
            Topic.where(archetype: Archetype.private_message).count
          }

          topic = Topic.where(archetype: Archetype.private_message).last
          expect(topic.title).to eq(
            I18n.t(
              "system_messages.reviewable_queued_post_revise_and_reject.subject_template",
              topic_title: reviewable.topic.title,
            ),
          )
          translation_params = {
            username: reviewable.target_created_by.username,
            topic_title: reviewable.topic.title,
            topic_url: reviewable.topic.url,
            reason: args[:revise_reason],
            feedback: args[:revise_feedback],
            original_post: reviewable.payload["raw"],
            site_name: SiteSetting.title,
            edit_instructions:
              I18n.t("system_messages.reviewable_queued_post_revise_and_reject_edit_post"),
          }
          expect(topic.topic_allowed_users.pluck(:user_id)).to include(contact_user.id)
          expect(topic.topic_allowed_groups.pluck(:group_id)).to include(contact_group.id)
          expect(topic.first_post.raw.chomp).to eq(
            I18n.t(
              "system_messages.reviewable_queued_post_revise_and_reject.text_body_template",
              translation_params,
            ).chomp,
          )
          expect(topic.first_post.raw).to include("reply to this message")
        end

        it "supports sending a custom revise reason" do
          args = {
            revise_reason: "Other...",
            revise_feedback: "This is old news",
            revise_custom_reason: "Boring",
          }
          expect { reviewable.perform(moderator, :revise_and_reject_post, args) }.to change {
            Topic.where(archetype: Archetype.private_message).count
          }
          topic = Topic.where(archetype: Archetype.private_message).last

          expect(topic.topic_allowed_users.pluck(:user_id)).to include(contact_user.id)
          expect(topic.topic_allowed_groups.pluck(:group_id)).to include(contact_group.id)
          expect(topic.first_post.raw).not_to include("Other...")
          expect(topic.first_post.raw).to include("Boring")
        end

        context "when no site contact user is configured" do
          before do
            SiteSetting.site_contact_group_name = ""
            SiteSetting.site_contact_username = ""
          end

          it "omits reply instructions from the PM" do
            args = { revise_reason: "Duplicate", revise_feedback: "This is old news" }
            reviewable.perform(moderator, :revise_and_reject_post, args)

            topic = Topic.where(archetype: Archetype.private_message).last
            expect(topic.first_post.raw).not_to include("reply to this message")
          end
        end

        context "when the topic is nil in the case of a new topic being created" do
          let(:reviewable) { Fabricate(:reviewable_queued_post_topic) }

          it "sends revision feedback for the rejected new topic" do
            args = { revise_reason: "Duplicate", revise_feedback: "This is old news" }
            expect { reviewable.perform(moderator, :revise_and_reject_post, args) }.to change {
              Topic.where(archetype: Archetype.private_message).count
            }
            topic = Topic.where(archetype: Archetype.private_message).last

            expect(topic.title).to eq(
              I18n.t(
                "system_messages.reviewable_queued_post_revise_and_reject_new_topic.subject_template",
                topic_title: reviewable.payload["title"],
              ),
            )
            translation_params = {
              username: reviewable.target_created_by.username,
              topic_title: reviewable.payload["title"],
              topic_url: nil,
              reason: args[:revise_reason],
              feedback: args[:revise_feedback],
              original_post: reviewable.payload["raw"],
              site_name: SiteSetting.title,
              edit_instructions:
                I18n.t("system_messages.reviewable_queued_post_revise_and_reject_edit_topic"),
            }
            expect(topic.first_post.raw.chomp).to eq(
              I18n.t(
                "system_messages.reviewable_queued_post_revise_and_reject_new_topic.text_body_template",
                translation_params,
              ).chomp,
            )
          end
        end
      end

      context "with delete_user" do
        it "deletes the user and rejects the post" do
          other_reviewable =
            Fabricate(:reviewable_queued_post, created_by: reviewable.target_created_by)

          result = reviewable.perform(moderator, :delete_user)
          expect(result.success?).to eq(true)
          expect(User.find_by(id: reviewable.target_created_by)).to be_blank

          expect(result.remove_reviewable_ids).to include(reviewable.id)
          expect(result.remove_reviewable_ids).to include(other_reviewable.id)

          expect(ReviewableQueuedPost.where(id: reviewable.id)).to be_present
          expect(ReviewableQueuedPost.where(id: other_reviewable.id)).to be_blank
        end

        it "keeps flags the user shares with other flaggers" do
          shared =
            Fabricate(
              :reviewable_flagged_post,
              created_by: reviewable.target_created_by,
              reviewable_scores: [Fabricate.build(:reviewable_score, status: :pending)],
            )

          result = reviewable.perform(moderator, :delete_user)

          expect(result.remove_reviewable_ids).not_to include(shared.id)
          expect(shared.reload).to be_pending
        end
      end

      it "includes a retained profile report closed by Delete and block in the queue update" do
        report = Fabricate(:reviewable_flagged_profile, created_by: reviewable.target_created_by)
        Fabricate(:dsa_statement_of_record, reviewable_id: report.id)

        result = reviewable.perform(moderator, :delete_and_block_user)

        expect(report.reload).to be_ignored
        expect(result.remove_reviewable_ids).to include(report.id)
        expect(result.affected_reviewable_ids).to include(report.id)
      end
    end
  end

  describe "creating a topic" do
    let(:reviewable) { Fabricate(:reviewable_queued_post_topic, category: category) }

    before do
      SiteSetting.tagging_enabled = true
      SiteSetting.create_tag_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
      SiteSetting.tag_topic_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
    end

    context "when editing" do
      it "is editable and returns the fields" do
        fields = reviewable.editable_for(Guardian.new(moderator))
        expect(fields.has?("category_id")).to eq(true)
        expect(fields.has?("payload.raw")).to eq(true)
        expect(fields.has?("payload.title")).to eq(true)
        expect(fields.has?("payload.tags")).to eq(true)
      end

      it "is editable by a category group reviewer" do
        fields = reviewable.editable_for(Guardian.new(Fabricate(:user)))
        expect(fields.has?("category_id")).to eq(false)
        expect(fields.has?("payload.raw")).to eq(true)
        expect(fields.has?("payload.title")).to eq(true)
        expect(fields.has?("payload.tags")).to eq(true)
      end
    end

    it "returns the appropriate create options for a topic" do
      create_options = reviewable.create_options
      expect(create_options[:category]).to eq(reviewable.category.id)
      expect(create_options[:archetype]).to eq("regular")
    end

    it "normalizes tag objects to strings in create_options" do
      reviewable.payload["tags"] = [
        { "id" => 1, "name" => "tag-one", "count" => 5 },
        { "id" => 2, "name" => "tag-two", "count" => 10 },
      ]

      create_options = reviewable.create_options

      expect(create_options[:tags]).to eq(%w[tag-one tag-two])
    end

    it "creates the post and topic when approved" do
      topic_count, post_count = Topic.count, Post.count
      result = reviewable.perform(moderator, :approve_post)

      expect(result.success?).to eq(true)
      expect(result.created_post).to be_present
      expect(result.created_post).to be_valid
      expect(result.created_post_topic).to be_present
      expect(result.created_post_topic).to be_valid
      expect(reviewable.target_id).to eq(result.created_post.id)
      expect(reviewable.topic_id).to eq(result.created_post_topic.id)

      expect(Topic.count).to eq(topic_count + 1)
      expect(Post.count).to eq(post_count + 1)
    end

    it "creates a topic with staff tag when approved" do
      hidden_tag = Fabricate(:tag)
      Fabricate(:tag_group, permissions: { "staff" => 1 }, tag_names: [hidden_tag.name])
      reviewable.payload["tags"] += [hidden_tag.name]

      result = reviewable.perform(moderator, :approve_post)

      expect(result.success?).to eq(true)
      expect(result.created_post_topic).to be_present
      expect(result.created_post_topic).to be_valid
      expect(reviewable.topic_id).to eq(result.created_post_topic.id)
      expect(result.created_post_topic.tags.pluck(:name)).to match_array(reviewable.payload["tags"])
    end

    it "approves successfully when tags are stored as objects instead of strings" do
      tag1 = Fabricate(:tag, name: "tag-one")
      tag2 = Fabricate(:tag, name: "tag-two")
      reviewable.payload["tags"] = [
        { "id" => tag1.id, "name" => "tag-one", "count" => 5 },
        { "id" => tag2.id, "name" => "tag-two", "count" => 10 },
      ]
      reviewable.save!

      result = reviewable.perform(moderator, :approve_post)

      expect(result.success?).to eq(true)
      expect(result.created_post_topic.tags.pluck(:name)).to contain_exactly("tag-one", "tag-two")
    end

    it "does not create the post and topic when rejected" do
      topic_count, post_count = Topic.count, Post.count
      result = reviewable.perform(moderator, :reject_post)

      expect(result.success?).to eq(true)
      expect(result.created_post).to be_blank
      expect(result.created_post_topic).to be_blank

      expect(Topic.count).to eq(topic_count)
      expect(Post.count).to eq(post_count)
    end

    it "remaps tags with synonyms when approved" do
      Fabricate(:tag, name: "syntag", target_tag: Fabricate(:tag, name: "maintag"))
      reviewable.payload["tags"] += ["syntag"]

      result = reviewable.perform(moderator, :approve_post)

      expect(result.success?).to eq(true)
      expect(result.created_post_topic.tags.pluck(:name)).to match_array(%w[cool neat maintag])
    end
  end

  describe "Callbacks" do
    context "when creating a new pending reviewable" do
      let(:reviewable) do
        Fabricate.build(
          :reviewable_queued_post_topic,
          category: category,
          created_by: moderator,
          target_created_by: user,
        )
      end
      let(:user) { Fabricate(:user) }
      let(:user_stats) { user.user_stat }

      it "updates user stats" do
        user_stats.expects(:update_pending_posts)
        reviewable.save!
      end
    end

    context "when updating an existing reviewable" do
      fab!(:reviewable) { Fabricate(:reviewable_queued_post_topic, category: category) }
      let(:user_stats) { reviewable.target_created_by.user_stat }

      context "when status changes from 'pending' to something else" do
        it "updates user stats" do
          user_stats.expects(:update_pending_posts)
          reviewable.update!(status: :approved)
        end
      end

      context "when status doesn’t change" do
        it "doesn’t update user stats" do
          user_stats.expects(:update_pending_posts).never
          reviewable.update!(score: 10)
        end
      end

      it "uses bundle structure" do
        actions = reviewable.actions_for(Guardian.new(admin))
        bundle_ids = actions.bundles.map(&:id)

        expect(bundle_ids).to include("#{reviewable.id}-reject-post")
        expect(bundle_ids).not_to include("#{reviewable.id}-post-actions")
        expect(bundle_ids).not_to include("#{reviewable.id}-user-actions")
      end

      it "includes actions" do
        actions = reviewable.actions_for(Guardian.new(admin))
        action_names = actions.to_a.map(&:action_name)

        expect(action_names).to include("approve_post")
        expect(action_names).to include("reject_post")
        expect(action_names).to include("revise_and_reject_post")
        expect(action_names).to include("delete_user")
        expect(action_names).to include("delete_user_block")
      end
    end
  end

  describe "actions when the author no longer exists" do
    fab!(:reviewable, :reviewable_queued_post)

    it "only offers rejecting the post" do
      reviewable.update_column(:target_created_by_id, nil)

      actions = reviewable.actions_for(Guardian.new(moderator))
      bundle = actions.bundles.find { |bundle| bundle.id == "#{reviewable.id}-reject-post" }

      expect(actions.has?(:approve_post)).to eq(false)
      expect(bundle.actions.map(&:server_action)).to eq(%w[reject_post])
    end
  end

  describe "penalty actions" do
    fab!(:reviewable, :reviewable_queued_post)

    it "keeps the queued post pending when suspension details are invalid" do
      result =
        reviewable.perform(
          moderator,
          :reject_and_suspend,
          reason: "",
          suspend_until: 2.days.from_now,
        )

      expect(result).not_to be_success
      expect(reviewable.reload).to be_pending
      expect(reviewable.target_created_by.reload).not_to be_suspended
    end

    it "keeps the queued post pending when silencing details are invalid" do
      result =
        reviewable.perform(
          moderator,
          :reject_and_silence,
          reason: "",
          silenced_till: 2.days.from_now,
        )

      expect(result).not_to be_success
      expect(reviewable.reload).to be_pending
      expect(reviewable.target_created_by.reload).not_to be_silenced
    end

    it "keeps the queued post pending when the moderator cannot silence a related user" do
      expect do
        reviewable.perform(
          moderator,
          :reject_and_silence,
          reason: "spam",
          silenced_till: 2.days.from_now,
          other_user_ids: [admin.id],
        )
      end.to raise_error(Discourse::InvalidAccess)

      expect(reviewable.reload).to be_pending
      expect(reviewable.target_created_by.reload).not_to be_silenced
      expect(admin.reload).not_to be_silenced
    end

    it "rejects a queued post and renews expired related silences without shortening active ones" do
      expired_user = Fabricate(:user, silenced_till: 1.day.ago)
      active_expiry = 3.days.from_now.change(usec: 0)
      active_user = Fabricate(:user, silenced_till: active_expiry)
      expiry = 2.days.from_now.change(usec: 0)

      result =
        reviewable.perform(
          moderator,
          :reject_and_silence,
          reason: "spam",
          silenced_till: expiry,
          other_user_ids: [expired_user.id, active_user.id],
        )

      expect(result).to be_success
      expect(reviewable.reload).to be_rejected
      expect(reviewable.target_created_by.reload.silenced_till).to eq(expiry)
      expect(expired_user.reload.silenced_till).to eq(expiry)
      expect(active_user.reload.silenced_till).to eq(active_expiry)
    end

    it "offers silence and suspend between the reject and delete actions" do
      actions = reviewable.actions_for(Guardian.new(moderator))
      bundle = actions.bundles.find { |b| b.id == "#{reviewable.id}-reject-post" }

      expect(bundle.actions.map(&:server_action)).to eq(
        %w[
          reject_post
          revise_and_reject_post
          reject_and_silence
          reject_and_suspend
          delete_user
          delete_user_block
        ],
      )
    end

    it "doesn't offer the penalties when the author can't be suspended" do
      reviewable.target_created_by.update!(moderator: true)

      actions = reviewable.actions_for(Guardian.new(moderator))
      expect(actions.has?(:reject_and_silence)).to eq(false)
      expect(actions.has?(:reject_and_suspend)).to eq(false)
    end

    it "doesn't offer the silence action when the author is already silenced" do
      reviewable.target_created_by.update!(silenced_till: 1.year.from_now)

      actions = reviewable.actions_for(Guardian.new(moderator))
      expect(actions.has?(:reject_and_silence)).to eq(false)
      expect(actions.has?(:reject_and_suspend)).to eq(true)
    end

    it "doesn't offer the suspend action when the author is already suspended" do
      reviewable.target_created_by.update!(
        suspended_till: 1.year.from_now,
        suspended_at: Time.zone.now,
      )

      actions = reviewable.actions_for(Guardian.new(moderator))
      expect(actions.has?(:reject_and_silence)).to eq(true)
      expect(actions.has?(:reject_and_suspend)).to eq(false)
    end

    it "rejects the post and suspends the author" do
      result = nil
      expect {
        result =
          reviewable.perform(
            moderator,
            :reject_and_suspend,
            reason: "spam",
            suspend_until: 2.days.from_now,
          )
      }.not_to change { reviewable.topic.posts.count }

      expect(result.success?).to eq(true)
      expect(reviewable.rejected?).to eq(true)
      expect(reviewable.target_created_by.reload).to be_suspended
    end

    it "rejects the post and silences the author" do
      result = nil
      expect {
        result =
          reviewable.perform(
            moderator,
            :reject_and_silence,
            reason: "spam",
            silenced_till: 2.days.from_now,
          )
      }.not_to change { reviewable.topic.posts.count }

      expect(result.success?).to eq(true)
      expect(reviewable.rejected?).to eq(true)
      expect(reviewable.target_created_by.reload).to be_silenced
    end
  end

  describe "#perform" do
    it "retains the classified decision when account deletion removes the queued review" do
      enable_dsa_reporting
      recipient = Fabricate(:user)
      queued =
        Fabricate(
          :reviewable_queued_post_topic,
          created_by: recipient,
          target_created_by: recipient,
        )
      Fabricate(:reviewable_note, reviewable: queued)
      rule = { "ground" => "Be respectful", "explanation" => "Personal attacks are not allowed." }

      result =
        queued.perform(
          admin,
          :delete_user,
          dsa_classification: {
            community_rule: rule,
            category: "STATEMENT_CATEGORY_OTHER_VIOLATION_TC",
          },
        )

      expect(result).to be_success
      expect(User.exists?(recipient.id)).to eq(false)
      expect(Reviewable.exists?(queued.id)).to eq(false)
      expect(ReviewableNote.where(reviewable_id: queued.id)).to be_empty
      expect(DsaStatementOfRecord.where(reviewable_id: queued.id).sole).to have_attributes(
        status: "ready",
        classified_by_id: admin.id,
        payload:
          include(
            "decision_account" => "DECISION_ACCOUNT_TERMINATED",
            "incompatible_content_ground" => rule["ground"],
            "category" => "STATEMENT_CATEGORY_OTHER_VIOLATION_TC",
          ),
      )
    end

    context "when the dsa_reporting_enabled site setting is enabled" do
      fab!(:reviewable, :reviewable_queued_post)

      before do
        freeze_time
        enable_dsa_reporting
      end

      it "creates no statement when approve_post handles the queued post reviewable" do
        expect { expect(reviewable.perform(admin, :approve_post)).to be_success }.not_to change(
          DsaStatementOfRecord,
          :count,
        )
      end

      it "creates no statement when approve_post_closed handles the queued post reviewable" do
        reviewable.topic.update!(closed: true)

        expect {
          expect(reviewable.perform(admin, :approve_post_closed)).to be_success
        }.not_to change(DsaStatementOfRecord, :count)
      end

      it "records automatic detection when a moderator rejects a queued post caught by a watched word" do
        reviewable.add_score(
          Discourse.system_user,
          ReviewableScore.types[:needs_approval],
          reason: "watched_word",
        )

        expect { reviewable.perform(admin, :reject_post) }.to change(
          DsaStatementOfRecord,
          :count,
        ).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The post was held for approval and rejected before publication.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "Yes",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_TEXT"],
          "content_date" => reviewable.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_visibility" => ["DECISION_VISIBILITY_CONTENT_DISABLED"],
        )
      end

      it "records a statement when revise_and_reject_post handles the queued post reviewable" do
        expect {
          reviewable.perform(
            admin,
            :revise_and_reject_post,
            revise_reason: "Please clarify the topic",
            revise_feedback: "Add more detail.",
          )
        }.to change(DsaStatementOfRecord, :count).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The post was held for approval and rejected before publication.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_TEXT"],
          "content_date" => reviewable.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_visibility" => ["DECISION_VISIBILITY_CONTENT_DISABLED"],
        )
      end

      it "creates no statement when the author withdraws their queued post reviewable" do
        expect {
          expect(reviewable.perform(reviewable.target_created_by, :delete)).to be_success
        }.not_to change(DsaStatementOfRecord, :count)
      end

      it "creates no statement when an API administrator deletes another author's queued post reviewable" do
        request = ActionDispatch::Request.new(Auth::DefaultCurrentUserProvider::API_KEY_ENV => true)
        guardian = Guardian.new(admin, request)

        expect {
          expect(reviewable.perform(admin, :delete, guardian:)).to be_success
        }.not_to change(DsaStatementOfRecord, :count)
      end

      it "records a statement when reject_and_suspend handles the queued post reviewable" do
        expect {
          reviewable.perform(
            admin,
            :reject_and_suspend,
            reason: "Spam",
            suspend_until: 2.days.from_now,
          )
        }.to change(DsaStatementOfRecord, :count).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The author of a post held for approval was suspended.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_OTHER"],
          "content_type_other" => "User account",
          "content_date" => reviewable.target_created_by.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_account" => "DECISION_ACCOUNT_SUSPENDED",
          "end_date_account_restriction" => 2.days.from_now.to_date.iso8601,
        )
      end

      it "records a statement when reject_and_silence handles the queued post reviewable" do
        expect {
          reviewable.perform(
            admin,
            :reject_and_silence,
            reason: "Spam",
            silenced_till: 2.days.from_now,
          )
        }.to change(DsaStatementOfRecord, :count).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" =>
            "The author of a post held for approval had their ability to participate restricted.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_OTHER"],
          "content_type_other" => "User account",
          "content_date" => reviewable.target_created_by.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_provision" => "DECISION_PROVISION_PARTIAL_SUSPENSION",
          "end_date_service_restriction" => 2.days.from_now.to_date.iso8601,
        )
      end

      it "records account and queued post statements when delete_user handles the queued post reviewable" do
        content_date = reviewable.target_created_by.created_at.to_date.iso8601

        expect { reviewable.perform(admin, :delete_user) }.to change(
          DsaStatementOfRecord,
          :count,
        ).by(2)

        statement =
          DsaStatementOfRecord.where(reviewable_id: reviewable.id).find_by!(
            "payload ->> 'decision_account' = ?",
            "DECISION_ACCOUNT_TERMINATED",
          )

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The author of a post held for approval had their account deleted.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_OTHER"],
          "content_date" => content_date,
          "application_date" => Date.current.iso8601,
          "content_type_other" => "User account",
          "decision_account" => "DECISION_ACCOUNT_TERMINATED",
        )

        post_statement =
          DsaStatementOfRecord.where(reviewable_id: reviewable.id).find_by!(
            "payload -> 'decision_visibility' @> ?",
            '["DECISION_VISIBILITY_CONTENT_DISABLED"]',
          )

        expect(post_statement).to be_pending
        expect(post_statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The post was held for approval and rejected before publication.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_TEXT"],
          "content_date" => reviewable.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_visibility" => ["DECISION_VISIBILITY_CONTENT_DISABLED"],
        )
      end

      it "records account and queued post statements when delete_user_block handles the queued post reviewable" do
        content_date = reviewable.target_created_by.created_at.to_date.iso8601

        expect { reviewable.perform(admin, :delete_user_block) }.to change(
          DsaStatementOfRecord,
          :count,
        ).by(2)

        statement =
          DsaStatementOfRecord.where(reviewable_id: reviewable.id).find_by!(
            "payload ->> 'decision_account' = ?",
            "DECISION_ACCOUNT_TERMINATED",
          )

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The author of a post held for approval had their account deleted.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_OTHER"],
          "content_date" => content_date,
          "application_date" => Date.current.iso8601,
          "content_type_other" => "User account",
          "decision_account" => "DECISION_ACCOUNT_TERMINATED",
        )

        post_statement =
          DsaStatementOfRecord.where(reviewable_id: reviewable.id).find_by!(
            "payload -> 'decision_visibility' @> ?",
            '["DECISION_VISIBILITY_CONTENT_DISABLED"]',
          )

        expect(post_statement).to be_pending
        expect(post_statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The post was held for approval and rejected before publication.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_TEXT"],
          "content_date" => reviewable.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_visibility" => ["DECISION_VISIBILITY_CONTENT_DISABLED"],
        )
      end
    end
  end
end
