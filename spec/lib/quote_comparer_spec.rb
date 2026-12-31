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

    it "treats a private message quoted outside its topic as missing even for an admin author" do
      pm = Fabricate(:private_message_post, raw: "secret text only some users can read")
      admin_public_post = Fabricate(:post, user: admin)
      other_pm = Fabricate(:private_message_post, user: pm.user)

      [admin_public_post, other_pm].each do |source_post|
        comparer =
          QuoteComparer.new(pm.topic_id, pm.post_number, "secret text", quoting_post: source_post)
        expect(comparer).to be_missing
        expect(comparer).not_to be_modified
      end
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

    it "compares posts within the same restricted topic and treats other contexts as missing" do
      group = Fabricate(:group)
      member = Fabricate(:user, group_ids: [group.id])
      category = Fabricate(:private_category, group:)
      hidden =
        Fabricate(:post, raw: "hidden text", user: member, topic: Fabricate(:topic, category:))
      other_topic_post = Fabricate(:post, user: member, topic: Fabricate(:topic, category:))
      same_topic_reply = Fabricate(:post, user: member, topic: hidden.topic)

      [quoting_post, other_topic_post].each do |source_post|
        comparer =
          QuoteComparer.new(hidden.topic_id, hidden.post_number, "wrong", quoting_post: source_post)
        expect(comparer).to be_missing
        expect(comparer).not_to be_modified
      end

      from_same_topic =
        QuoteComparer.new(
          hidden.topic_id,
          hidden.post_number,
          "wrong",
          quoting_post: same_topic_reply,
        )
      expect(from_same_topic).not_to be_missing
      expect(from_same_topic).to be_modified
    end

    it "treats hidden, deleted, and whisper posts as missing to broader audiences" do
      topic = Fabricate(:post).topic
      whisper =
        Fabricate(:post, topic:, user: admin, post_type: Post.types[:whisper], raw: "secret")
      regular_reply = Fabricate(:post, topic:, user: admin)
      whisper_reply = Fabricate(:post, topic:, user: admin, post_type: Post.types[:whisper])
      hidden_post = Fabricate(:post, raw: "hidden text", hidden: true)
      deleted_post = Fabricate(:post, raw: "deleted text", deleted_at: 1.minute.ago)

      [
        [whisper, regular_reply],
        [hidden_post, regular_reply],
        [deleted_post, regular_reply],
      ].each do |target, source|
        comparer = QuoteComparer.new(target.topic_id, target.post_number, "x", quoting_post: source)
        expect(comparer).to be_missing
        expect(comparer).not_to be_modified
      end

      whisper_to_whisper =
        QuoteComparer.new(
          whisper.topic_id,
          whisper.post_number,
          "other",
          quoting_post: whisper_reply,
        )
      expect(whisper_to_whisper).not_to be_missing
      expect(whisper_to_whisper).to be_modified
    end
  end
end
