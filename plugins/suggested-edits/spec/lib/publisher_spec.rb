# frozen_string_literal: true

RSpec.describe DiscourseSuggestedEdits::Publisher do
  fab!(:category)
  fab!(:tag)
  fab!(:review_group, :group)
  fab!(:post_author, :user)
  fab!(:topic) { Fabricate(:topic, category: category, tags: [tag], user: post_author) }
  fab!(:post) { Fabricate(:post, topic: topic, post_number: 1, user: post_author) }

  before do
    SiteSetting.suggested_edits_enabled = true
    SiteSetting.suggested_edits_review_groups = review_group.id.to_s
  end

  describe ".publish_post_update" do
    let(:resolved_suggestions) { {} }
    let(:channel) { "/suggested-edits/topic/#{topic.id}" }

    def messages
      @messages ||=
        MessageBus.track_publish(channel) do
          described_class.publish_post_update(
            post: post,
            resolved_suggestions: resolved_suggestions,
          )
        end
    end

    def review_message
      messages.find { it.data[:type] == "suggested_edits_changed" }
    end

    def resolved_message
      messages.find { it.data[:type] == "suggested_edit_resolved" }
    end

    context "with a public topic" do
      fab!(:suggester, :user)
      let(:resolved_suggestions) { { 7 => suggester.id } }

      it "tells reviewers and the post author, and only the suggester what was resolved" do
        expect(review_message.user_ids).to eq([post_author.id])
        expect(review_message.group_ids).to contain_exactly(
          review_group.id,
          Group::AUTO_GROUPS[:admins],
        )
        expect(resolved_message.data[:suggestion_id]).to eq(7)
        expect(resolved_message.user_ids).to eq([suggester.id])
        expect(resolved_message.group_ids).to be_nil
      end
    end

    context "with a private message" do
      fab!(:pm_reviewer) { Fabricate(:user, groups: [review_group]) }
      fab!(:outsider_reviewer) { Fabricate(:user, groups: [review_group]) }
      fab!(:topic) { Fabricate(:private_message_topic, user: post_author) }
      fab!(:post) { Fabricate(:post, topic: topic, post_number: 1, user: post_author) }

      before { topic.topic_allowed_users.create!(user: pm_reviewer) }

      it "tells only reviewers who take part, and nobody when nothing was resolved" do
        expect(review_message.group_ids).to be_nil
        expect(review_message.user_ids).to include(post_author.id, pm_reviewer.id)
        expect(review_message.user_ids).not_to include(outsider_reviewer.id)
        expect(resolved_message).to be_nil
      end
    end

    context "with a secure category topic" do
      fab!(:secure_group, :group)
      fab!(:allowed_reviewer) { Fabricate(:user, groups: [review_group, secure_group]) }
      fab!(:excluded_reviewer) { Fabricate(:user, groups: [review_group]) }
      fab!(:post_author) { Fabricate(:user, groups: [secure_group]) }
      fab!(:category) { Fabricate(:private_category, group: secure_group) }
      fab!(:topic) { Fabricate(:topic, category: category, user: post_author) }
      fab!(:post) { Fabricate(:post, topic: topic, post_number: 1, user: post_author) }

      it "tells only reviewers with category access" do
        expect(review_message.group_ids).to be_nil
        expect(review_message.user_ids).to include(post_author.id, allowed_reviewer.id)
        expect(review_message.user_ids).not_to include(excluded_reviewer.id)
      end

      it "excludes a post author without category access" do
        secure_group.remove(post_author)
        expect(review_message.user_ids).not_to include(post_author.id)
      end
    end

    context "when the topic's category was deleted" do
      fab!(:admin)

      before do
        category.delete
        post.reload
      end

      it "reaches only admins" do
        expect(review_message.group_ids).to be_nil
        expect(review_message.user_ids).to contain_exactly(admin.id)
      end
    end

    context "when every logged-in user can review" do
      before do
        SiteSetting.suggested_edits_review_groups = Group::AUTO_GROUPS[:logged_in_users].to_s
      end

      it "reaches everyone who can see a secure category" do
        secure_group = Fabricate(:group, users: [post_author])
        topic.update!(category: Fabricate(:private_category, group: secure_group))

        expect(review_message.group_ids).to contain_exactly(secure_group.id)
        expect(review_message.user_ids).to include(post_author.id)
      end

      it "reaches only participants of a private message" do
        participant = Fabricate(:user)
        outsider = Fabricate(:user)
        pm = Fabricate(:private_message_topic, user: post_author, recipient: participant)
        post.update!(topic: pm)

        pm_messages =
          MessageBus.track_publish("/suggested-edits/topic/#{pm.id}") do
            described_class.publish_post_update(post: post)
          end

        expect(pm_messages.sole.group_ids).to be_nil
        expect(pm_messages.sole.user_ids).to include(post_author.id, participant.id)
        expect(pm_messages.sole.user_ids).not_to include(outsider.id)
      end
    end

    context "when nobody would be targeted by user or group" do
      it "still reaches reviewers of a post whose author was deleted" do
        post.update_columns(user_id: nil)

        expect(review_message.user_ids).to be_nil
        expect(review_message.group_ids).to include(review_group.id)
      end

      it "publishes nothing rather than telling everyone" do
        User.where(admin: true).update_all(admin: false)
        category.delete

        expect(messages.map { it.data[:type] }).to be_empty
      end
    end

    context "with no topic" do
      let(:resolved_suggestions) { { 7 => post_author.id } }

      it "does not publish any messages" do
        topic_id = topic.id
        post.topic.destroy!
        post.reload

        published =
          MessageBus.track_publish("/suggested-edits/topic/#{topic_id}") do
            described_class.publish_post_update(
              post: post,
              resolved_suggestions: resolved_suggestions,
            )
          end

        expect(published).to be_empty
      end
    end
  end
end
