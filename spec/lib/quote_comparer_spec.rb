# frozen_string_literal: true

require "quote_comparer"

RSpec.describe QuoteComparer do
  fab!(:quoting_post, :post)

  describe "#missing?" do
    fab!(:post) { Fabricate(:post, raw: "This has **text** we _are_ matching") }

    it "returns true for missing topic and post" do
      expect(QuoteComparer.new(nil, nil, "test", quoting_post:)).to be_missing
    end

    it "returns true for missing topic" do
      expect(QuoteComparer.new(nil, post.post_number, "test", quoting_post:)).to be_missing
    end

    it "returns true for missing post" do
      expect(QuoteComparer.new(post.topic_id, nil, "test", quoting_post:)).to be_missing
    end

    it "returns false for only missing text" do
      expect(
        QuoteComparer.new(post.topic_id, post.post_number, nil, quoting_post:),
      ).to_not be_missing
    end

    it "returns false for no missing topic and post" do
      expect(
        QuoteComparer.new(post.topic_id, post.post_number, "test", quoting_post:),
      ).to_not be_missing
    end
  end

  describe "#modified?" do
    fab!(:post) { Fabricate(:post, raw: "This has **text** we _are_ matching") }

    def qc(text)
      QuoteComparer.new(post.topic_id, post.post_number, text, quoting_post:)
    end

    it "returns true for nil text" do
      expect(qc(nil)).to be_modified
    end

    it "returns true for empty text" do
      expect(qc("")).to be_modified
    end

    it "returns true for modified text" do
      expect(qc("text is modified")).to be_modified
    end

    it "returns false when the text matches exactly" do
      expect(qc("This has text we are matching")).not_to be_modified
    end

    it "returns false when there's a substring" do
      expect(qc("text we are")).not_to be_modified
    end

    it "returns false when there's extra space" do
      expect(qc("\n\ntext   we are \t")).not_to be_modified
    end

    it "returns false for blank text when the quoted post is missing" do
      comparer = QuoteComparer.new(nil, nil, "", quoting_post:)
      expect(comparer).to be_missing
      expect(comparer).not_to be_modified
    end
  end

  describe "visibility" do
    fab!(:admin)
    fab!(:post) { Fabricate(:post, raw: "This has **text** we _are_ matching") }

    it "treats the post as missing when no quoting_post is given" do
      comparer = QuoteComparer.new(post.topic_id, post.post_number, "text is modified")
      expect(comparer).to be_missing
      expect(comparer).not_to be_modified
    end

    it "compares a public post when login_required is enabled" do
      SiteSetting.login_required = true

      comparer = QuoteComparer.new(post.topic_id, post.post_number, "wrong text", quoting_post:)
      expect(comparer).not_to be_missing
      expect(comparer).to be_modified
    end

    it "treats a private message quoted from a public topic as missing even for an admin author" do
      pm = Fabricate(:private_message_post, raw: "secret text only some users can read")
      admin_public_post = Fabricate(:post, user: admin)

      comparer =
        QuoteComparer.new(
          pm.topic_id,
          pm.post_number,
          "secret text",
          quoting_post: admin_public_post,
        )
      expect(comparer).to be_missing
      expect(comparer).not_to be_modified
    end

    it "treats a private message quoted from a different private message as missing" do
      pm = Fabricate(:private_message_post, raw: "secret text only some users can read")
      other_pm = Fabricate(:private_message_post, user: pm.user)

      comparer =
        QuoteComparer.new(pm.topic_id, pm.post_number, "secret text", quoting_post: other_pm)
      expect(comparer).to be_missing
      expect(comparer).not_to be_modified
    end

    it "compares a private message quoted within the same private message" do
      pm = Fabricate(:private_message_post, raw: "secret text only some users can read")
      pm_reply = Fabricate(:post, topic: pm.topic, user: pm.topic.allowed_users.first)

      matching =
        QuoteComparer.new(pm.topic_id, pm.post_number, "secret text", quoting_post: pm_reply)
      expect(matching).not_to be_missing
      expect(matching).not_to be_modified

      modified =
        QuoteComparer.new(pm.topic_id, pm.post_number, "wrong text", quoting_post: pm_reply)
      expect(modified).not_to be_missing
      expect(modified).to be_modified
    end

    it "compares posts within the same restricted category and treats other contexts as missing" do
      group = Fabricate(:group)
      member = Fabricate(:user, group_ids: [group.id])
      category = Fabricate(:private_category, group:)
      other_category = Fabricate(:private_category, group:)
      hidden =
        Fabricate(
          :post,
          raw: "hidden category text",
          user: member,
          topic: Fabricate(:topic, category:),
        )
      same_category_post = Fabricate(:post, user: member, topic: Fabricate(:topic, category:))
      other_category_post =
        Fabricate(:post, user: member, topic: Fabricate(:topic, category: other_category))

      from_public =
        QuoteComparer.new(hidden.topic_id, hidden.post_number, "wrong text", quoting_post:)
      expect(from_public).to be_missing
      expect(from_public).not_to be_modified

      from_other_category =
        QuoteComparer.new(
          hidden.topic_id,
          hidden.post_number,
          "wrong text",
          quoting_post: other_category_post,
        )
      expect(from_other_category).to be_missing
      expect(from_other_category).not_to be_modified

      from_same_category =
        QuoteComparer.new(
          hidden.topic_id,
          hidden.post_number,
          "wrong text",
          quoting_post: same_category_post,
        )
      expect(from_same_category).not_to be_missing
      expect(from_same_category).to be_modified
    end

    it "treats posts in another topic of an email_in_allow_strangers restricted category as missing" do
      group = Fabricate(:group)
      category =
        Fabricate(
          :private_category,
          group:,
          email_in: "support@example.com",
          email_in_allow_strangers: true,
        )
      hidden = Fabricate(:post, raw: "support ticket text", topic: Fabricate(:topic, category:))
      other_topic_post = Fabricate(:post, topic: Fabricate(:topic, category:))
      same_topic_reply = Fabricate(:post, topic: hidden.topic)

      from_other_topic =
        QuoteComparer.new(
          hidden.topic_id,
          hidden.post_number,
          "support ticket",
          quoting_post: other_topic_post,
        )
      expect(from_other_topic).to be_missing
      expect(from_other_topic).not_to be_modified

      from_same_topic =
        QuoteComparer.new(
          hidden.topic_id,
          hidden.post_number,
          "support ticket",
          quoting_post: same_topic_reply,
        )
      expect(from_same_topic).not_to be_missing
      expect(from_same_topic).not_to be_modified
    end

    it "treats a shared draft quoted from another topic in the same category as missing" do
      category = Fabricate(:category)
      draft_topic = Fabricate(:topic, category:)
      Fabricate(:shared_draft, topic: draft_topic, category:)
      draft_post = Fabricate(:post, topic: draft_topic, raw: "unpublished draft text")
      other_topic_post = Fabricate(:post, topic: Fabricate(:topic, category:))
      same_draft_reply = Fabricate(:post, topic: draft_topic)

      from_other_topic =
        QuoteComparer.new(
          draft_post.topic_id,
          draft_post.post_number,
          "unpublished draft",
          quoting_post: other_topic_post,
        )
      expect(from_other_topic).to be_missing
      expect(from_other_topic).not_to be_modified

      from_same_draft =
        QuoteComparer.new(
          draft_post.topic_id,
          draft_post.post_number,
          "unpublished draft",
          quoting_post: same_draft_reply,
        )
      expect(from_same_draft).not_to be_missing
      expect(from_same_draft).not_to be_modified
    end

    it "treats deleted and hidden posts as missing" do
      deleted_post = Fabricate(:post, raw: "deleted text", deleted_at: 1.minute.ago)
      hidden_post = Fabricate(:post, raw: "hidden text", hidden: true)

      deleted_comparer =
        QuoteComparer.new(
          deleted_post.topic_id,
          deleted_post.post_number,
          "deleted text",
          quoting_post: Fabricate(:post, user: admin),
        )
      expect(deleted_comparer).to be_missing
      expect(deleted_comparer).not_to be_modified

      hidden_comparer =
        QuoteComparer.new(
          hidden_post.topic_id,
          hidden_post.post_number,
          "hidden text",
          quoting_post: Fabricate(:post, user: admin),
        )
      expect(hidden_comparer).to be_missing
      expect(hidden_comparer).not_to be_modified
    end

    it "treats a whisper quoted from a regular post as missing and compares whisper to whisper" do
      topic = Fabricate(:post).topic
      whisper =
        Fabricate(
          :post,
          topic:,
          user: admin,
          post_type: Post.types[:whisper],
          raw: "staff whisper note",
        )
      regular_reply = Fabricate(:post, topic:, user: admin)
      whisper_reply = Fabricate(:post, topic:, user: admin, post_type: Post.types[:whisper])

      from_regular =
        QuoteComparer.new(
          whisper.topic_id,
          whisper.post_number,
          "staff whisper",
          quoting_post: regular_reply,
        )
      expect(from_regular).to be_missing
      expect(from_regular).not_to be_modified

      from_whisper =
        QuoteComparer.new(
          whisper.topic_id,
          whisper.post_number,
          "different whisper",
          quoting_post: whisper_reply,
        )
      expect(from_whisper).not_to be_missing
      expect(from_whisper).to be_modified
    end
  end
end
