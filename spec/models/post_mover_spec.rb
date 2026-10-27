# frozen_string_literal: true

RSpec.describe PostMover do
  fab!(:admin)
  fab!(:evil_trout) { Fabricate(:evil_trout, refresh_auto_groups: true) }

  describe "remapping quotes in form submissions" do
    fab!(:source_op, :post)
    fab!(:reply) { Fabricate(:post, topic: source_op.topic) }
    fab!(:form_template) do
      Fabricate(
        :form_template,
        template: [
          { id: "quote", type: "textarea" },
          { id: "notes", type: "input" },
        ].as_json.to_yaml,
        output_template: "{{ answers.quote }}\n{{ answers.notes }}",
      )
    end

    def quote_for(post)
      %[[quote="someone, post:#{post.post_number}, topic:#{post.topic_id}, full:true"]Quoted text[/quote]]
    end

    def attach_form(post, quote, hidden: false)
      template = form_template
      template.output_template =
        hidden ? "{{ answers.notes }}" : "{{ answers.quote }}\n{{ answers.notes }}"
      submission =
        FormTemplate::Submission.from_template(
          template,
          answers: {
            "quote" => quote,
            "notes" => "A sufficiently long form note.",
          },
        )
      post.update!(raw: submission.normalized_raw, form_data: submission.to_h)
      post.rebake!
      post
    end

    it "remaps visible and omitted quotes in forms outside the moved topic before later edits" do
      old_quote = quote_for(reply)
      visible = attach_form(Fabricate(:post), old_quote)
      hidden = attach_form(Fabricate(:post), old_quote, hidden: true)
      lookalike_reference = ", post:#{reply.post_number}, topic:#{reply.topic_id}"
      unrelated =
        attach_form(
          Fabricate(:post),
          "#{quote_for(source_op)}\nPlain text#{lookalike_reference}\n[quoted#{lookalike_reference}]",
        )
      original_unrelated_data = unrelated.form_data
      expect(QuotedPost.where(post_id: hidden.id)).to be_empty

      described_class.new(source_op.topic, admin, [reply.id]).to_new_topic("Moved quoted reply")

      expected_quote = quote_for(reply.reload)
      [visible, hidden].each do |post|
        post.reload
        expect(post.form_submission.answers["quote"]).to eq(expected_quote)
        edited =
          post.form_submission.with_answers(
            post.form_submission.answers.merge("notes" => "An updated sufficiently long note."),
          )
        expect(post.revise(post.user, raw: edited.normalized_raw, form_data: edited.to_h)).to eq(
          true,
        )
        expect(post.reload.form_submission.answers["quote"]).to eq(expected_quote)
        expect(post.raw).to eq(edited.normalized_raw)
      end
      expect(visible.raw).to include(expected_quote)
      expect(hidden.raw).not_to include(expected_quote)
      expect(unrelated.reload.form_data).to eq(original_unrelated_data)
    end

    it "remaps quotes inside a form moved with the quoted reply" do
      attach_form(source_op, quote_for(reply))

      destination =
        described_class.new(source_op.topic, admin, [source_op.id, reply.id]).to_new_topic(
          "Moved form and its quoted reply",
        )

      moved_form = destination.first_post
      expect(moved_form.form_submission.answers["quote"]).to eq(quote_for(reply.reload))
      expect(moved_form.raw).to eq(moved_form.form_submission.normalized_raw)
      expect(moved_form.raw).to include(quote_for(reply))
    end

    it "remaps chronological shifts once, including multiple quotes in an external form" do
      destination_op = Fabricate(:post, created_at: source_op.created_at - 1.hour)
      reply.update!(created_at: source_op.created_at + 1.minute)
      first_shifted =
        Fabricate(:post, topic: destination_op.topic, created_at: reply.created_at + 1.minute)
      second_shifted =
        Fabricate(:post, topic: destination_op.topic, created_at: reply.created_at + 2.minutes)
      external =
        attach_form(
          Fabricate(:post),
          [quote_for(first_shifted), quote_for(second_shifted)].join("\n"),
        )
      hidden = attach_form(Fabricate(:post), quote_for(second_shifted), hidden: true)

      described_class.new(source_op.topic, admin, [reply.id]).to_topic(
        destination_op.topic_id,
        chronological_order: true,
      )

      expect(first_shifted.reload.post_number).to eq(3)
      expect(second_shifted.reload.post_number).to eq(4)
      expected_quotes = [quote_for(first_shifted), quote_for(second_shifted)].join("\n")
      expect(external.reload.form_submission.answers["quote"]).to eq(expected_quotes)
      expect(external.raw).to eq(external.form_submission.normalized_raw)
      expect(hidden.reload.form_submission.answers["quote"]).to eq(quote_for(second_shifted))
    end
  end

  describe "moving form submissions" do
    fab!(:source_op, :post)
    fab!(:destination_op) { Fabricate(:post, created_at: source_op.created_at - 1.minute) }
    fab!(:reply) { Fabricate(:post, topic: source_op.topic) }
    fab!(:form_template)
    let(:submission) do
      FormTemplate::Submission.from_template(
        form_template,
        answers: {
          "name" => "A sufficiently long form answer",
        },
      )
    end

    it "rejects moves that demote the incoming form, including merging two forms" do
      source_op.update!(raw: submission.render, form_data: submission.to_h)
      [false, true].each do |destination_has_form|
        if destination_has_form
          destination_op.update!(raw: submission.render, form_data: submission.to_h)
        end
        before_posts = Post.order(:id).map(&:attributes)
        before_topics = Topic.order(:id).map(&:attributes)

        [false, true].each do |chronological_order|
          expect do
            described_class.new(source_op.topic, admin, [source_op.id]).to_topic(
              destination_op.topic_id,
              chronological_order:,
            )
          end.to raise_error(
            Discourse::InvalidParameters,
            I18n.t("move_posts.form_must_remain_first"),
          )
          expect(Post.order(:id).map(&:attributes)).to eq(before_posts)
          expect(Topic.order(:id).map(&:attributes)).to eq(before_topics)
        end
      end

      described_class.new(source_op.topic, admin, [reply.id]).to_topic(destination_op.topic_id)
      expect(reply.reload.topic_id).to eq(destination_op.topic_id)
      expect(destination_op.reload.post_number).to eq(1)
      expect(destination_op.form_data).to eq(submission.to_h)
    end

    it "rejects chronological moves that displace an existing form" do
      source_op.update!(created_at: destination_op.created_at - 1.minute)
      destination_op.update!(raw: submission.render, form_data: submission.to_h)
      before_posts = Post.order(:id).map(&:attributes)
      before_topics = Topic.order(:id).map(&:attributes)

      expect do
        described_class.new(source_op.topic, admin, [source_op.id]).to_topic(
          destination_op.topic_id,
          chronological_order: true,
        )
      end.to raise_error(Discourse::InvalidParameters, I18n.t("move_posts.form_must_remain_first"))
      expect(Post.order(:id).map(&:attributes)).to eq(before_posts)
      expect(Topic.order(:id).map(&:attributes)).to eq(before_topics)

      described_class.new(source_op.topic, admin, [source_op.id]).to_topic(destination_op.topic_id)
      expect(destination_op.reload.post_number).to eq(1)
      expect(destination_op.form_data).to eq(submission.to_h)
    end
  end

  describe "#to_topic" do
    fab!(:topic)
    fab!(:first_post) { Fabricate(:post, topic: topic) }
    fab!(:reply) { Fabricate(:post, topic: topic) }
    fab!(:destination_topic, :topic)
    fab!(:user)

    it "rejects the move when the user cannot move posts from the source topic" do
      mover = described_class.new(topic, user, [reply.id])

      expect do
        expect { mover.to_topic(destination_topic.id) }.to raise_error(Discourse::InvalidAccess)
      end.not_to change { [Post.count, reply.reload.topic_id, topic.reload.closed] }
    end

    it "rejects the move when the destination category is read-only for the user" do
      mover_user = Fabricate(:trust_level_4)
      category = Fabricate(:category)
      category.set_permissions(everyone: :readonly)
      category.save!
      destination_topic.update!(category: category)
      mover = described_class.new(topic, mover_user, [reply.id])

      expect do
        expect { mover.to_topic(destination_topic.id) }.to raise_error(Discourse::InvalidAccess)
      end.not_to change { [Post.count, reply.reload.topic_id, topic.reload.closed] }
    end

    it "does not emit topic_created when moving to an existing topic" do
      mover = described_class.new(topic, admin, [reply.id])

      events = DiscourseEvent.track_events(:topic_created) { mover.to_topic(destination_topic.id) }

      expect(events).to be_empty
      expect(reply.reload.topic_id).to eq(destination_topic.id)
    end

    it "rejects the move when no destination is given" do
      mover = described_class.new(topic, admin, [reply.id])

      expect { mover.to_topic(nil) }.to raise_error(Discourse::InvalidAccess)
      expect(reply.reload.topic_id).to eq(topic.id)
    end
  end

  describe "#to_new_topic" do
    fab!(:topic)
    fab!(:first_post) { Fabricate(:post, topic: topic) }
    fab!(:reply) { Fabricate(:post, topic: topic) }

    it "preserves a form snapshot when moves keep it as a first post" do
      template =
        Fabricate(
          :form_template,
          template: [{ id: "notes", type: "textarea" }].as_json.to_yaml,
          output_template: "A sufficiently long fixed invitation.",
        )
      submission =
        FormTemplate::Submission.from_template(
          template,
          answers: {
            "notes" => "An unrendered answer",
          },
        )
      first_post.update!(raw: submission.render, form_data: submission.to_h)

      destination =
        described_class.new(topic, admin, [first_post.id]).to_new_topic("A moved form invitation")

      expect(destination.first_post.form_data).to eq(submission.to_h)
      expect(destination.first_post.form_submission.answers).to eq(submission.answers)

      later_post = Fabricate(:post, created_at: first_post.created_at + 1.minute)
      described_class.new(destination, admin, [destination.first_post.id]).to_topic(
        later_post.topic_id,
        chronological_order: true,
      )
      expect(later_post.topic.reload.first_post.form_data).to eq(submission.to_h)
    end

    it "emits topic_created once for the completed split" do
      mover = described_class.new(topic, admin, [reply.id])
      destination = nil

      events =
        DiscourseEvent.track_events(:topic_created) do
          destination = mover.to_new_topic("A separate discussion")
        end

      expect(events.size).to eq(1)
      expect(events.first[:params]).to eq([destination, {}, admin, { continue_on_error: true }])
      expect(destination.first_post).to eq(reply.reload)
      expect(destination.excerpt).to be_present
    end

    it "does not emit topic_created when creating the destination fails" do
      mover = described_class.new(topic, admin, [reply.id])

      events =
        DiscourseEvent.track_events(:topic_created) do
          expect { mover.to_new_topic("") }.to raise_error(ActiveRecord::RecordInvalid)
        end

      expect(events).to be_empty
      expect(reply.reload.topic_id).to eq(topic.id)
    end

    it "does not create a topic when the user cannot move posts from the source topic" do
      mover = described_class.new(topic, Fabricate(:user), [reply.id])

      expect do
        expect { mover.to_new_topic("A separate discussion") }.to raise_error(
          Discourse::InvalidAccess,
        )
      end.not_to change { [Topic.count, Post.count, reply.reload.topic_id] }
    end

    it "does not create a topic when the user can only reply in the destination category" do
      user = Fabricate(:trust_level_4)
      category = Fabricate(:category)
      category.set_permissions(everyone: :reply)
      category.save!
      mover = described_class.new(topic, user, [reply.id])

      expect do
        expect { mover.to_new_topic("A separate discussion", category.id) }.to raise_error(
          Discourse::InvalidAccess,
        )
      end.not_to change { [Topic.count, Post.count, reply.reload.topic_id] }
    end

    it "allows an admin to split posts on behalf of a user with reply-only access" do
      user = Fabricate(:trust_level_4)
      category = Fabricate(:category)
      category.set_permissions(everyone: :reply)
      category.save!
      mover = described_class.new(topic, user, [reply.id], guardian: admin.guardian)

      destination = mover.to_new_topic("A separate discussion", category.id)

      expect(destination.category_id).to eq(category.id)
      expect(reply.reload.topic_id).to eq(destination.id)
    end
  end

  describe "move notice in the original topic" do
    fab!(:group)
    fab!(:other_group, :group)
    fab!(:public_category, :category)
    fab!(:private_category) { Fabricate(:private_category, group: group) }
    fab!(:topic) { Fabricate(:topic, category: public_category) }
    fab!(:first_post) { Fabricate(:post, topic: topic) }
    fab!(:reply) { Fabricate(:post, topic: topic) }

    def move_notice(source)
      source.posts.find_by(action_code: "split_topic")
    end

    def expect_destination_named(source, destination)
      expect(move_notice(source).raw).to include(destination.title)
    end

    def expect_destination_hidden(source, destination, move_type: "existing_topic")
      raw = move_notice(source).raw

      expect(raw).to eq(I18n.t("move_posts.#{move_type}_moderator_post_no_link", count: 1))
      expect(raw).not_to include(destination.title)
      expect(raw).not_to include(destination.relative_url)
    end

    it "names a destination in a public category" do
      destination = Fabricate(:topic, category: public_category)

      topic.move_posts(admin, [reply.id], destination_topic_id: destination.id)

      expect_destination_named(topic, destination)
    end

    it "hides an existing destination in a private category" do
      destination = Fabricate(:topic, category: private_category, title: "Hidden destination title")

      topic.move_posts(admin, [reply.id], destination_topic_id: destination.id)

      expect_destination_hidden(topic, destination)
    end

    it "hides a new destination created in a private category" do
      destination =
        topic.move_posts(
          admin,
          [reply.id],
          title: "Hidden destination title",
          category_id: private_category.id,
        )

      expect_destination_hidden(topic, destination, move_type: "new_topic")
    end

    it "names the destination when both topics are in the same private category" do
      topic.update!(category: private_category)
      destination = Fabricate(:topic, category: private_category)

      topic.move_posts(admin, [reply.id], destination_topic_id: destination.id)

      expect_destination_named(topic, destination)
    end

    it "names the destination when its readers include every reader of the original topic" do
      topic.update!(category: private_category)
      wider_category = Fabricate(:private_category, group: group)
      wider_category.set_permissions(group => :full, other_group => :full)
      wider_category.save!
      destination = Fabricate(:topic, category: wider_category)

      topic.move_posts(admin, [reply.id], destination_topic_id: destination.id)

      expect_destination_named(topic, destination)
    end

    it "hides the destination when some readers of the original topic cannot see it" do
      topic.update!(category: Fabricate(:private_category, group: other_group))
      destination = Fabricate(:topic, category: private_category, title: "Hidden destination title")

      topic.move_posts(admin, [reply.id], destination_topic_id: destination.id)

      expect_destination_hidden(topic, destination)
    end
  end

  describe "#move_types" do
    context "when verifying enum sequence" do
      it "'new_topic' should be at 1st position" do
        expect(described_class.move_types[:new_topic]).to eq(1)
      end

      it "'existing_topic' should be at 2nd position" do
        expect(described_class.move_types[:existing_topic]).to eq(2)
      end
    end
  end

  describe "move_posts" do
    context "with topics" do
      before { freeze_time }

      fab!(:user, :admin)
      fab!(:another_user) { evil_trout }
      fab!(:category) { Fabricate(:category, user: user) }
      fab!(:topic) { Fabricate(:topic, user: user, created_at: 4.hours.ago) }
      fab!(:p1) do
        Fabricate(:post, topic: topic, user: user, created_at: 3.hours.ago, reply_count: 2)
      end

      fab!(:p2) do
        Fabricate(
          :post,
          topic: topic,
          user: another_user,
          raw: "Has a link to [evil trout](http://eviltrout.com) which is a cool site.",
          reply_to_post_number: p1.post_number,
          reply_count: 1,
          created_at: 2.hours.ago,
        )
      end

      fab!(:p3) do
        Fabricate(
          :post,
          topic: topic,
          reply_to_post_number: p1.post_number,
          user: user,
          created_at: 1.hour.ago,
        )
      end
      fab!(:p4) do
        Fabricate(
          :post,
          topic: topic,
          reply_to_post_number: p2.post_number,
          user: user,
          created_at: 45.minutes.ago,
        )
      end
      fab!(:p5) { Fabricate(:post, created_at: 30.minutes.ago) }
      let(:p6) { Fabricate(:post, topic: topic, created_at: 15.minutes.ago) }

      before do
        SiteSetting.tagging_enabled = true
        Jobs.run_immediately!
        p1.replies.push(p2, p3)
        p2.replies.push(p4)
        UserActionManager.enable
        @like = PostActionCreator.like(another_user, p4)
      end

      def add_moderator_post_to(topic, post_type)
        topic.add_moderator_post(user, "message", post_type: post_type, action_code: "split_topic")
      end

      context "with success" do
        it "correctly handles notifications and bread crumbs" do
          old_topic = p2.topic

          old_topic_id = p2.topic_id

          topic.move_posts(user, [p2.id, p4.id, p6.id], title: "new testing topic name")

          p2.reload
          expect(p2.topic_id).not_to eq(old_topic_id)
          expect(p2.reply_to_post_number).to eq(nil)
          expect(p2.reply_to_user_id).to eq(nil)

          notification =
            p2.user.notifications.where(notification_type: Notification.types[:moved_post]).first

          expect(notification.topic_id).to eq(p2.topic_id)
          expect(notification.topic_id).not_to eq(old_topic_id)
          expect(notification.post_number).to eq(1)

          # no message for person who made the move
          expect(
            p4.user.notifications.where(notification_type: Notification.types[:moved_post]).length,
          ).to eq(0)

          # notify at the right spot in the stream
          notification =
            p6.user.notifications.where(notification_type: Notification.types[:moved_post]).first

          expect(notification.topic_id).to eq(p2.topic_id)
          expect(notification.topic_id).not_to eq(old_topic_id)

          # this is the 3rd post we moved
          expect(notification.post_number).to eq(3)

          old_topic.reload
          move_message = old_topic.posts.find_by(post_number: 2)
          expect(move_message.post_type).to eq(Post.types[:small_action])
          expect(move_message.raw).to include("3 posts were split")
        end

        it "correctly remaps quotes" do
          raw = <<~RAW
            [quote="dan, post:#{p2.post_number}, topic:#{p2.topic_id}, full:true"]
            some quote from the other post
            [/quote]

            the quote above should be updated with new post number and topic id
          RAW

          p3.update!(raw: raw)
          p3.rebake!

          expect { topic.move_posts(user, [p2.id], title: "new testing topic name") }.to change {
            p2.reload.topic_id
          }.and change { p2.post_number }.and change { p3.reload.raw }.and change {
                              p2.baked_version
                            }.to(nil).and change { p3.baked_version }.to(nil)

          expect(p3.raw).to include("post:#{p2.post_number}, topic:#{p2.topic_id}")
        end
      end

      context "with errors" do
        it "raises when the mover can see a duplicate title the first post's author cannot" do
          SiteSetting.duplicate_topic_titles = "disallowed"
          secure_topic =
            Fabricate(:topic, category: Fabricate(:private_category, group: Fabricate(:group)))
          expect { topic.move_posts(user, [p2.id], title: secure_topic.title) }.to raise_error(
            ActiveRecord::RecordInvalid,
          )
        end

        it "raises an error when one of the posts doesn't exist" do
          non_existent_post_id = Post.maximum(:id)&.next || 1
          expect {
            topic.move_posts(user, [non_existent_post_id], title: "new testing topic name")
          }.to raise_error(Discourse::InvalidParameters)
        end

        it "raises an error and does not create a topic if no posts were moved" do
          Topic.count.tap do |original_topic_count|
            expect { topic.move_posts(user, [], title: "new testing topic name") }.to raise_error(
              Discourse::InvalidParameters,
            )

            expect(Topic.count).to eq original_topic_count
          end
        end
      end

      context "when successfully moved" do
        before do
          TopicUser.update_last_read(user, topic.id, p4.post_number, p4.post_number, 0)
          TopicLink.extract_from(p2)
        end

        context "with post replies" do
          describe "when a post with replies is moved" do
            it "updates post replies correctly" do
              topic.move_posts(
                user,
                [p2.id],
                title: "GOT is a very addictive show",
                category_id: category.id,
              )

              expect(p2.reload.replies).to eq([])
            end

            it "doesn't raise errors with deleted replies" do
              p4.trash!
              topic.move_posts(
                user,
                [p2.id],
                title: "GOT is a very addictive show",
                category_id: category.id,
              )

              expect(p2.reload.replies).to eq([])
            end
          end

          describe "when replies of a post have been moved" do
            it "updates post replies correctly" do
              p5 =
                Fabricate(
                  :post,
                  topic: topic,
                  reply_to_post_number: p2.post_number,
                  user: another_user,
                )

              p2.replies << p5

              topic.move_posts(
                user,
                [p4.id],
                title: "GOT is a very addictive show",
                category_id: category.id,
              )

              expect(p2.reload.replies).to eq([p5])
            end
          end

          context "when only one reply is left behind" do
            it "updates post replies correctly" do
              p5 =
                Fabricate(
                  :post,
                  topic: topic,
                  reply_to_post_number: p2.post_number,
                  user: another_user,
                )

              p2.replies << p5

              topic.move_posts(
                user,
                [p2.id, p4.id],
                title: "GOT is a very addictive show",
                category_id: category.id,
              )

              expect(p2.reload.replies).to eq([p4])
            end
          end
        end

        context "when moved to a new topic" do
          it "works correctly" do
            topic.expects(:add_moderator_post).once
            new_topic =
              topic.move_posts(
                user,
                [p2.id, p4.id],
                title: "new testing topic name",
                category_id: category.id,
                tags: %w[tag1 tag2],
              )

            expect(
              TopicUser.find_by(user_id: user.id, topic_id: topic.id).last_read_post_number,
            ).to eq(p3.post_number)

            expect(new_topic).to be_present
            expect(
              [
                new_topic.user_id,
                new_topic.last_post_user_id,
                *new_topic.featured_user_ids,
              ].uniq.size,
            ).to eq([new_topic.posts.distinct.pluck(:user_id).size, 5].min)
            expect(new_topic.like_count).to eq(1)

            expect(new_topic.category).to eq(category)
            expect(new_topic.tags.pluck(:name)).to contain_exactly("tag1", "tag2")
            expect(topic.featured_user1_id).to be_blank
            expect(new_topic.posts.by_post_number).to match_array([p2, p4])

            new_topic.reload
            expect(new_topic.posts_count).to eq(2)
            expect(new_topic.highest_post_number).to eq(2)

            p4.reload
            expect(new_topic.last_post_user_id).to eq(p4.user_id)
            expect(new_topic.last_posted_at).to eq_time(p4.created_at)
            expect(new_topic.bumped_at).to eq_time(Time.zone.now)

            p2.reload
            expect(p2.sort_order).to eq(1)
            expect(p2.post_number).to eq(1)
            expect(p2.topic_links.first.topic_id).to eq(new_topic.id)

            expect(p4.post_number).to eq(2)
            expect(p4.sort_order).to eq(2)

            topic.reload
            expect(topic.featured_user1_id).to be_blank
            expect(topic.like_count).to eq(0)
            expect(topic.posts_count).to eq(2)
            expect(topic.posts.by_post_number).to match_array([p1, p3])
            expect(topic.highest_post_number).to eq(p3.post_number)

            # both the like and was_liked user actions should be correct
            action = UserAction.find_by(user_id: another_user.id)
            expect(action.target_topic_id).to eq(new_topic.id)

            expect(
              TopicUser.exists?(
                user_id: another_user,
                topic_id: new_topic.id,
                notification_level: TopicUser.notification_levels[:watching],
                notifications_reason_id: TopicUser.notification_reasons[:created_topic],
              ),
            ).to eq(true)
            expect(TopicUser.exists?(user_id: user, topic_id: new_topic.id)).to eq(true)

            # moved_post records are created correctly
            expect(
              MovedPost.exists?(
                new_topic: new_topic,
                new_post_id: p2.id,
                old_topic_id: topic.id,
                old_topic_title: topic.title,
                old_post_id: p2.id,
                post_user_id: p2.user_id,
                user_id: user.id,
                created_new_topic: true,
              ),
            ).to eq(true)
            expect(
              MovedPost.exists?(
                new_topic: new_topic,
                new_post_id: p4.id,
                old_topic_id: topic.id,
                old_topic_title: topic.title,
                old_post_id: p4.id,
                post_user_id: p4.user_id,
                user_id: user.id,
                created_new_topic: true,
              ),
            ).to eq(true)
          end

          it "moving all posts will close the topic" do
            topic.expects(:add_moderator_post).twice
            new_topic =
              topic.move_posts(
                user,
                [p1.id, p2.id, p3.id, p4.id],
                title: "new testing topic name",
                category_id: category.id,
              )
            expect(new_topic).to be_present

            topic.reload
            expect(topic.closed).to eq(true)
          end

          it "records full_move=true in MovedPost records when all posts are moved" do
            post_ids = [p1.id, p2.id, p3.id, p4.id]
            new_topic =
              topic.move_posts(
                user,
                [p1.id, p2.id, p3.id, p4.id],
                title: "new testing topic name",
                category_id: category.id,
              )
            expect(
              MovedPost.where(
                old_post_id: post_ids,
                new_topic_id: new_topic.id,
                full_move: true,
              ).count,
            ).to eq(4)
          end

          it "records full_move=false in MovedPost records when only some posts" do
            post_ids = [p3.id, p4.id]
            new_topic =
              topic.move_posts(
                user,
                [p3.id, p4.id],
                title: "new testing topic name",
                category_id: category.id,
              )
            expect(
              MovedPost.where(
                old_post_id: post_ids,
                new_topic_id: new_topic.id,
                full_move: false,
              ).count,
            ).to eq(2)
          end

          it "does not move posts that do not belong to the existing topic" do
            new_topic =
              topic.move_posts(user, [p2.id, p3.id, p5.id], title: "Logan is a pretty good movie")

            expect(new_topic.posts.pluck(:id).sort).to eq([p2.id, p3.id].sort)
          end

          it "uses default locale for moderator post" do
            I18n.locale = "de"

            new_topic =
              topic.move_posts(
                user,
                [p2.id, p4.id],
                title: "new testing topic name",
                category_id: category.id,
              )
            post = Post.find_by(topic_id: topic.id, post_type: Post.types[:small_action])

            expected_text =
              I18n.with_locale(:en) do
                I18n.t(
                  "move_posts.new_topic_moderator_post",
                  count: 2,
                  topic_link: "[#{new_topic.title}](#{new_topic.relative_url})",
                )
              end

            expect(post.raw).to eq(expected_text)
          end

          it "does not try to move small action posts" do
            small_action =
              Fabricate(
                :post,
                topic: topic,
                raw: "A small action",
                post_type: Post.types[:small_action],
              )
            hidden_small_action = Fabricate(:post, topic: topic, post_type: Post.types[:whisper])
            hidden_small_action.update_attribute(:raw, "")
            new_topic =
              topic.move_posts(
                user,
                [p2.id, p4.id, small_action.id, hidden_small_action.id],
                title: "new testing topic name",
                category_id: category.id,
              )

            expect(new_topic.posts_count).to eq(2)
            expect(small_action.topic_id).to eq(topic.id)
            expect(hidden_small_action.topic_id).to eq(topic.id)

            moderator_post = topic.posts.last
            expect(moderator_post.raw).to include("2 posts were split")
          end

          it "forces resulting topic owner to watch the new topic" do
            new_topic =
              topic.move_posts(
                user,
                [p2.id, p4.id],
                title: "new testing topic name",
                category_id: category.id,
              )

            expect(new_topic.posts_count).to eq(2)

            expect(
              TopicUser.exists?(
                user_id: another_user,
                topic_id: new_topic.id,
                notification_level: TopicUser.notification_levels[:watching],
                notifications_reason_id: TopicUser.notification_reasons[:created_topic],
              ),
            ).to eq(true)
          end

          it "updates existing notifications" do
            n3 = Fabricate(:mentioned_notification, post: p3, user: another_user)
            n4 = Fabricate(:mentioned_notification, post: p4, user: another_user)

            new_topic = topic.move_posts(user, [p3.id], title: "new testing topic name")

            n3 = Notification.find(n3.id)
            expect(n3.topic_id).to eq(new_topic.id)
            expect(n3.post_number).to eq(1)
            expect(n3.data_hash[:topic_title]).to eq(new_topic.title)

            n4 = Notification.find(n4.id)
            expect(n4.topic_id).to eq(topic.id)
            expect(n4.post_number).to eq(4)
          end

          it "doesn't update notifications of type 'watching_first_post'" do
            n1 = Fabricate(:watching_first_post_notification, post: p1, user: another_user)

            topic.move_posts(user, [p1.id], title: "new testing topic name")

            n1 = Notification.find(n1.id)
            expect(n1.topic_id).to eq(topic.id)
            expect(n1.data_hash[:topic_title]).to eq(topic.title)
            expect(n1.post_number).to eq(1)
          end

          it "deletes notifications for users not allowed to see the topic" do
            another_admin = Fabricate(:admin)
            staff_category = Fabricate(:private_category, group: Group[:staff])
            user_notification = Fabricate(:mentioned_notification, post: p3, user: another_user)
            admin_notification = Fabricate(:mentioned_notification, post: p3, user: another_admin)

            topic.move_posts(
              user,
              [p3.id],
              title: "new testing topic name",
              category_id: staff_category.id,
            )

            expect(Notification.exists?(user_notification.id)).to eq(false)
            expect(Notification.exists?(admin_notification.id)).to eq(true)
          end

          it "moves post timings" do
            some_user = Fabricate(:user)
            create_post_timing(p1, some_user, 500)
            create_post_timing(p2, some_user, 1000)
            create_post_timing(p3, some_user, 1500)
            create_post_timing(p4, some_user, 750)

            new_topic = topic.move_posts(user, [p1.id, p4.id], title: "new testing topic name")

            expect(
              PostTiming.where(topic_id: topic.id, user_id: some_user.id).pluck(
                :post_number,
                :msecs,
              ),
            ).to contain_exactly([1, 500], [2, 1000], [3, 1500])

            expect(
              PostTiming.where(topic_id: new_topic.id, user_id: some_user.id).pluck(
                :post_number,
                :msecs,
              ),
            ).to contain_exactly([1, 500], [2, 750])
          end

          it "makes sure the topic_user.bookmarked value is reflected for users in the source and destination topic" do
            Jobs.run_immediately!
            user1 = Fabricate(:user)
            user2 = Fabricate(:user)

            bookmark1 = Fabricate(:bookmark, bookmarkable: p1, user: user1)
            bookmark2 = Fabricate(:bookmark, bookmarkable: p4, user: user1)

            bookmark3 = Fabricate(:bookmark, bookmarkable: p3, user: user2)
            bookmark4 = Fabricate(:bookmark, bookmarkable: p4, user: user2)

            tu1 =
              Fabricate(
                :topic_user,
                user: user1,
                topic: p1.topic,
                bookmarked: true,
                notification_level: TopicUser.notification_levels[:watching],
                last_read_post_number: 4,
                last_emailed_post_number: 3,
              )
            tu2 =
              Fabricate(
                :topic_user,
                user: user2,
                topic: p1.topic,
                bookmarked: true,
                notification_level: TopicUser.notification_levels[:watching],
                last_read_post_number: 4,
                last_emailed_post_number: 3,
              )

            new_topic = topic.move_posts(user, [p1.id, p4.id], title: "new testing topic name")
            new_topic_user1 = TopicUser.find_by(topic: new_topic, user: user1)
            new_topic_user2 = TopicUser.find_by(topic: new_topic, user: user2)

            original_topic_id = p1.topic_id
            expect(p1.reload.topic_id).to eq(original_topic_id)
            expect(p4.reload.topic_id).to eq(new_topic.id)

            expect(tu1.reload.bookmarked).to eq(false)
            expect(tu2.reload.bookmarked).to eq(true)
            expect(new_topic_user1.bookmarked).to eq(true)
            expect(new_topic_user2.bookmarked).to eq(true)
          end

          context "with read state and other stats per user" do
            def create_topic_user(user, opts = {})
              notification_level = opts.delete(:notification_level) || :regular

              Fabricate(
                :topic_user,
                opts.merge(
                  notification_level: TopicUser.notification_levels[notification_level],
                  topic: topic,
                  user: user,
                ),
              )
            end

            fab!(:user1, :user)
            fab!(:user2) { Fabricate(:user, refresh_auto_groups: true) }
            fab!(:user3) { Fabricate(:user, refresh_auto_groups: true) }
            fab!(:admin1, :admin)
            fab!(:admin2, :admin)

            it "correctly moves topic_user records" do
              create_topic_user(
                user1,
                last_read_post_number: 4,
                last_emailed_post_number: 3,
                notification_level: :tracking,
              )
              create_topic_user(
                user2,
                last_read_post_number: 2,
                last_emailed_post_number: 2,
                notification_level: :tracking,
              )
              create_topic_user(
                user3,
                last_read_post_number: 1,
                last_emailed_post_number: 4,
                notification_level: :watching,
              )

              p2.update!(user_id: user2.id)
              new_topic = topic.move_posts(user, [p1.id, p2.id], title: "new testing topic name")

              expect(TopicUser.where(topic_id: topic.id).count).to eq(4)
              expect(TopicUser.find_by(topic: topic, user: user)).to have_attributes(
                last_read_post_number: 4,
                last_emailed_post_number: nil,
                notification_level: TopicUser.notification_levels[:tracking],
              )
              expect(TopicUser.find_by(topic: topic, user: user1)).to have_attributes(
                last_read_post_number: 4,
                last_emailed_post_number: 3,
                notification_level: TopicUser.notification_levels[:tracking],
              )
              expect(TopicUser.find_by(topic: topic, user: user2)).to have_attributes(
                last_read_post_number: 2,
                last_emailed_post_number: 2,
                notification_level: TopicUser.notification_levels[:tracking],
              )
              expect(TopicUser.find_by(topic: topic, user: user3)).to have_attributes(
                last_read_post_number: 1,
                last_emailed_post_number: 4,
                notification_level: TopicUser.notification_levels[:watching],
              )

              expect(TopicUser.where(topic_id: new_topic.id).count).to eq(4)
              expect(TopicUser.find_by(topic: new_topic, user: user)).to have_attributes(
                last_read_post_number: 1,
                last_emailed_post_number: nil,
                notification_level: TopicUser.notification_levels[:watching],
                posted: true,
              )
              expect(TopicUser.find_by(topic: new_topic, user: user1)).to have_attributes(
                last_read_post_number: 2,
                last_emailed_post_number: 2,
                notification_level: TopicUser.notification_levels[:tracking],
                posted: false,
              )
              expect(TopicUser.find_by(topic: new_topic, user: user2)).to have_attributes(
                last_read_post_number: 2,
                last_emailed_post_number: 2,
                notification_level: TopicUser.notification_levels[:tracking],
                posted: true,
              )
              expect(TopicUser.find_by(topic: new_topic, user: user3)).to have_attributes(
                last_read_post_number: 1,
                last_emailed_post_number: 2,
                notification_level: TopicUser.notification_levels[:watching],
                posted: false,
              )
            end
          end
        end

        context "when moved to an existing topic" do
          fab!(:destination_topic) { Fabricate(:topic, user: another_user) }
          fab!(:destination_op) do
            Fabricate(:post, topic: destination_topic, user: another_user, created_at: 1.day.ago)
          end

          it "works correctly" do
            topic.expects(:add_moderator_post).once
            moved_to =
              topic.move_posts(user, [p2.id, p4.id], destination_topic_id: destination_topic.id)
            expect(moved_to).to eq(destination_topic)

            # Check out new topic
            moved_to.reload
            expect(moved_to.posts_count).to eq(3)
            expect(moved_to.highest_post_number).to eq(3)
            expect(moved_to.user_id).to eq(destination_op.user_id)
            expect(moved_to.like_count).to eq(1)
            expect(moved_to.category_id).to eq(SiteSetting.uncategorized_category_id)
            p4.reload
            expect(moved_to.last_post_user_id).to eq(p4.user_id)
            expect(moved_to.last_posted_at).to eq_time(p4.created_at)
            expect(moved_to.bumped_at).to eq_time(Time.zone.now)

            # Posts should be re-ordered
            p2.reload
            expect(p2.sort_order).to eq(2)
            expect(p2.post_number).to eq(2)
            expect(p2.topic_id).to eq(moved_to.id)
            expect(p2.reply_count).to eq(1)
            expect(p2.reply_to_post_number).to eq(nil)

            expect(p4.post_number).to eq(3)
            expect(p4.sort_order).to eq(3)
            expect(p4.topic_id).to eq(moved_to.id)
            expect(p4.reply_count).to eq(0)
            expect(p4.reply_to_post_number).to eq(2)

            # Check out the original topic
            topic.reload
            expect(topic.posts_count).to eq(2)
            expect(topic.highest_post_number).to eq(3)
            expect(topic.featured_user1_id).to be_blank
            expect(topic.like_count).to eq(0)
            expect(topic.posts_count).to eq(2)
            expect(topic.posts.by_post_number).to match_array([p1, p3])
            expect(topic.highest_post_number).to eq(p3.post_number)

            # Should notify correctly
            notification =
              p2.user.notifications.where(notification_type: Notification.types[:moved_post]).first

            expect(notification.topic_id).to eq(destination_topic.id)
            expect(notification.post_number).to eq(p2.post_number)

            # Should update last reads
            expect(
              TopicUser.find_by(user_id: user.id, topic_id: topic.id).last_read_post_number,
            ).to eq(p3.post_number)

            expect(
              MovedPost.exists?(
                new_topic: destination_topic,
                new_post_id: p2.id,
                old_topic_id: topic.id,
                old_topic_title: topic.title,
                old_post_id: p2.id,
                post_user_id: p2.user_id,
                user_id: user.id,
                created_new_topic: false,
              ),
            ).to eq(true)
            expect(
              MovedPost.exists?(
                new_topic: destination_topic,
                new_post_id: p4.id,
                old_topic_id: topic.id,
                old_topic_title: topic.title,
                old_post_id: p4.id,
                post_user_id: p4.user_id,
                user_id: user.id,
                created_new_topic: false,
              ),
            ).to eq(true)
          end

          it "moving all posts will close the topic" do
            topic.expects(:add_moderator_post).twice
            posts_to_move = [p1.id, p2.id, p3.id, p4.id]
            moved_to =
              topic.move_posts(user, posts_to_move, destination_topic_id: destination_topic.id)
            expect(moved_to).to be_present

            topic.reload
            expect(topic).to be_closed
          end

          it "doesn't close the topic when not all posts were moved" do
            topic.expects(:add_moderator_post).once
            posts_to_move = [p2.id, p3.id]
            moved_to =
              topic.move_posts(user, posts_to_move, destination_topic_id: destination_topic.id)
            expect(moved_to).to be_present

            topic.reload
            expect(topic).to_not be_closed
          end

          it "doesn't close the topic when all posts except the first one were moved" do
            topic.expects(:add_moderator_post).once
            posts_to_move = [p2.id, p3.id, p4.id]
            moved_to =
              topic.move_posts(user, posts_to_move, destination_topic_id: destination_topic.id)
            expect(moved_to).to be_present

            topic.reload
            expect(topic).to_not be_closed
          end

          context "with an action whisper that has no content" do
            fab!(:action_whisper) do
              Fabricate(
                :post,
                topic:,
                user:,
                post_type: Post.types[:whisper],
                action_code: "some_action",
              ).tap { |post| post.update_columns(raw: "", cooked: "") }
            end

            it "closes the topic when all other posts were moved" do
              posts_to_move = [p1.id, p2.id, p3.id, p4.id]
              topic.move_posts(user, posts_to_move, destination_topic_id: destination_topic.id)

              topic.reload
              expect(topic).to be_closed
            end

            it "closes the topic when the whisper id is included in the move" do
              posts_to_move = [p1.id, p2.id, p3.id, p4.id, action_whisper.id]
              topic.move_posts(user, posts_to_move, destination_topic_id: destination_topic.id)

              topic.reload
              expect(topic).to be_closed
              expect(action_whisper.reload.topic_id).to eq(topic.id)
            end
          end

          context "with a whisper that has content" do
            fab!(:content_whisper) do
              Fabricate(:post, topic:, user:, post_type: Post.types[:whisper])
            end

            it "closes the topic when the whisper is moved along with all posts" do
              posts_to_move = [p1.id, p2.id, p3.id, p4.id, content_whisper.id]
              topic.move_posts(user, posts_to_move, destination_topic_id: destination_topic.id)

              topic.reload
              expect(topic).to be_closed
              expect(content_whisper.reload.topic_id).to eq(destination_topic.id)
            end

            it "doesn't close the topic when the whisper is left behind" do
              posts_to_move = [p1.id, p2.id, p3.id, p4.id]
              topic.move_posts(user, posts_to_move, destination_topic_id: destination_topic.id)

              topic.reload
              expect(topic).to_not be_closed
            end
          end

          it "closes the topic when moving all posts and a whisper from an earlier move to a message" do
            split_topic_whisper =
              Fabricate(
                :post,
                topic:,
                user:,
                post_type: Post.types[:whisper],
                action_code: "split_topic",
              )

            posts_to_move = [p1.id, p2.id, p3.id, p4.id, split_topic_whisper.id]
            topic.move_posts(user, posts_to_move, destination_topic_id: destination_topic.id)

            topic.reload
            expect(topic).to be_closed
          end

          it "schedules topic deleting when all posts were moved" do
            SiteSetting.delete_merged_stub_topics_after_days = 7
            freeze_time

            topic.expects(:add_moderator_post).twice
            posts_to_move = [p1.id, p2.id, p3.id, p4.id]
            moved_to =
              topic.move_posts(user, posts_to_move, destination_topic_id: destination_topic.id)
            expect(moved_to).to be_present

            timer = topic.topic_timers.find_by(status_type: TopicTimer.types[:delete])
            expect(timer).to be_present
            expect(timer.execute_at).to eq_time(7.days.from_now)
          end

          it "doesn't schedule topic deleting when not all posts were moved" do
            SiteSetting.delete_merged_stub_topics_after_days = 7

            topic.expects(:add_moderator_post).once
            posts_to_move = [p1.id, p2.id, p3.id]
            moved_to =
              topic.move_posts(user, posts_to_move, destination_topic_id: destination_topic.id)
            expect(moved_to).to be_present

            timer = topic.topic_timers.find_by(status_type: TopicTimer.types[:delete])
            expect(timer).to be_nil
          end

          it "doesn't schedule topic deleting when all posts were moved if it's disabled (-1)" do
            SiteSetting.delete_merged_stub_topics_after_days = -1

            topic.expects(:add_moderator_post).twice
            posts_to_move = [p1.id, p2.id, p3.id, p4.id]
            moved_to =
              topic.move_posts(user, posts_to_move, destination_topic_id: destination_topic.id)
            expect(moved_to).to be_present

            expect(Topic.with_deleted.find(topic.id).deleted_at).to be_nil

            timer = topic.topic_timers.find_by(status_type: TopicTimer.types[:delete])
            expect(timer).to be_nil
          end

          it "immediately deletes topic when delete_merged_stub_topics_after_days is 0" do
            SiteSetting.delete_merged_stub_topics_after_days = 0
            freeze_time

            topic.expects(:add_moderator_post).twice
            posts_to_move = [p1.id, p2.id, p3.id, p4.id]
            moved_to =
              topic.move_posts(user, posts_to_move, destination_topic_id: destination_topic.id)
            expect(moved_to).to be_present

            expect(Topic.with_deleted.find(topic.id).deleted_at).to be_present
          end

          it "ignores moderator posts and closes the topic if all regular posts were moved" do
            add_moderator_post_to topic, Post.types[:moderator_action]
            add_moderator_post_to topic, Post.types[:small_action]

            posts_to_move = [p1.id, p2.id, p3.id, p4.id]
            topic.move_posts(user, posts_to_move, destination_topic_id: destination_topic.id)

            topic.reload
            expect(topic).to be_closed
          end

          it "triggers posts_moved DiscourseEvent with correct args" do
            events =
              DiscourseEvent.track_events(:posts_moved) do
                posts_to_move = [p1.id, p2.id, p3.id, p4.id]
                topic.move_posts(user, posts_to_move, destination_topic_id: destination_topic.id)
              end

            expect(
              events.detect do |e|
                e[:params] ==
                  [{ destination_topic_id: destination_topic.id, original_topic_id: topic.id }]
              end,
            ).to be_present
          end

          it "does not try to move small action posts" do
            small_action =
              Fabricate(
                :post,
                topic: topic,
                raw: "A small action",
                post_type: Post.types[:small_action],
              )
            moved_to =
              topic.move_posts(
                user,
                [p1.id, p2.id, p3.id, p4.id, small_action.id],
                destination_topic_id: destination_topic.id,
              )

            moved_to.reload
            expect(moved_to.posts_count).to eq(5)
            expect(small_action.topic_id).to eq(topic.id)

            moderator_post = topic.posts.find_by(post_number: 2)
            expect(moderator_post.raw).to include("4 posts were merged")
          end

          it "updates existing notifications" do
            n3 = Fabricate(:mentioned_notification, post: p3, user: another_user)
            n4 = Fabricate(:mentioned_notification, post: p4, user: another_user)

            moved_to = topic.move_posts(user, [p3.id], destination_topic_id: destination_topic.id)

            n3 = Notification.find(n3.id)
            expect(n3.topic_id).to eq(moved_to.id)
            expect(n3.post_number).to eq(2)
            expect(n3.data_hash[:topic_title]).to eq(moved_to.title)

            n4 = Notification.find(n4.id)
            expect(n4.topic_id).to eq(topic.id)
            expect(n4.post_number).to eq(4)
          end

          it "deletes notifications for users not allowed to see the topic" do
            another_admin = Fabricate(:admin)
            staff_category = Fabricate(:private_category, group: Group[:staff])
            user_notification = Fabricate(:mentioned_notification, post: p3, user: another_user)
            admin_notification = Fabricate(:mentioned_notification, post: p3, user: another_admin)

            destination_topic.update!(category_id: staff_category.id)
            topic.move_posts(user, [p3.id], destination_topic_id: destination_topic.id)

            expect(Notification.exists?(user_notification.id)).to eq(false)
            expect(Notification.exists?(admin_notification.id)).to eq(true)
          end

          context "with post timings" do
            fab!(:some_user, :user)

            it "successfully moves timings" do
              create_post_timing(p1, some_user, 500)
              create_post_timing(p2, some_user, 1000)
              create_post_timing(p3, some_user, 1500)
              create_post_timing(p4, some_user, 750)

              moved_to =
                topic.move_posts(user, [p1.id, p4.id], destination_topic_id: destination_topic.id)

              expect(
                PostTiming.where(topic_id: topic.id, user_id: some_user.id).pluck(
                  :post_number,
                  :msecs,
                ),
              ).to contain_exactly([1, 500], [2, 1000], [3, 1500])

              expect(
                PostTiming.where(topic_id: moved_to.id, user_id: some_user.id).pluck(
                  :post_number,
                  :msecs,
                ),
              ).to contain_exactly([2, 500], [3, 750])
            end

            it "moves timings when post timing exists in destination topic" do
              PostTiming.create!(
                topic_id: destination_topic.id,
                user_id: some_user.id,
                post_number: 2,
                msecs: 800,
              )
              create_post_timing(p1, some_user, 500)

              moved_to = topic.move_posts(user, [p1.id], destination_topic_id: destination_topic.id)

              expect(
                PostTiming.where(topic_id: moved_to.id, user_id: some_user.id).pluck(
                  :post_number,
                  :msecs,
                ),
              ).to contain_exactly([2, 500])
            end
          end

          it "updates topic_user.liked values for both source and destination topics" do
            expect(TopicUser.find_by(topic: topic, user: user).liked).to eq(false)

            like =
              Fabricate(
                :post_action,
                post: p3,
                user: user,
                post_action_type_id: PostActionType.types[:like],
              )
            expect(TopicUser.find_by(topic: topic, user: user).liked).to eq(true)

            expect(TopicUser.find_by(topic: destination_topic, user: user)).to eq(nil)
            topic.move_posts(user, [p3.id], destination_topic_id: destination_topic.id)

            expect(TopicUser.find_by(topic: topic, user: user).liked).to eq(false)
            expect(TopicUser.find_by(topic: destination_topic, user: user).liked).to eq(true)
          end

          it "copies the post revisions from first post to the new post" do
            p1.revise(another_user, { raw: "A different raw content" })

            moved_to = topic.move_posts(user, [p1.id], destination_topic_id: destination_topic.id)
            new_post = moved_to.posts.last

            expect(new_post.id).not_to eq(p1.id)
            expect(new_post.version).to eq(2)
            expect(new_post.public_version).to eq(2)
            expect(new_post.post_revisions.size).to eq(1)
          end

          context "with subfolder installs" do
            before { set_subfolder "/forum" }

            it "creates a small action with correct post url" do
              moved_to = topic.move_posts(user, [p2.id], destination_topic_id: destination_topic.id)
              small_action = topic.posts.last

              expect(small_action.post_type).to eq(Post.types[:small_action])

              expected_text =
                I18n.t(
                  "move_posts.existing_topic_moderator_post",
                  count: 1,
                  topic_link: "[#{moved_to.title}](#{p2.reload.relative_url})",
                  locale: :en,
                )

              expect(small_action.raw).to eq(expected_text)
            end
          end

          context "with read state and other stats per user" do
            def create_topic_user(user, topic, opts = {})
              notification_level = opts.delete(:notification_level) || :regular

              Fabricate(
                :topic_user,
                opts.merge(
                  notification_level: TopicUser.notification_levels[notification_level],
                  topic: topic,
                  user: user,
                ),
              )
            end

            fab!(:user1, :user)
            fab!(:user2, :user)
            fab!(:user3, :user)
            fab!(:admin1, :admin)
            fab!(:admin2, :admin)

            it "leaves post numbers unchanged when they were lower then the topic's highest post number" do
              Fabricate(:post, topic: destination_topic)
              Fabricate(:whisper, topic: destination_topic)

              destination_topic.reload
              expect(destination_topic.highest_post_number).to eq(2)
              expect(destination_topic.highest_staff_post_number).to eq(3)

              create_topic_user(user1, topic, last_read_post_number: 3, last_emailed_post_number: 3)
              create_topic_user(
                user1,
                destination_topic,
                last_read_post_number: 1,
                last_emailed_post_number: 1,
              )

              create_topic_user(user2, topic, last_read_post_number: 3, last_emailed_post_number: 3)
              create_topic_user(
                user2,
                destination_topic,
                last_read_post_number: 2,
                last_emailed_post_number: 2,
              )

              create_topic_user(
                admin1,
                topic,
                last_read_post_number: 3,
                last_emailed_post_number: 3,
              )
              create_topic_user(
                admin1,
                destination_topic,
                last_read_post_number: 2,
                last_emailed_post_number: 1,
              )

              create_topic_user(
                admin2,
                topic,
                last_read_post_number: 3,
                last_emailed_post_number: 3,
              )
              create_topic_user(
                admin2,
                destination_topic,
                last_read_post_number: 3,
                last_emailed_post_number: 3,
              )

              moved_to_topic =
                topic.move_posts(user, [p1.id, p2.id], destination_topic_id: destination_topic.id)

              expect(TopicUser.find_by(topic: moved_to_topic, user: user1)).to have_attributes(
                last_read_post_number: 1,
                last_emailed_post_number: 1,
              )

              expect(TopicUser.find_by(topic: moved_to_topic, user: user2)).to have_attributes(
                last_read_post_number: 5,
                last_emailed_post_number: 5,
              )

              expect(TopicUser.find_by(topic: moved_to_topic, user: admin1)).to have_attributes(
                last_read_post_number: 2,
                last_emailed_post_number: 1,
              )

              expect(TopicUser.find_by(topic: moved_to_topic, user: admin2)).to have_attributes(
                last_read_post_number: 5,
                last_emailed_post_number: 5,
              )
            end

            it "correctly updates existing topic_user records" do
              destination_topic.update!(created_at: 1.day.ago)

              original_topic_user1 =
                create_topic_user(
                  user1,
                  topic,
                  last_read_post_number: 5,
                  first_visited_at: 5.hours.ago,
                  last_visited_at: 30.minutes.ago,
                  notification_level: :tracking,
                ).reload
              destination_topic_user1 =
                create_topic_user(
                  user1,
                  destination_topic,
                  last_read_post_number: 5,
                  first_visited_at: 7.hours.ago,
                  last_visited_at: 2.hours.ago,
                  notification_level: :watching,
                ).reload

              original_topic_user2 =
                create_topic_user(
                  user2,
                  topic,
                  last_read_post_number: 5,
                  first_visited_at: 3.hours.ago,
                  last_visited_at: 1.hour.ago,
                  notification_level: :watching,
                ).reload
              destination_topic_user2 =
                create_topic_user(
                  user2,
                  destination_topic,
                  last_read_post_number: 5,
                  first_visited_at: 2.hours.ago,
                  last_visited_at: 1.hour.ago,
                  notification_level: :tracking,
                ).reload

              new_topic =
                topic.move_posts(user, [p1.id, p2.id], destination_topic_id: destination_topic.id)

              expect(TopicUser.find_by(topic: new_topic, user: user)).to have_attributes(
                notification_level: TopicUser.notification_levels[:tracking],
                posted: true,
              )

              expect(TopicUser.find_by(topic: new_topic, user: user1)).to have_attributes(
                first_visited_at: destination_topic_user1.first_visited_at,
                last_visited_at: original_topic_user1.last_visited_at,
                notification_level: destination_topic_user1.notification_level,
                posted: false,
              )

              expect(TopicUser.find_by(topic: new_topic, user: user2)).to have_attributes(
                first_visited_at: original_topic_user2.first_visited_at,
                last_visited_at: destination_topic_user2.last_visited_at,
                notification_level: destination_topic_user2.notification_level,
                posted: false,
              )
            end
          end
        end

        context "when moving old posts to an existing topic" do
          fab!(:from_topic) do
            Fabricate(
              :topic,
              user: user,
              created_at: 21.days.ago,
              bumped_at: 21.days.ago,
              updated_at: 21.days.ago,
            )
          end

          fab!(:from_topic_with_newer_op) do
            Fabricate(
              :topic,
              user: user,
              created_at: 1.day.ago,
              bumped_at: 1.day.ago,
              updated_at: 1.day.ago,
            )
          end

          fab!(:to_topic) do
            Fabricate(
              :topic,
              user: user,
              created_at: 22.days.ago,
              bumped_at: 22.days.ago,
              updated_at: 22.days.ago,
            )
          end

          fab!(:to_p1) do
            Fabricate(
              :post,
              topic: to_topic,
              user: user,
              created_at: 9.days.ago,
              updated_at: 9.days.ago,
            )
          end

          fab!(:to_p2) do
            Fabricate(
              :post,
              topic: to_topic,
              user: user,
              created_at: 7.days.ago,
              updated_at: 7.days.ago,
            )
          end

          fab!(:from_p1) do
            Fabricate(
              :post,
              topic: from_topic,
              user: user,
              created_at: 8.days.ago,
              updated_at: 8.days.ago,
            )
          end

          fab!(:from_p2) do
            Fabricate(
              :post,
              topic: from_topic,
              user: user,
              created_at: 6.days.ago,
              updated_at: 6.days.ago,
            )
          end

          fab!(:from_topic_with_newer_op_p1) do
            Fabricate(
              :post,
              topic: from_topic_with_newer_op,
              user: user,
              created_at: 1.day.ago,
              updated_at: 1.day.ago,
            )
          end

          it "does not change bumped_at when first post gets moved and is older" do
            # from_p1 was the first post in from_topic
            to_topic_bumped_at = to_topic.bumped_at
            moved_to =
              from_topic.move_posts(
                user,
                [from_p1.id],
                destination_topic_id: to_topic.id,
                chronological_order: true,
              )
            expect(moved_to.bumped_at).to eq_time(to_topic_bumped_at)
          end

          it "sets bumped_at to now when moved post becomes latest post" do
            # from_p2 will be the latest post once moved
            moved_to =
              from_topic.move_posts(
                user,
                [from_p2.id],
                destination_topic_id: to_topic.id,
                chronological_order: true,
              )
            expect(moved_to.bumped_at).to eq_time(Time.zone.now)
          end

          it "sets bumped_at to now if first post gets moved and is newer (chronological)" do
            moved_to =
              from_topic_with_newer_op.move_posts(
                user,
                [from_topic_with_newer_op_p1.id],
                destination_topic_id: to_topic.id,
                chronological_order: true,
              )
            expect(moved_to.bumped_at).to eq_time(Time.zone.now)
          end

          it "sets bumped_at to now if first post gets moved and is newer (sequential)" do
            moved_to =
              from_topic_with_newer_op.move_posts(
                user,
                [from_topic_with_newer_op_p1.id],
                destination_topic_id: to_topic.id,
                chronological_order: false,
              )
            expect(moved_to.bumped_at).to eq_time(Time.zone.now)
          end
        end

        context "when moved to a message" do
          it "works correctly" do
            topic.expects(:add_moderator_post).once
            new_topic =
              topic.move_posts(
                user,
                [p2.id, p4.id],
                title: "new testing topic name",
                archetype: "private_message",
              )

            expect(
              TopicUser.find_by(user_id: user.id, topic_id: topic.id).last_read_post_number,
            ).to eq(p3.post_number)

            expect(new_topic).to be_present
            expect(
              [
                new_topic.user_id,
                new_topic.last_post_user_id,
                *new_topic.featured_user_ids,
              ].uniq.size,
            ).to eq([new_topic.posts.distinct.pluck(:user_id).size, 5].min)
            expect(new_topic.like_count).to eq(1)

            expect(new_topic.archetype).to eq(Archetype.private_message)
            expect(topic.featured_user1_id).to be_blank
            expect(new_topic.posts.by_post_number).to match_array([p2, p4])

            new_topic.reload
            expect(new_topic.posts_count).to eq(2)
            expect(new_topic.highest_post_number).to eq(2)

            p4.reload
            expect(new_topic.last_post_user_id).to eq(p4.user_id)
            expect(new_topic.last_posted_at).to eq_time(p4.created_at)
            expect(new_topic.bumped_at).to eq_time(Time.zone.now)

            p2.reload
            expect(p2.sort_order).to eq(1)
            expect(p2.post_number).to eq(1)
            expect(p2.topic_links.first.topic_id).to eq(new_topic.id)

            expect(p4.post_number).to eq(2)
            expect(p4.sort_order).to eq(2)

            topic.reload
            expect(topic.featured_user1_id).to be_blank
            expect(topic.like_count).to eq(0)
            expect(topic.posts_count).to eq(2)
            expect(topic.posts.by_post_number).to match_array([p1, p3])
            expect(topic.highest_post_number).to eq(p3.post_number)

            # both the like and was_liked user actions should be correct
            action = UserAction.find_by(user_id: another_user.id)
            expect(action.target_topic_id).to eq(new_topic.id)

            expect(
              TopicUser.exists?(
                user_id: another_user,
                topic_id: new_topic.id,
                notification_level: TopicUser.notification_levels[:watching],
                notifications_reason_id: TopicUser.notification_reasons[:created_topic],
              ),
            ).to eq(true)
            expect(
              TopicUser.exists?(
                user_id: user,
                topic_id: new_topic.id,
                notification_level: TopicUser.notification_levels[:watching],
                notifications_reason_id: TopicUser.notification_reasons[:created_post],
              ),
            ).to eq(true)
          end
        end

        shared_examples "moves email related stuff" do
          it "moves incoming email" do
            Fabricate(:incoming_email, user: old_post.user, topic: old_post.topic, post: old_post)

            new_topic = topic.move_posts(user, [old_post.id], title: "new testing topic name")
            new_post = new_topic.first_post
            email = new_post.incoming_email

            expect(email).to be_present
            expect(email.topic_id).to eq(new_topic.id)
            expect(email.post_id).to eq(new_post.id)

            unless old_post.id == new_post.id
              expect(old_post.reload.incoming_email).to_not be_present
            end
          end

          it "moves email log entries" do
            old_topic = old_post.topic

            2.times do
              Fabricate(:email_log, user: old_post.user, post: old_post, email_type: :mailing_list)
            end

            some_post = Fabricate(:post)

            Fabricate(:email_log, user: some_post.user, post: some_post, email_type: :mailing_list)

            expect(EmailLog.where(post_id: old_post.id).count).to eq(2)

            new_topic = old_topic.move_posts(user, [old_post.id], title: "new testing topic name")

            new_post = new_topic.first_post

            expect(EmailLog.where(post_id: new_post.id).count).to eq(2)
          end

          it "preserves post attributes" do
            old_post.update_columns(
              cook_method: Post.cook_methods[:email],
              via_email: true,
              raw_email: "raw email content",
            )

            new_topic =
              old_post.topic.move_posts(user, [old_post.id], title: "new testing topic name")
            new_post = new_topic.first_post

            expect(new_post.cook_method).to eq(Post.cook_methods[:email])
            expect(new_post.via_email).to eq(true)
            expect(new_post.raw_email).to eq("raw email content")
          end
        end

        context "when moving the first post" do
          it "copies the OP, doesn't delete it" do
            topic.expects(:add_moderator_post).once
            new_topic = topic.move_posts(user, [p1.id, p2.id], title: "new testing topic name")

            expect(new_topic).to be_present
            expect(new_topic.posts.by_post_number.first.raw).to eq(p1.raw)
            expect(new_topic.posts_count).to eq(2)
            expect(new_topic.highest_post_number).to eq(2)

            # First post didn't move
            p1.reload
            expect(p1.sort_order).to eq(1)
            expect(p1.post_number).to eq(1)
            expect(p1.topic_id).to eq(topic.id)
            expect(p1.reply_count).to eq(1)

            # New first post
            new_first = new_topic.posts.where(post_number: 1).first
            expect(new_first.reply_count).to eq(1)
            expect(new_first.created_at).to eq_time(p1.created_at)

            # Second post is in a new topic
            p2.reload
            expect(p2.post_number).to eq(2)
            expect(p2.sort_order).to eq(2)
            expect(p2.topic_id).to eq(new_topic.id)
            expect(p2.reply_to_post_number).to eq(1)
            expect(p2.reply_count).to eq(0)

            topic.reload
            expect(topic.posts.by_post_number).to match_array([p1, p3, p4])
            expect(topic.highest_post_number).to eq(p4.post_number)

            # updates replies for posts moved to same topic
            expect(PostReply.where(reply_post_id: p2.id).pluck(:post_id)).to contain_exactly(
              new_first.id,
            )

            # leaves replies to the first post of the original topic unchanged
            expect(PostReply.where(reply_post_id: p3.id).pluck(:post_id)).to contain_exactly(p1.id)
          end

          it "preserves post actions in the new post" do
            PostActionCreator.like(another_user, p1)

            new_topic = topic.move_posts(user, [p1.id], title: "new testing topic name")
            new_post = new_topic.posts.where(post_number: 1).first

            expect(new_topic.like_count).to eq(1)
            expect(new_post.like_count).to eq(1)
            expect(new_post.post_actions.size).to eq(1)
          end

          it "preserves the custom_fields in the new post" do
            custom_fields = { "some_field" => "payload" }
            p1.custom_fields = custom_fields
            p1.save_custom_fields

            new_topic = topic.move_posts(user, [p1.id], title: "new testing topic name")

            expect(new_topic.first_post.custom_fields).to eq(custom_fields)
          end

          it "preserves the post revisions in the new post" do
            p1.revise(another_user, { raw: "A different raw content" })

            new_topic = topic.move_posts(user, [p1.id], title: "new testing topic name")
            new_post = new_topic.posts.where(post_number: 1).first

            expect(new_post.id).not_to eq(p1.id)
            expect(new_post.version).to eq(2)
            expect(new_post.public_version).to eq(2)
            expect(new_post.post_revisions.size).to eq(1)
          end

          include_examples "moves email related stuff" do
            let!(:old_post) { p1 }
          end
        end

        context "when moving replies" do
          include_examples "moves email related stuff" do
            let!(:old_post) { p3 }
          end
        end

        context "when moving to an existing topic with a deleted post" do
          before { topic.expects(:add_moderator_post) }

          fab!(:destination_topic) { Fabricate(:topic, user: user) }
          fab!(:destination_op) { Fabricate(:post, topic: destination_topic, user: user) }
          fab!(:destination_deleted_reply) do
            Fabricate(:post, topic: destination_topic, user: another_user)
          end
          let(:moved_to) do
            topic.move_posts(user, [p2.id, p4.id], destination_topic_id: destination_topic.id)
          end

          it "works correctly" do
            destination_deleted_reply.trash!

            expect(moved_to).to eq(destination_topic)

            # Check out new topic
            moved_to.reload
            expect(moved_to.posts_count).to eq(3)
            expect(moved_to.highest_post_number).to eq(4)

            # Posts should be re-ordered
            p2.reload
            expect(p2.sort_order).to eq(3)
            expect(p2.post_number).to eq(3)
            expect(p2.topic_id).to eq(moved_to.id)
            expect(p2.reply_count).to eq(1)
            expect(p2.reply_to_post_number).to eq(nil)

            p4.reload
            expect(p4.post_number).to eq(4)
            expect(p4.sort_order).to eq(4)
            expect(p4.topic_id).to eq(moved_to.id)
            expect(p4.reply_to_post_number).to eq(p2.post_number)
          end
        end

        context "when moving to an existing closed topic" do
          fab!(:destination_topic) { Fabricate(:topic, closed: true) }

          it "works correctly for admin" do
            moved_to =
              topic.move_posts(admin, [p1.id, p2.id], destination_topic_id: destination_topic.id)
            expect(moved_to).to be_present

            moved_to.reload
            expect(moved_to.posts_count).to eq(2)
            expect(moved_to.highest_post_number).to eq(2)
          end
        end

        context "when moving chronologically to an existing topic" do
          fab!(:destination_topic) { Fabricate(:topic, user: user) }
          fab!(:destination_op) do
            Fabricate(
              :post,
              topic: destination_topic,
              user: user,
              created_at: p2.created_at + 30.minutes,
            )
          end

          it "works correctly with post_number gap in destination" do
            destination_p6 =
              Fabricate(
                :post,
                topic: destination_topic,
                user: another_user,
                created_at: p3.created_at + 5.minutes,
                post_number: 6,
                reply_count: 1,
              )
            destination_p7 =
              Fabricate(
                :post,
                topic: destination_topic,
                user: another_user,
                created_at: p3.created_at + 10.minutes,
                reply_to_post_number: destination_p6.post_number,
              )
            destination_p6.replies << destination_p7

            # after: p2(-2h) destination_op p3(-1h) destination_p6 destination_p7 p4(-45min)

            topic.expects(:add_moderator_post).once
            moved_to =
              topic.move_posts(
                user,
                [p2.id, p3.id, p4.id],
                destination_topic_id: destination_topic.id,
                chronological_order: true,
              )
            expect(moved_to).to eq(destination_topic)

            # Check out destination topic
            moved_to.reload
            expect(moved_to.posts_count).to eq(6)
            expect(moved_to.highest_post_number).to eq(8)
            expect(moved_to.user_id).to eq(p2.user_id)
            expect(moved_to.like_count).to eq(1)
            expect(moved_to.category_id).to eq(SiteSetting.uncategorized_category_id)
            p4.reload
            expect(moved_to.last_post_user_id).to eq(p4.user_id)
            expect(moved_to.last_posted_at).to eq_time(p4.created_at)

            # Posts should be re-ordered
            p2.reload
            expect(p2.sort_order).to eq(1)
            expect(p2.post_number).to eq(1)
            expect(p2.topic_id).to eq(moved_to.id)
            expect(p2.reply_count).to eq(1)
            expect(p2.reply_to_post_number).to eq(nil)

            destination_op.reload
            expect(destination_op.sort_order).to eq(2)
            expect(destination_op.post_number).to eq(2)
            expect(destination_op.reply_count).to eq(0)
            expect(destination_op.reply_to_post_number).to eq(nil)

            p3.reload
            expect(p3.post_number).to eq(3)
            expect(p3.sort_order).to eq(3)
            expect(p3.topic_id).to eq(moved_to.id)
            expect(p3.reply_count).to eq(0)
            expect(p3.reply_to_post_number).to eq(nil)

            destination_p6.reload
            expect(destination_p6.post_number).to eq(6)
            expect(destination_p6.sort_order).to eq(6)
            expect(destination_p6.reply_count).to eq(1)
            expect(destination_p6.reply_to_post_number).to eq(nil)

            destination_p7.reload
            expect(destination_p7.post_number).to eq(7)
            expect(destination_p7.sort_order).to eq(7)
            expect(destination_p7.reply_count).to eq(0)
            expect(destination_p7.reply_to_post_number).to eq(6)

            p4.reload
            expect(p4.post_number).to eq(8)
            expect(p4.sort_order).to eq(8)
            expect(p4.topic_id).to eq(moved_to.id)
            expect(p4.reply_count).to eq(0)
            expect(p4.reply_to_post_number).to eq(1)

            # Check out the original topic
            topic.reload
            expect(topic.posts_count).to eq(1)
            expect(topic.featured_user1_id).to be_blank
            expect(topic.like_count).to eq(0)
            expect(topic.posts.by_post_number).to match_array([p1])
            expect(topic.highest_post_number).to eq(p1.post_number)

            # Should notify correctly
            notification =
              p2.user.notifications.where(notification_type: Notification.types[:moved_post]).first

            expect(notification.topic_id).to eq(destination_topic.id)
            expect(notification.post_number).to eq(p2.post_number)

            # Should update last reads
            expect(
              TopicUser.find_by(user_id: user.id, topic_id: topic.id).last_read_post_number,
            ).to eq(p1.post_number)
          end

          it "works correctly keeping replies in destination" do
            destination_p2 =
              Fabricate(
                :post,
                topic: destination_topic,
                user: another_user,
                created_at: p3.created_at - 10.minutes,
                post_number: 2,
                reply_count: 1,
              )
            destination_p3 =
              Fabricate(
                :post,
                topic: destination_topic,
                user: another_user,
                created_at: p4.created_at + 5.minutes,
                reply_to_post_number: destination_p2.post_number,
                reply_count: 1,
              )
            destination_p4 =
              Fabricate(
                :post,
                topic: destination_topic,
                user: another_user,
                created_at: p4.created_at + 10.minutes,
                reply_to_post_number: destination_p3.post_number,
              )
            destination_p2.replies << destination_p3
            destination_p3.replies << destination_p4

            # after: destination_op destination_p2 p3(-1h) p4(-45min) destination_p3 destination_p4

            topic.expects(:add_moderator_post).once
            moved_to =
              topic.move_posts(
                user,
                [p3.id, p4.id],
                destination_topic_id: destination_topic.id,
                chronological_order: true,
              )
            expect(moved_to).to eq(destination_topic)

            # Check out destination topic
            moved_to.reload
            expect(moved_to.posts_count).to eq(6)
            expect(moved_to.highest_post_number).to eq(6)
            expect(moved_to.user_id).to eq(destination_op.user_id)
            expect(moved_to.like_count).to eq(1)
            expect(moved_to.category_id).to eq(SiteSetting.uncategorized_category_id)

            # Posts should be re-ordered
            destination_op.reload
            expect(destination_op.sort_order).to eq(1)
            expect(destination_op.post_number).to eq(1)

            destination_p2.reload
            expect(destination_p2.post_number).to eq(2)
            expect(destination_p2.sort_order).to eq(2)
            expect(destination_p2.reply_count).to eq(1)
            expect(destination_p2.reply_to_post_number).to eq(nil)

            p3.reload
            expect(p3.post_number).to eq(3)
            expect(p3.sort_order).to eq(3)
            expect(p3.topic_id).to eq(moved_to.id)
            expect(p3.reply_count).to eq(0)
            expect(p3.reply_to_post_number).to eq(nil)

            p4.reload
            expect(p4.post_number).to eq(4)
            expect(p4.sort_order).to eq(4)
            expect(p4.topic_id).to eq(moved_to.id)
            expect(p4.reply_count).to eq(0)
            expect(p4.reply_to_post_number).to eq(nil)

            destination_p3.reload
            expect(destination_p3.post_number).to eq(5)
            expect(destination_p3.sort_order).to eq(5)
            expect(destination_p3.reply_count).to eq(1)
            expect(destination_p3.reply_to_post_number).to eq(destination_p2.post_number)

            destination_p4.reload
            expect(destination_p4.post_number).to eq(6)
            expect(destination_p4.sort_order).to eq(6)
            expect(destination_p4.reply_count).to eq(0)
            expect(destination_p4.reply_to_post_number).to eq(destination_p3.post_number)

            # Check out the original topic
            topic.reload
            expect(topic.posts_count).to eq(2)
            expect(
              [topic.user_id, topic.last_post_user_id, *topic.featured_user_ids].uniq.size,
            ).to eq([topic.posts.distinct.pluck(:user_id).size, 5].min)
            expect(topic.like_count).to eq(0)
            expect(topic.posts.by_post_number).to match_array([p1, p2])
            expect(topic.highest_post_number).to eq(p2.post_number)

            # Should update last reads
            expect(
              TopicUser.find_by(user_id: user.id, topic_id: topic.id).last_read_post_number,
            ).to eq(p2.post_number)
          end

          it "works correctly when moving the first post" do
            # forcing a different user_id than p1.user_id
            destination_topic.update_column(:user_id, another_user.id)
            destination_op.update_column(:user_id, another_user.id)

            # after: p1(-3h) destination_op

            topic.expects(:add_moderator_post).once
            moved_to =
              topic.move_posts(
                user,
                [p1.id],
                destination_topic_id: destination_topic.id,
                chronological_order: true,
              )
            expect(moved_to).to eq(destination_topic)

            # Check out destination topic
            moved_to.reload
            expect(moved_to.posts_count).to eq(2)
            expect(moved_to.highest_post_number).to eq(2)
            expect(moved_to.user_id).to eq(p1.user_id)
            expect(moved_to.like_count).to eq(0)

            # First post didn't move
            p1.reload
            expect(p1.sort_order).to eq(1)
            expect(p1.post_number).to eq(1)
            expect(p1.topic_id).to eq(topic.id)
            expect(p1.reply_count).to eq(2)

            # New first post
            new_first = moved_to.posts.where(post_number: 1).first
            expect(new_first.sort_order).to eq(1)
            expect(new_first.reply_count).to eq(0)
            expect(new_first.created_at).to eq_time(p1.created_at)

            destination_op.reload
            expect(destination_op.sort_order).to eq(2)
            expect(destination_op.post_number).to eq(2)

            # Check out the original topic
            topic.reload
            expect(topic.posts_count).to eq(4)
            expect(topic.featured_user_ids).to include(p2.user_id)
            expect(topic.like_count).to eq(1)
            expect(topic.posts.by_post_number).to match_array([p1, p2, p3, p4])
            expect(topic.highest_post_number).to eq(p4.post_number)
          end

          it "correctly remaps quotes for shifted posts on destination topic" do
            destination_p8 =
              Fabricate(
                :post,
                topic: destination_topic,
                user: another_user,
                created_at: p6.created_at + 10.minutes,
              )

            raw = <<~RAW
            [quote="dan, post:#{destination_p8.post_number}, topic:#{destination_p8.topic_id}, full:true"]
            some quote from the other post
            [/quote]

            the quote above should be updated with new post number and topic id
            RAW

            p3.update!(raw: raw)
            p3.rebake!

            expect {
              topic.move_posts(
                user,
                [p6.id],
                destination_topic_id: destination_topic.id,
                chronological_order: true,
              )
            }.to change { p6.reload.topic_id }.and change {
                    destination_p8.reload.post_number
                  }.and change { p3.reload.raw }.and change { p3.baked_version }.to(nil)

            expect(p3.raw).to include(
              "post:#{destination_p8.post_number}, topic:#{destination_p8.topic_id}",
            )
          end

          it "moving all posts will close the topic" do
            topic.expects(:add_moderator_post).twice
            posts_to_move = [p1.id, p2.id, p3.id, p4.id]
            moved_to =
              topic.move_posts(
                user,
                posts_to_move,
                destination_topic_id: destination_topic.id,
                chronological_order: true,
              )
            expect(moved_to).to be_present

            topic.reload
            expect(topic).to be_closed
          end

          it "doesn't close the topic when not all posts were moved" do
            topic.expects(:add_moderator_post).once
            posts_to_move = [p2.id, p3.id]
            moved_to =
              topic.move_posts(
                user,
                posts_to_move,
                destination_topic_id: destination_topic.id,
                chronological_order: true,
              )
            expect(moved_to).to be_present

            topic.reload
            expect(topic).to_not be_closed
          end

          it "doesn't close the topic when all posts except the first one were moved" do
            topic.expects(:add_moderator_post).once
            posts_to_move = [p2.id, p3.id, p4.id]
            moved_to =
              topic.move_posts(
                user,
                posts_to_move,
                destination_topic_id: destination_topic.id,
                chronological_order: true,
              )
            expect(moved_to).to be_present

            topic.reload
            expect(topic).to_not be_closed
          end

          it "schedules topic deleting when all posts were moved" do
            SiteSetting.delete_merged_stub_topics_after_days = 7
            freeze_time

            topic.expects(:add_moderator_post).twice
            posts_to_move = [p1.id, p2.id, p3.id, p4.id]
            moved_to =
              topic.move_posts(
                user,
                posts_to_move,
                destination_topic_id: destination_topic.id,
                chronological_order: true,
              )
            expect(moved_to).to be_present

            timer = topic.topic_timers.find_by(status_type: TopicTimer.types[:delete])
            expect(timer).to be_present
            expect(timer.execute_at).to eq_time(7.days.from_now)
          end

          it "doesn't schedule topic deleting when not all posts were moved" do
            SiteSetting.delete_merged_stub_topics_after_days = 7

            topic.expects(:add_moderator_post).once
            posts_to_move = [p1.id, p2.id, p3.id]
            moved_to =
              topic.move_posts(
                user,
                posts_to_move,
                destination_topic_id: destination_topic.id,
                chronological_order: true,
              )
            expect(moved_to).to be_present

            timer = topic.topic_timers.find_by(status_type: TopicTimer.types[:delete])
            expect(timer).to be_nil
          end

          it "doesn't schedule topic deleting when all posts were moved if it's disabled in settings" do
            SiteSetting.delete_merged_stub_topics_after_days = 0

            topic.expects(:add_moderator_post).twice
            posts_to_move = [p1.id, p2.id, p3.id, p4.id]
            moved_to =
              topic.move_posts(
                user,
                posts_to_move,
                destination_topic_id: destination_topic.id,
                chronological_order: true,
              )
            expect(moved_to).to be_present

            timer = topic.topic_timers.find_by(status_type: TopicTimer.types[:delete])
            expect(timer).to be_nil
          end

          it "ignores moderator posts and closes the topic if all regular posts were moved" do
            add_moderator_post_to topic, Post.types[:moderator_action]
            add_moderator_post_to topic, Post.types[:small_action]

            posts_to_move = [p1.id, p2.id, p3.id, p4.id]
            topic.move_posts(
              user,
              posts_to_move,
              destination_topic_id: destination_topic.id,
              chronological_order: true,
            )

            topic.reload
            expect(topic).to be_closed
          end

          it "does not try to move small action posts" do
            small_action =
              Fabricate(
                :post,
                topic: topic,
                raw: "A small action",
                post_type: Post.types[:small_action],
              )
            moved_to =
              topic.move_posts(
                user,
                [p1.id, p2.id, p3.id, p4.id, small_action.id],
                destination_topic_id: destination_topic.id,
                chronological_order: true,
              )

            moved_to.reload
            expect(moved_to.posts_count).to eq(5)
            expect(small_action.topic_id).to eq(topic.id)

            moderator_post = topic.posts.find_by(post_number: 2)
            expect(moderator_post.raw).to include("4 posts were merged")
          end

          it "updates existing notifications" do
            n2 = Fabricate(:mentioned_notification, post: p2, user: another_user)
            n4 = Fabricate(:mentioned_notification, post: p4, user: another_user)
            dest_nop = Fabricate(:mentioned_notification, post: destination_op, user: another_user)

            moved_to =
              topic.move_posts(
                user,
                [p2.id],
                destination_topic_id: destination_topic.id,
                chronological_order: true,
              )

            n2 = Notification.find(n2.id)
            expect(n2.topic_id).to eq(moved_to.id)
            expect(n2.post_number).to eq(1)
            expect(n2.data_hash[:topic_title]).to eq(moved_to.title)

            n4 = Notification.find(n4.id)
            expect(n4.topic_id).to eq(topic.id)
            expect(n4.post_number).to eq(4)

            dest_nop = Notification.find(dest_nop.id)
            expect(dest_nop.post_number).to eq(2)
          end

          it "deletes notifications for users not allowed to see the topic" do
            another_admin = Fabricate(:admin)
            staff_category = Fabricate(:private_category, group: Group[:staff])
            user_notification = Fabricate(:mentioned_notification, post: p3, user: another_user)
            admin_notification = Fabricate(:mentioned_notification, post: p3, user: another_admin)

            destination_topic.update!(category_id: staff_category.id)
            topic.move_posts(
              user,
              [p3.id],
              destination_topic_id: destination_topic.id,
              chronological_order: true,
            )

            expect(Notification.exists?(user_notification.id)).to eq(false)
            expect(Notification.exists?(admin_notification.id)).to eq(true)
          end

          context "with post timings" do
            fab!(:some_user, :user)

            it "successfully moves timings" do
              create_post_timing(p1, some_user, 500)
              create_post_timing(p2, some_user, 1000)
              create_post_timing(p3, some_user, 1500)
              create_post_timing(p4, some_user, 750)

              moved_to =
                topic.move_posts(
                  user,
                  [p1.id, p4.id],
                  destination_topic_id: destination_topic.id,
                  chronological_order: true,
                )

              expect(
                PostTiming.where(topic_id: topic.id, user_id: some_user.id).pluck(
                  :post_number,
                  :msecs,
                ),
              ).to contain_exactly([1, 500], [2, 1000], [3, 1500])

              expect(
                PostTiming.where(topic_id: moved_to.id, user_id: some_user.id).pluck(
                  :post_number,
                  :msecs,
                ),
              ).to contain_exactly([1, 500], [3, 750])
            end

            it "moves timings when post timing exists in destination topic" do
              destination_p2 =
                Fabricate(
                  :post,
                  topic: destination_topic,
                  user: another_user,
                  created_at: destination_op.created_at + 10.minutes,
                  post_number: 2,
                )
              destination_p3 =
                Fabricate(
                  :post,
                  topic: destination_topic,
                  user: another_user,
                  created_at: destination_op.created_at + 15.minutes,
                  post_number: 3,
                )
              destination_topic.update!(highest_post_number: 3)

              PostTiming.create!(
                topic_id: destination_topic.id,
                user_id: some_user.id,
                post_number: 4,
                msecs: 800,
              )
              create_post_timing(destination_op, some_user, 1500)
              create_post_timing(destination_p2, some_user, 2000)
              create_post_timing(destination_p3, some_user, 1250)
              create_post_timing(p1, some_user, 500)

              moved_to =
                topic.move_posts(
                  user,
                  [p1.id],
                  destination_topic_id: destination_topic.id,
                  chronological_order: true,
                )

              expect(
                PostTiming.where(topic_id: moved_to.id, user_id: some_user.id).pluck(
                  :post_number,
                  :msecs,
                ),
              ).to contain_exactly([1, 500], [2, 1500], [3, 2000], [4, 1250])
            end
          end

          it "updates topic_user.liked values for both source and destination topics" do
            expect(TopicUser.find_by(topic: topic, user: user).liked).to eq(false)

            like =
              Fabricate(
                :post_action,
                post: p3,
                user: user,
                post_action_type_id: PostActionType.types[:like],
              )
            expect(TopicUser.find_by(topic: topic, user: user).liked).to eq(true)

            expect(TopicUser.find_by(topic: destination_topic, user: user)).to eq(nil)
            topic.move_posts(
              user,
              [p3.id],
              destination_topic_id: destination_topic.id,
              chronological_order: true,
            )

            expect(TopicUser.find_by(topic: topic, user: user).liked).to eq(false)
            expect(TopicUser.find_by(topic: destination_topic, user: user).liked).to eq(true)
          end

          it "allows moving posts from multiple topics into one existing topic" do
            dest_topic = Fabricate(:topic, user: user, created_at: 5.hours.ago)
            Fabricate(:post, topic: dest_topic, created_at: 5.hours.ago)
            create_post_timing(dest_topic.first_post, user, 100)

            source_1_topic = Fabricate(:topic, user: user, created_at: 4.hours.ago)
            Fabricate(:post, topic: source_1_topic, user: user, created_at: 4.hours.ago)
            create_post_timing(source_1_topic.first_post, user, 200)
            source_1_post =
              Fabricate(:post, topic: source_1_topic, user: user, created_at: 3.hours.ago)
            create_post_timing(source_1_topic.posts.second, user, 300)

            source_2_topic = Fabricate(:topic, user: user, created_at: 2.hours.ago)
            Fabricate(:post, topic: source_2_topic, user: user, created_at: 2.hours.ago)
            create_post_timing(source_2_topic.first_post, user, 400)
            source_2_post =
              Fabricate(:post, topic: source_2_topic, user: user, created_at: 1.hour.ago)
            create_post_timing(source_2_topic.posts.second, user, 500)

            moved_to =
              source_2_topic.move_posts(
                user,
                [source_2_post.id],
                destination_topic_id: dest_topic.id,
                chronological_order: true,
              )

            expect(moved_to).to be_present
            dest_topic.reload

            moved_to_too =
              source_1_topic.move_posts(
                user,
                [source_1_post.id],
                destination_topic_id: dest_topic.id,
                chronological_order: true,
              )

            expect(moved_to_too).to be_present

            expect(
              PostTiming.where(topic_id: dest_topic.id).pluck(:post_number, :msecs),
            ).to contain_exactly([1, 100], [2, 300], [3, 500])
          end

          it "handles moving two older first posts into a newer destination" do
            source_1_topic = Fabricate(:topic, user: user, created_at: 5.hours.ago)
            Fabricate(:post, topic: source_1_topic, user: user, created_at: 5.hours.ago)
            create_post_timing(source_1_topic.first_post, user, 500)

            source_2_topic = Fabricate(:topic, user: user, created_at: 3.hours.ago)
            Fabricate(:post, topic: source_2_topic, user: user, created_at: 3.hours.ago)
            create_post_timing(source_2_topic.first_post, user, 500)

            dest_topic = Fabricate(:topic, user: user, created_at: 2.hours.ago)
            Fabricate(:post, topic: dest_topic, created_at: 2.hours.ago)
            create_post_timing(dest_topic.first_post, user, 500)

            moved_to =
              source_2_topic.move_posts(
                user,
                [source_2_topic.first_post.id],
                destination_topic_id: dest_topic.id,
                chronological_order: true,
              )

            expect(moved_to).to be_present

            moved_to_too =
              source_1_topic.move_posts(
                user,
                [source_1_topic.first_post.id],
                destination_topic_id: dest_topic.id,
                chronological_order: true,
              )

            expect(moved_to_too).to be_present
          end

          it "handles moving an older second post, then the first post, into a newer destination" do
            source_1_topic = Fabricate(:topic, user: user, created_at: 5.hours.ago)
            Fabricate(:post, topic: source_1_topic, user: user, created_at: 5.hours.ago)
            create_post_timing(source_1_topic.first_post, user, 400)

            source_1_post =
              Fabricate(:post, topic: source_1_topic, user: user, created_at: 4.hours.ago)
            create_post_timing(source_1_post, user, 500)

            dest_topic = dest_topic = Fabricate(:topic, user: user, created_at: 3.hours.ago)
            Fabricate(:post, topic: dest_topic, created_at: 3.hours.ago)
            create_post_timing(dest_topic.first_post, user, 600)

            moved_to =
              source_1_topic.move_posts(
                user,
                [source_1_post.id],
                destination_topic_id: dest_topic.id,
                chronological_order: true,
              )

            expect(moved_to).to be_present

            moved_to_too =
              source_1_topic.move_posts(
                user,
                [source_1_topic.first_post.id],
                destination_topic_id: dest_topic.id,
                chronological_order: true,
              )

            expect(moved_to_too).to be_present
          end

          context "with read state and other stats per user" do
            def create_topic_user(user, topic, opts = {})
              notification_level = opts.delete(:notification_level) || :regular

              Fabricate(
                :topic_user,
                opts.merge(
                  notification_level: TopicUser.notification_levels[notification_level],
                  topic: topic,
                  user: user,
                ),
              )
            end

            fab!(:user1, :user)
            fab!(:user2, :user)
            fab!(:user3, :user)
            fab!(:admin1, :admin)
            fab!(:admin2, :admin)

            it "leaves post numbers unchanged when they were lower then the topic's highest post number" do
              Fabricate(:post, topic: destination_topic)
              Fabricate(:whisper, topic: destination_topic)

              destination_topic.reload
              expect(destination_topic.highest_post_number).to eq(2)
              expect(destination_topic.highest_staff_post_number).to eq(3)

              create_topic_user(user1, topic, last_read_post_number: 3, last_emailed_post_number: 3)
              create_topic_user(
                user1,
                destination_topic,
                last_read_post_number: 1,
                last_emailed_post_number: 1,
              )

              create_topic_user(user2, topic, last_read_post_number: 3, last_emailed_post_number: 3)
              create_topic_user(
                user2,
                destination_topic,
                last_read_post_number: 2,
                last_emailed_post_number: 2,
              )

              create_topic_user(
                admin1,
                topic,
                last_read_post_number: 3,
                last_emailed_post_number: 3,
              )
              create_topic_user(
                admin1,
                destination_topic,
                last_read_post_number: 2,
                last_emailed_post_number: 1,
              )

              create_topic_user(
                admin2,
                topic,
                last_read_post_number: 3,
                last_emailed_post_number: 3,
              )
              create_topic_user(
                admin2,
                destination_topic,
                last_read_post_number: 3,
                last_emailed_post_number: 3,
              )

              moved_to_topic =
                topic.move_posts(
                  user,
                  [p1.id, p2.id],
                  destination_topic_id: destination_topic.id,
                  chronological_order: true,
                )

              expect(TopicUser.find_by(topic: moved_to_topic, user: user1)).to have_attributes(
                last_read_post_number: 1,
                last_emailed_post_number: 1,
              )

              expect(TopicUser.find_by(topic: moved_to_topic, user: user2)).to have_attributes(
                last_read_post_number: 2,
                last_emailed_post_number: 2,
              )

              expect(TopicUser.find_by(topic: moved_to_topic, user: admin1)).to have_attributes(
                last_read_post_number: 2,
                last_emailed_post_number: 1,
              )

              expect(TopicUser.find_by(topic: moved_to_topic, user: admin2)).to have_attributes(
                last_read_post_number: 3,
                last_emailed_post_number: 3,
              )
            end

            it "correctly updates existing topic_user records" do
              destination_topic.update!(created_at: 1.day.ago)

              original_topic_user1 =
                create_topic_user(
                  user1,
                  topic,
                  last_read_post_number: 5,
                  first_visited_at: 5.hours.ago,
                  last_visited_at: 30.minutes.ago,
                  notification_level: :tracking,
                ).reload
              destination_topic_user1 =
                create_topic_user(
                  user1,
                  destination_topic,
                  last_read_post_number: 5,
                  first_visited_at: 7.hours.ago,
                  last_visited_at: 2.hours.ago,
                  notification_level: :watching,
                ).reload

              original_topic_user2 =
                create_topic_user(
                  user2,
                  topic,
                  last_read_post_number: 5,
                  first_visited_at: 3.hours.ago,
                  last_visited_at: 1.hour.ago,
                  notification_level: :watching,
                ).reload
              destination_topic_user2 =
                create_topic_user(
                  user2,
                  destination_topic,
                  last_read_post_number: 5,
                  first_visited_at: 2.hours.ago,
                  last_visited_at: 1.hour.ago,
                  notification_level: :tracking,
                ).reload

              new_topic =
                topic.move_posts(
                  user,
                  [p1.id, p2.id],
                  destination_topic_id: destination_topic.id,
                  chronological_order: true,
                )

              expect(TopicUser.find_by(topic: new_topic, user: user)).to have_attributes(
                notification_level: TopicUser.notification_levels[:tracking],
                posted: true,
              )

              expect(TopicUser.find_by(topic: new_topic, user: user1)).to have_attributes(
                first_visited_at: destination_topic_user1.first_visited_at,
                last_visited_at: original_topic_user1.last_visited_at,
                notification_level: destination_topic_user1.notification_level,
                posted: false,
              )

              expect(TopicUser.find_by(topic: new_topic, user: user2)).to have_attributes(
                first_visited_at: original_topic_user2.first_visited_at,
                last_visited_at: destination_topic_user2.last_visited_at,
                notification_level: destination_topic_user2.notification_level,
                posted: false,
              )
            end
          end
        end

        it "skips validations when moving posts" do
          p1.update_attribute(:raw, "foo")
          p2.update_attribute(:raw, "bar")

          new_topic = topic.move_posts(user, [p1.id, p2.id], title: "new testing topic name")

          expect(new_topic).to be_present
          expect(new_topic.posts.by_post_number.first.raw).to eq(p1.raw)
          expect(new_topic.posts.by_post_number.last.raw).to eq(p2.raw)
          expect(new_topic.posts_count).to eq(2)
        end

        it "corrects reply_counts within original topic" do
          expect do
            topic.move_posts(user, [p4.id], title: "new testing topic name 1")
          end.to change { PostReply.count }.by(-1)
          expect(p1.reload.reply_count).to eq(2)
          expect(p2.reload.reply_count).to eq(0)

          expect do
            topic.move_posts(user, [p2.id, p3.id], title: "new testing topic name 2")
          end.to change { PostReply.count }.by(-2)
          expect(p1.reload.reply_count).to eq(0)
        end
      end
    end

    context "with a category group moderator moving chronologically" do
      fab!(:category_moderator) { Fabricate(:user, refresh_auto_groups: true) }
      fab!(:group_user) { Fabricate(:group_user, user: category_moderator) }
      fab!(:moderated_category, :category)
      fab!(:source_topic) { Fabricate(:topic, category: moderated_category) }
      fab!(:source_first_post) { Fabricate(:post, topic: source_topic, created_at: 3.hours.ago) }
      fab!(:source_reply) do
        Fabricate(
          :post,
          topic: source_topic,
          post_number: 2,
          created_at: 2.hours.ago,
          raw: "Attacker controlled content",
        )
      end

      before do
        SiteSetting.enable_category_group_moderation = true
        Fabricate(:category_moderation_group, category: moderated_category, group: group_user.group)
      end

      it "rejects moving posts before the posts of a topic the user cannot moderate" do
        destination_topic = Fabricate(:topic)
        destination_owner_id = destination_topic.user_id
        destination_first_post = Fabricate(:post, topic: destination_topic, created_at: 1.hour.ago)

        expect {
          source_topic.move_posts(
            category_moderator,
            [source_reply.id],
            destination_topic_id: destination_topic.id,
            chronological_order: true,
          )
        }.to raise_error(Discourse::InvalidAccess)

        expect(source_reply.reload.topic_id).to eq(source_topic.id)
        expect(destination_topic.reload.ordered_posts.first).to eq(destination_first_post)
        expect(destination_topic.user_id).to eq(destination_owner_id)
      end
    end

    context "with messages" do
      fab!(:user)
      fab!(:another_user, :user)
      fab!(:regular_user, :trust_level_4)
      fab!(:personal_message) { Fabricate(:private_message_topic, user: evil_trout) }
      fab!(:p1) { Fabricate(:post, topic: personal_message, user: user, created_at: 4.hours.ago) }
      fab!(:p2) do
        Fabricate(
          :post,
          topic: personal_message,
          reply_to_post_number: p1.post_number,
          user: another_user,
          created_at: 3.hours.ago,
        )
      end
      fab!(:p3) do
        Fabricate(
          :post,
          topic: personal_message,
          reply_to_post_number: p1.post_number,
          user: user,
          created_at: 2.hours.ago,
        )
      end
      fab!(:p4) do
        Fabricate(
          :post,
          topic: personal_message,
          reply_to_post_number: p2.post_number,
          user: user,
          created_at: 1.hour.ago,
        )
      end
      fab!(:p5) do
        Fabricate(:post, topic: personal_message, user: evil_trout, created_at: 30.minutes.ago)
      end
      let(:another_personal_message) do
        Fabricate(
          :private_message_topic,
          user: user,
          topic_allowed_users: [Fabricate.build(:topic_allowed_user, user: admin)],
        )
      end
      let!(:p6) { Fabricate(:post, topic: another_personal_message, user: evil_trout) }

      before do
        SiteSetting.tagging_enabled = true
        Jobs.run_immediately!
        p1.replies << p3
        p2.replies << p4
        UserActionManager.enable
        @like = PostActionCreator.like(another_user, p4)
      end

      context "when moving to new message" do
        it "adds post users as topic allowed users" do
          TopicUser.change(
            user,
            personal_message,
            notification_level: TopicUser.notification_levels[:muted],
          )
          TopicUser.change(
            another_user,
            personal_message,
            notification_level: TopicUser.notification_levels[:tracking],
          )

          personal_message.move_posts(
            admin,
            [p2.id, p3.id, p4.id, p5.id],
            title: "new testing message name",
            tags: %w[tag1 tag2],
            archetype: "private_message",
          )

          p2.reload
          destination_topic = p2.topic
          expect(destination_topic.archetype).to eq(Archetype.private_message)
          expect(destination_topic.topic_allowed_users.where(user_id: user.id).count).to eq(1)
          expect(destination_topic.topic_allowed_users.where(user_id: another_user.id).count).to eq(
            1,
          )
          expect(destination_topic.topic_allowed_users.where(user_id: evil_trout.id).count).to eq(1)
          expect(destination_topic.tags.pluck(:name)).to eq([])
          expect(
            TopicUser.exists?(
              user_id: another_user,
              topic_id: destination_topic.id,
              notification_level: TopicUser.notification_levels[:tracking],
              notifications_reason_id: TopicUser.notification_reasons[:created_topic],
            ),
          ).to eq(true)
          expect(
            TopicUser.exists?(
              user_id: user,
              topic_id: destination_topic.id,
              notification_level: TopicUser.notification_levels[:muted],
              notifications_reason_id: TopicUser.notification_reasons[:created_post],
            ),
          ).to eq(true)
        end

        it "can add tags to new message when staff group is included in pm_tags_allowed_for_groups" do
          SiteSetting.pm_tags_allowed_for_groups = "1|2|3"
          SiteSetting.tag_topic_allowed_groups = "1|2|3"
          personal_message.move_posts(
            admin,
            [p2.id, p5.id],
            title: "new testing message name",
            tags: %w[tag1 tag2],
            archetype: "private_message",
          )

          p2.reload
          expect(p2.topic.tags.pluck(:name)).to contain_exactly("tag1", "tag2")
        end

        it "correctly handles notifications" do
          old_message = p2.topic
          old_message_id = p2.topic_id

          personal_message.move_posts(
            admin,
            [p2.id, p4.id],
            title: "new testing message name",
            archetype: "private_message",
          )

          p2.reload
          expect(p2.topic_id).not_to eq(old_message_id)
          expect(p2.reply_to_post_number).to eq(nil)
          expect(p2.reply_to_user_id).to eq(nil)

          notification =
            p2.user.notifications.where(notification_type: Notification.types[:moved_post]).first

          expect(notification.topic_id).to eq(p2.topic_id)
          expect(notification.topic_id).not_to eq(old_message_id)
          expect(notification.post_number).to eq(1)

          # no message for person who made the move
          expect(
            admin.notifications.where(notification_type: Notification.types[:moved_post]).length,
          ).to eq(0)

          old_message.reload
          move_message = old_message.posts.find_by(post_number: 2)
          expect(move_message.post_type).to eq(Post.types[:whisper])
          expect(move_message.raw).to include("2 posts were split")
        end
      end

      context "when moving to existing message" do
        it "adds post users as topic allowed users" do
          personal_message.move_posts(
            admin,
            [p2.id, p5.id],
            destination_topic_id: another_personal_message.id,
            archetype: "private_message",
          )

          p2.reload
          expect(p2.topic_id).to eq(another_personal_message.id)

          another_personal_message.reload
          expect(
            another_personal_message.topic_allowed_users.where(user_id: another_user.id).count,
          ).to eq(1)
          expect(
            another_personal_message.topic_allowed_users.where(user_id: evil_trout.id).count,
          ).to eq(1)
        end

        it "can add additional participants" do
          personal_message.move_posts(
            admin,
            [p2.id, p5.id],
            destination_topic_id: another_personal_message.id,
            participants: [regular_user.username],
            archetype: "private_message",
          )

          another_personal_message.reload
          expect(
            another_personal_message.topic_allowed_users.where(user_id: another_user.id).count,
          ).to eq(1)
          expect(
            another_personal_message.topic_allowed_users.where(user_id: evil_trout.id).count,
          ).to eq(1)
          expect(
            another_personal_message.topic_allowed_users.where(user_id: regular_user.id).count,
          ).to eq(1)
        end

        it "does not allow moving regular topic posts in personal message" do
          topic = Fabricate(:topic, created_at: 4.hours.ago)

          expect {
            personal_message.move_posts(admin, [p2.id, p5.id], destination_topic_id: topic.id)
          }.to raise_error(Discourse::InvalidParameters)
        end

        it "moving all posts will close the message" do
          moved_to =
            personal_message.move_posts(
              admin,
              [p1.id, p2.id, p3.id, p4.id, p5.id],
              destination_topic_id: another_personal_message.id,
              archetype: "private_message",
            )
          expect(moved_to).to be_present

          personal_message.reload
          expect(personal_message.closed).to eq(true)
          expect(moved_to.posts_count).to eq(6)
        end

        it "uses the correct small action post" do
          moved_to =
            personal_message.move_posts(
              admin,
              [p2.id],
              destination_topic_id: another_personal_message.id,
              archetype: "private_message",
            )
          post = Post.find_by(topic_id: personal_message.id, post_type: Post.types[:whisper])

          expected_text =
            I18n.t(
              "move_posts.existing_message_moderator_post",
              count: 1,
              topic_link: "[#{moved_to.title}](#{p2.reload.url})",
              locale: :en,
            )

          expect(post.raw).to eq(expected_text)
        end
      end

      context "when moving chronologically to existing message" do
        it "adds post users as topic allowed users" do
          personal_message.move_posts(
            admin,
            [p2.id, p5.id],
            destination_topic_id: another_personal_message.id,
            archetype: "private_message",
            chronological_order: true,
          )

          p2.reload
          expect(p2.topic_id).to eq(another_personal_message.id)

          another_personal_message.reload
          expect(
            another_personal_message.topic_allowed_users.where(user_id: another_user.id).count,
          ).to eq(1)
          expect(
            another_personal_message.topic_allowed_users.where(user_id: evil_trout.id).count,
          ).to eq(1)
        end

        it "can add additional participants" do
          personal_message.move_posts(
            admin,
            [p2.id, p5.id],
            destination_topic_id: another_personal_message.id,
            participants: [regular_user.username],
            archetype: "private_message",
            chronological_order: true,
          )

          another_personal_message.reload
          expect(
            another_personal_message.topic_allowed_users.where(user_id: another_user.id).count,
          ).to eq(1)
          expect(
            another_personal_message.topic_allowed_users.where(user_id: evil_trout.id).count,
          ).to eq(1)
          expect(
            another_personal_message.topic_allowed_users.where(user_id: regular_user.id).count,
          ).to eq(1)
        end

        it "does not allow moving regular topic posts in personal message" do
          topic = Fabricate(:topic, created_at: 4.hours.ago)

          expect {
            personal_message.move_posts(
              admin,
              [p2.id, p5.id],
              destination_topic_id: topic.id,
              chronological_order: true,
            )
          }.to raise_error(Discourse::InvalidParameters)
        end

        it "moving all posts will close the message" do
          moved_to =
            personal_message.move_posts(
              admin,
              [p1.id, p2.id, p3.id, p4.id, p5.id],
              destination_topic_id: another_personal_message.id,
              archetype: "private_message",
              chronological_order: true,
            )
          expect(moved_to).to be_present

          personal_message.reload
          expect(personal_message.closed).to eq(true)
          expect(moved_to.posts_count).to eq(6)
        end

        it "uses the correct small action post" do
          moved_to =
            personal_message.move_posts(
              admin,
              [p2.id],
              destination_topic_id: another_personal_message.id,
              archetype: "private_message",
              chronological_order: true,
            )
          post = Post.find_by(topic_id: personal_message.id, post_type: Post.types[:whisper])

          expected_text =
            I18n.t(
              "move_posts.existing_message_moderator_post",
              count: 1,
              topic_link: "[#{moved_to.title}](#{moved_to.relative_url})",
              locale: :en,
            )

          expect(post.raw).to eq(expected_text)
        end
      end
    end

    context "with banner topic" do
      fab!(:regular_user, :trust_level_4)
      fab!(:topic)
      fab!(:personal_message) { Fabricate(:private_message_topic, user: regular_user) }
      fab!(:banner_topic) { Fabricate(:banner_topic, user: evil_trout) }
      fab!(:p1) { Fabricate(:post, topic: banner_topic, user: evil_trout) }
      fab!(:p2) do
        Fabricate(
          :post,
          topic: banner_topic,
          reply_to_post_number: p1.post_number,
          user: regular_user,
        )
      end

      context "when moving to existing topic" do
        it "allows moving banner topic posts in regular topic" do
          banner_topic.move_posts(admin, [p2.id], destination_topic_id: topic.id)
          expect(p2.reload.topic_id).to eq(topic.id)
        end

        it "does not allow moving banner topic posts in personal message" do
          expect {
            banner_topic.move_posts(admin, [p2.id], destination_topic_id: personal_message.id)
          }.to raise_error(Discourse::InvalidParameters)
        end
      end
    end

    context "with event trigger" do
      fab!(:topic_1, :topic)
      fab!(:topic_2, :topic)
      fab!(:post_1) { Fabricate(:post, topic: topic_1) }
      fab!(:post_2) { Fabricate(:post, topic: topic_1) }

      it "receives 2 post moved event triggers for the first post" do
        post_mover = PostMover.new(topic_1, Discourse.system_user, [post_1.id])
        events = DiscourseEvent.track_events { post_mover.to_topic(topic_2.id) }
        filtered_events =
          events.filter { |e| %i[first_post_moved post_moved].include? e[:event_name] }

        expect(filtered_events.size).to eq(2)
      end

      it "uses first_post_moved trigger for first post" do
        post_mover = PostMover.new(topic_1, Discourse.system_user, [post_1.id])
        events = DiscourseEvent.track_events(:first_post_moved) { post_mover.to_topic(topic_2.id) }
        expect(events.size).to eq(1)

        new_post = Post.find_by(topic_id: topic_2.id, post_number: 1)

        event = events.first
        expect(event[:event_name]).to eq(:first_post_moved)
        expect(event[:params][0]).to eq(new_post)
        expect(event[:params][1]).to eq(post_1)
      end

      it "uses post_moved trigger for other posts" do
        post_mover = PostMover.new(topic_1, Discourse.system_user, [post_2.id])
        events = DiscourseEvent.track_events(:post_moved) { post_mover.to_topic(topic_2.id) }
        expect(events.size).to eq(1)

        event = events.first
        expect(event[:event_name]).to eq(:post_moved)
        expect(event[:params][0]).to eq(post_2)
        expect(event[:params][1]).to eq(topic_1.id)
        expect(event[:params][2]).to eq(post_2)
      end

      context "with 'freeze_original' option" do
        it "passes the new post as the first argument and old post as third argument" do
          post_mover =
            PostMover.new(
              topic_1,
              Discourse.system_user,
              [post_2.id],
              options: {
                freeze_original: true,
              },
            )
          events = DiscourseEvent.track_events(:post_moved) { post_mover.to_topic(topic_2.id) }
          expect(events.size).to eq(1)

          moved_post = MovedPost.includes(:new_post).find_by(old_post: post_2)

          event = events.first
          expect(event[:event_name]).to eq(:post_moved)
          expect(event[:params][0]).to eq(moved_post.new_post)
          expect(event[:params][1]).to eq(topic_1.id)
          expect(event[:params][2]).to eq(post_2)
        end
      end
    end

    context "with modifier" do
      fab!(:topic_1, :topic)
      fab!(:topic_2, :topic)
      fab!(:post_1) { Fabricate(:post, topic: topic_1) }
      fab!(:user, :trust_level_4)

      before { SiteSetting.delete_merged_stub_topics_after_days = 0 }

      let(:modifier_block) do
        Proc.new do |is_currently_allowed_to_delete, topic, who_is_merging|
          expect(is_currently_allowed_to_delete).to eq(false)
          expect(topic).to eq(topic_1)
          user.id == who_is_merging.id
        end
      end

      it "lets user merge topics immediately" do
        plugin_instance = Plugin::Instance.new
        plugin_instance.register_modifier(:is_allowed_to_delete_after_merge, &modifier_block)
        topic_1.move_posts(user, topic_1.posts.map(&:id), destination_topic_id: topic_2.id)

        expect(topic_1.deleted_at).not_to be_nil
        expect(topic_2.posts.count).to eq(1)
      ensure
        DiscoursePluginRegistry.unregister_modifier(
          plugin_instance,
          :is_allowed_to_delete_after_merge,
          &modifier_block
        )
      end

      it "allows specific user to merge topics" do
        special_user = Fabricate(:trust_level_4)
        plugin_instance = Plugin::Instance.new

        plugin_instance.register_modifier(:is_allowed_to_delete_after_merge, &modifier_block)
        topic_1.move_posts(special_user, topic_1.posts.map(&:id), destination_topic_id: topic_2.id)

        expect(topic_1.deleted_at).to be_nil
        topic_1.move_posts(user, topic_1.posts.map(&:id), destination_topic_id: topic_2.id)
        expect(topic_1.deleted_at).not_to be_nil
      ensure
        DiscoursePluginRegistry.unregister_modifier(
          plugin_instance,
          :is_allowed_to_delete_after_merge,
          &modifier_block
        )
      end

      it "works fine without modifier" do
        topic_1.move_posts(user, topic_1.posts.map(&:id), destination_topic_id: topic_2.id)

        expect(topic_1.deleted_at).to be_nil

        topic_1.move_posts(admin, topic_1.posts.map(&:id), destination_topic_id: topic_2.id)

        expect(topic_1.deleted_at).not_to be_nil
      end
    end

    context "with freeze_original option" do
      fab!(:admin)
      fab!(:original_topic, :topic)
      fab!(:destination_topic, :topic)
      fab!(:op) { Fabricate(:post, topic: original_topic, raw: "op of original topic") }
      fab!(:op_of_destination) do
        Fabricate(:post, topic: destination_topic, raw: "op of destination topic")
      end
      fab!(:first_post) { Fabricate(:post, topic: original_topic, raw: "first_post") }
      fab!(:second_post) { Fabricate(:post, topic: original_topic, raw: "second_post") }
      fab!(:third_post) { Fabricate(:post, topic: original_topic, raw: "third_post") }

      it "keeps a post when moving it to a new topic" do
        new_topic =
          PostMover.new(
            original_topic,
            Discourse.system_user,
            [first_post.id],
            options: {
              freeze_original: true,
            },
          ).to_new_topic("Hi I'm a new topic, with a copy of the old posts")
        expect(new_topic.posts.map(&:raw)).to include(first_post.raw)
        expect(original_topic.posts.map(&:raw)).to include(first_post.raw)
      end

      it "keeps a post when moving to an existing topic" do
        PostMover.new(
          original_topic,
          Discourse.system_user,
          [first_post.id],
          options: {
            freeze_original: true,
          },
        ).to_topic(destination_topic.id)
        expect(destination_topic.posts.map(&:raw)).to include(first_post.raw)
        expect(original_topic.posts.map(&:raw)).to include(first_post.raw)
      end

      it "creates a MovedPost record when moving to an existing topic" do
        PostMover.new(
          original_topic,
          Discourse.system_user,
          [first_post.id],
          options: {
            freeze_original: true,
          },
        ).to_topic(destination_topic.id)
        expect(
          MovedPost.exists?(
            old_topic_id: original_topic.id,
            old_topic_title: original_topic.title,
            old_post_id: first_post.id,
            post_user_id: first_post.user_id,
            user_id: Discourse.system_user.id,
            new_topic_id: destination_topic.id,
          ),
        ).to eq(true)
      end

      it "creates the moderator message in the correct position for partial move" do
        PostMover.new(
          original_topic,
          Discourse.system_user,
          [first_post.id, second_post.id],
          options: {
            freeze_original: true,
          },
        ).to_topic(destination_topic.id)

        # Moderator post is right after the second_post since it was the last post moved
        expect(
          original_topic.ordered_posts.find_by(
            post_number: second_post.post_number + 1,
            post_type: Post.types[:small_action],
            action_code: "split_topic",
          ),
        ).to be_present
      end

      it "creates the moderator message in the correct position for full move" do
        small_action = Fabricate(:small_action, topic: original_topic)
        PostMover.new(
          original_topic,
          Discourse.system_user,
          [op.id, first_post.id, second_post.id, third_post.id],
          options: {
            freeze_original: true,
          },
        ).to_topic(destination_topic.id)

        expect(
          original_topic.ordered_posts.find_by(
            post_number: small_action.post_number + 1,
            post_type: Post.types[:small_action],
            action_code: "split_topic",
          ),
        ).to be_present
      end

      it "does not collide with a soft-deleted post at the tail of the source on full move" do
        # The unique index on (topic_id, post_number) is not partial, so a
        # soft-deleted post still occupies its slot. Regression for
        # `PG::UniqueViolation` when computing the split_topic post number.
        deleted_tail = Fabricate(:post, topic: original_topic)
        deleted_tail.trash!

        expect {
          PostMover.new(
            original_topic,
            Discourse.system_user,
            [op.id, first_post.id, second_post.id, third_post.id],
            options: {
              freeze_original: true,
            },
          ).to_topic(destination_topic.id)
        }.not_to raise_error

        expect(
          original_topic.ordered_posts.where(
            post_type: Post.types[:small_action],
            action_code: "split_topic",
          ),
        ).to be_present
      end

      it "does not collide with a soft-deleted post above the shift range on partial move" do
        deleted_between = Fabricate(:post, topic: original_topic)
        original_deleted_post_number = deleted_between.post_number
        deleted_between.trash!
        tail_post = Fabricate(:post, topic: original_topic)
        original_tail_post_number = tail_post.post_number

        expect {
          PostMover.new(
            original_topic,
            Discourse.system_user,
            [first_post.id, second_post.id],
            options: {
              freeze_original: true,
            },
          ).to_topic(destination_topic.id)
        }.not_to raise_error

        # The soft-deleted post should have been shifted along with the visible
        # ones so the slot for the split_topic post is free.
        expect(Post.with_deleted.find(deleted_between.id).post_number).to eq(
          original_deleted_post_number + 1,
        )
        expect(tail_post.reload.post_number).to eq(original_tail_post_number + 1)
      end

      context "with `post_mover_create_moderator_post` modifier" do
        fab!(:topic_1, :topic)
        fab!(:topic_2, :topic)
        fab!(:post_1) { Fabricate(:post, topic: topic_1) }
        fab!(:user)

        before { SiteSetting.delete_merged_stub_topics_after_days = 0 }

        let(:modifier_block) { Proc.new { |continue, _| false } }

        it "does not create small action post when modifier returns false" do
          plugin_instance = Plugin::Instance.new
          plugin_instance.register_modifier(:post_mover_create_moderator_post, &modifier_block)

          expect {
            PostMover.new(
              original_topic,
              Discourse.system_user,
              [first_post.id, second_post.id],
              options: {
                freeze_original: true,
              },
            ).to_topic(destination_topic.id)
          }.not_to change {
            original_topic
              .posts
              .where(post_type: Post.types[:small_action], action_code: "split_topic")
              .count
          }
        ensure
          DiscoursePluginRegistry.unregister_modifier(
            plugin_instance,
            :post_mover_create_moderator_post,
            &modifier_block
          )
        end
      end

      it "keeps posts when moving all posts to a new topic" do
        all_posts_from_original_topic = original_topic.ordered_posts.map(&:raw)

        create_post_timing(op, Discourse.system_user, 100)
        create_post_timing(first_post, Discourse.system_user, 200)
        create_post_timing(second_post, Discourse.system_user, 300)
        create_post_timing(third_post, Discourse.system_user, 400)

        expect(
          PostTiming.where(topic_id: original_topic.id, user_id: Discourse.system_user.id).pluck(
            :post_number,
            :msecs,
          ),
        ).to contain_exactly([1, 100], [2, 200], [3, 300], [4, 400])

        new_topic =
          PostMover.new(
            original_topic,
            Discourse.system_user,
            original_topic.posts.map(&:id),
            options: {
              freeze_original: true,
            },
          ).to_new_topic("Hi I'm a new topic, with a copy of the old posts")

        expect(original_topic.deleted_at).to be_nil
        expect(original_topic.closed?).to eq(true)

        expect(original_topic.posts.map(&:raw)).to include(*all_posts_from_original_topic)
        expect(new_topic.posts.map(&:raw)).to include(*all_posts_from_original_topic)

        expect(
          PostTiming.where(topic_id: original_topic.id, user_id: Discourse.system_user.id).pluck(
            :post_number,
            :msecs,
          ),
        ).to include([1, 100], [2, 200], [3, 300], [4, 400])

        expect(
          PostTiming.where(topic_id: new_topic.id, user_id: Discourse.system_user.id).pluck(
            :post_number,
            :msecs,
          ),
        ).to contain_exactly([1, 100], [2, 200], [3, 300], [4, 400])
      end

      it "does not get deleted when moved all posts to topic" do
        SiteSetting.delete_merged_stub_topics_after_days = 0
        all_posts_from_original_topic = original_topic.posts.map(&:raw)

        create_post_timing(op, Discourse.system_user, 100)
        create_post_timing(first_post, Discourse.system_user, 200)
        create_post_timing(second_post, Discourse.system_user, 300)
        create_post_timing(third_post, Discourse.system_user, 400)
        create_post_timing(op_of_destination, Discourse.system_user, 1000)

        expect(
          PostTiming.where(topic_id: original_topic.id, user_id: Discourse.system_user.id).pluck(
            :post_number,
            :msecs,
          ),
        ).to contain_exactly([1, 100], [2, 200], [3, 300], [4, 400])

        expect(
          PostTiming.where(topic_id: destination_topic.id, user_id: Discourse.system_user.id).pluck(
            :post_number,
            :msecs,
          ),
        ).to contain_exactly([1, 1000])

        PostMover.new(
          original_topic,
          Discourse.system_user,
          original_topic.posts.map(&:id),
          options: {
            freeze_original: true,
          },
        ).to_topic(destination_topic.id)

        expect(original_topic.deleted_at).to be_nil
        expect(original_topic.closed?).to eq(true)

        expect(original_topic.posts.map(&:raw)).to include(*all_posts_from_original_topic)
        expect(destination_topic.posts.map(&:raw)).to include(*all_posts_from_original_topic)

        expect(
          PostTiming.where(topic_id: original_topic.id, user_id: Discourse.system_user.id).pluck(
            :post_number,
            :msecs,
          ),
        ).to include([1, 100], [2, 200], [3, 300], [4, 400])

        expect(
          PostTiming.where(topic_id: destination_topic.id, user_id: Discourse.system_user.id).pluck(
            :post_number,
            :msecs,
          ),
        ).to contain_exactly([1, 1000], [2, 100], [3, 200], [4, 300], [5, 400])
      end

      it "keeps all posts when moving to a new PM" do
        moving_posts = [first_post, second_post]
        pm =
          PostMover.new(
            original_topic,
            Discourse.system_user,
            moving_posts.map(&:id),
            move_to_pm: true,
            options: {
              freeze_original: true,
            },
          ).to_new_topic("Hi I'm a new PM, with a copy of the old posts")

        expect(original_topic.posts.map(&:raw)).to include(*moving_posts.map(&:raw))
        expect(pm.posts.map(&:raw)).to include(*moving_posts.map(&:raw))
      end

      it "adds the acting user to the new PM" do
        moving_posts = [first_post, second_post]
        pm =
          PostMover.new(
            original_topic,
            admin,
            moving_posts.map(&:id),
            move_to_pm: true,
            options: {
              freeze_original: true,
            },
          ).to_new_topic("Hi I'm a new PM, with a copy of the old posts")

        expect(pm.topic_allowed_users.pluck(:user_id)).to include(admin.id)
      end

      it "keep all posts when moving to an existing PM" do
        pm = Fabricate(:private_message_topic)
        pm_with_posts = Fabricate(:private_message_topic)
        moving_posts = [
          Fabricate(:post, topic: pm_with_posts),
          Fabricate(:post, topic: pm_with_posts),
        ]

        PostMover.new(
          pm_with_posts,
          Discourse.system_user,
          moving_posts.map(&:id),
          move_to_pm: true,
          options: {
            freeze_original: true,
          },
        ).to_topic(pm.id)

        expect(pm_with_posts.posts.map(&:raw)).to include(*moving_posts.map(&:raw))
        expect(pm.posts.map(&:raw)).to include(*moving_posts.map(&:raw))
      end

      describe "moved_post notifications" do
        before { Jobs.run_immediately! }

        describe "moving post other than first post" do
          it "Generates notification pointing to destination topic" do
            PostMover.new(
              original_topic,
              Discourse.system_user,
              [first_post.id],
              options: {
                freeze_original: true,
              },
            ).to_topic(destination_topic.id)

            notification =
              Notification.find_by(
                post_number: destination_topic.posts.find_by(raw: "first_post").post_number,
                topic_id: destination_topic.id,
                notification_type: Notification.types[:moved_post],
              )
            expect(notification).to be_present
          end
        end

        describe "moving first post" do
          it "Generates notification pointing to destination topic" do
            PostMover.new(
              original_topic,
              Discourse.system_user,
              [op.id],
              options: {
                freeze_original: true,
              },
            ).to_topic(destination_topic.id)

            notification =
              Notification.find_by(
                post_number: destination_topic.posts.find_by(raw: op.raw).post_number,
                topic_id: destination_topic.id,
                notification_type: Notification.types[:moved_post],
              )
            expect(notification).to be_present
          end
        end
      end

      context "with rate limit" do
        before do
          RateLimiter.enable
          Fabricate.times(20, :post, topic: original_topic)
        end

        it "does not rate limit when moving to a new topic" do
          PostMover.new(
            original_topic,
            Discourse.system_user,
            original_topic.posts.map(&:id),
            options: {
              freeze_original: true,
            },
          ).to_new_topic("Hi I'm a new topic, with a copy of the old posts")
        rescue RateLimiter::LimitExceeded
          fail "Rate limit exceeded"
        end

        it "does not rate limit when moving to an existing topic" do
          PostMover.new(
            original_topic,
            Discourse.system_user,
            original_topic.posts.map(&:id),
            options: {
              freeze_original: true,
            },
          ).to_topic(destination_topic.id)
        rescue RateLimiter::LimitExceeded
          fail "Rate limit exceeded"
        end

        it "does not rate limit when moving to a new PM" do
          PostMover.new(
            original_topic,
            Discourse.system_user,
            original_topic.posts.map(&:id),
            move_to_pm: true,
            options: {
              freeze_original: true,
            },
          ).to_new_topic("Hi I'm a new PM, with a copy of the old posts")
        rescue RateLimiter::LimitExceeded
          fail "Rate limit exceeded"
        end

        it "does not rate limit when moving to an existing PM" do
          PostMover.new(
            original_topic,
            Discourse.system_user,
            original_topic.posts.map(&:id),
            move_to_pm: true,
            options: {
              freeze_original: true,
            },
          ).to_topic(destination_topic.id)
        rescue RateLimiter::LimitExceeded
          fail "Rate limit exceeded"
        end
      end
    end

    describe "#enqueue_jobs" do
      fab!(:admin)
      fab!(:original_topic, :topic)
      fab!(:post_1) { Fabricate(:post, topic: original_topic) }
      fab!(:post_2) { Fabricate(:post, topic: original_topic) }
      fab!(:destination_topic, :topic)

      it "calls enqueue jobs for PostCreator when @post_creator is present" do
        post_mover = PostMover.new(original_topic, admin, [post_1, post_2].map(&:id))

        PostCreator.any_instance.expects(:enqueue_jobs).once

        post_mover.instance_variable_set(:@post_creator, PostCreator.new(admin, {}))
        post_mover.send(:enqueue_jobs, destination_topic)
      end

      context "with post_mover_enqueue_post_creator_jobs modifier" do
        let(:modifier_block) { Proc.new { |_| false } }

        it "skips enqueuing jobs when the modifier returns false" do
          plugin_instance = Plugin::Instance.new
          plugin_instance.register_modifier(:post_mover_enqueue_post_creator_jobs, &modifier_block)

          post_mover = PostMover.new(original_topic, admin, [post_1, post_2].map(&:id))

          PostCreator.any_instance.expects(:enqueue_jobs).never

          post_mover.instance_variable_set(:@post_creator, PostCreator.new(admin, {}))
          post_mover.send(:enqueue_jobs, destination_topic)
        ensure
          DiscoursePluginRegistry.unregister_modifier(
            plugin_instance,
            :post_mover_enqueue_post_creator_jobs,
            &modifier_block
          )
        end
      end
    end

    context "with reviewables" do
      fab!(:original_category, :category)
      fab!(:original_topic) { Fabricate(:topic, category: original_category) }
      fab!(:target_post) { Fabricate(:post, topic: original_topic) }

      fab!(:private_category) { Fabricate(:private_category, group: Fabricate(:group)) }
      fab!(:private_topic) { Fabricate(:topic, category: private_category) }

      fab!(:reviewable) do
        Fabricate(
          :reviewable_flagged_post,
          target: target_post,
          target_created_by: target_post.user,
          topic: original_topic,
          category: original_category,
        )
      end

      it "updates reviewable category_id and topic_id when moving posts to another topic" do
        expect(reviewable.category_id).to eq(original_category.id)
        expect(reviewable.topic_id).to eq(original_topic.id)

        PostMover.new(original_topic, admin, [target_post.id]).to_topic(private_topic.id)

        reviewable.reload
        expect(reviewable.category_id).to eq(private_category.id)
        expect(reviewable.topic_id).to eq(private_topic.id)
      end

      it "updates multiple reviewables when moving multiple flagged posts" do
        target_post_2 = Fabricate(:post, topic: original_topic)
        reviewable_2 =
          Fabricate(
            :reviewable_flagged_post,
            target: target_post_2,
            target_created_by: target_post_2.user,
            topic: original_topic,
            category: original_category,
          )

        PostMover.new(original_topic, admin, [target_post.id, target_post_2.id]).to_topic(
          private_topic.id,
        )

        reviewable.reload
        reviewable_2.reload

        expect(reviewable.category_id).to eq(private_category.id)
        expect(reviewable.topic_id).to eq(private_topic.id)
        expect(reviewable_2.category_id).to eq(private_category.id)
        expect(reviewable_2.topic_id).to eq(private_topic.id)
      end
    end

    def create_post_timing(post, user, msecs)
      PostTiming.create!(
        topic_id: post.topic_id,
        user_id: user.id,
        post_number: post.post_number,
        msecs: msecs,
      )
    end
  end
end
