# frozen_string_literal: true

RSpec.describe SuggestedEdits::Publisher do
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
    let(:channel) { "/suggested-edits/topic/#{post.topic_id}" }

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

    def reviews_reach?(user)
      review_message.audience.include?(
        user: user.id,
        group: user.belonging_to_group_ids + [Group::AUTO_GROUPS[:logged_in_users]],
      )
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
        expect(reviews_reach?(post_author)).to eq(true)
        expect(reviews_reach?(pm_reviewer)).to eq(true)
        expect(reviews_reach?(outsider_reviewer)).to eq(false)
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
        expect(reviews_reach?(post_author)).to eq(true)
        expect(reviews_reach?(allowed_reviewer)).to eq(true)
        expect(reviews_reach?(excluded_reviewer)).to eq(false)
      end

      it "excludes a post author without category access" do
        secure_group.remove(post_author)
        expect(reviews_reach?(post_author)).to eq(false)
      end

      it "excludes a post author who cannot see shared drafts" do
        Fabricate(:shared_draft, topic: topic, category: Fabricate(:category))
        expect(reviews_reach?(post_author)).to eq(false)
      end
    end

    context "when the topic's category was deleted" do
      fab!(:admin) { Fabricate(:admin, refresh_auto_groups: true) }
      fab!(:reviewer) { Fabricate(:user, groups: [review_group]) }

      before do
        category.delete
        post.reload
      end

      it "reaches only admins" do
        expect(reviews_reach?(admin)).to eq(true)
        expect(reviews_reach?(reviewer)).to eq(false)
        expect(reviews_reach?(post_author)).to eq(false)
      end
    end

    context "when every logged-in user can review" do
      before do
        SiteSetting.suggested_edits_review_groups = Group::AUTO_GROUPS[:logged_in_users].to_s
      end

      it "reaches everyone who can see a secure category" do
        category_member = Fabricate(:user)
        secure_group = Fabricate(:group, users: [category_member])
        topic.update!(category: Fabricate(:private_category, group: secure_group))

        expect(reviews_reach?(category_member)).to eq(true)
        expect(reviews_reach?(Fabricate(:user))).to eq(false)
      end

      it "reaches only participants of a private message" do
        participant = Fabricate(:user)
        outsider = Fabricate(:user)
        pm = Fabricate(:private_message_topic, user: post_author, recipient: participant)
        post.update!(topic: pm)

        expect(reviews_reach?(post_author)).to eq(true)
        expect(reviews_reach?(participant)).to eq(true)
        expect(reviews_reach?(outsider)).to eq(false)
      end
    end

    context "when the post author was deleted" do
      fab!(:reviewer) { Fabricate(:user, groups: [review_group]) }

      it "still reaches reviewers" do
        post.update_columns(user_id: nil)

        expect(reviews_reach?(reviewer)).to eq(true)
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
