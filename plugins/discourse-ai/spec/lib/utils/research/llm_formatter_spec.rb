# frozen_string_literal: true

RSpec.describe DiscourseAi::Utils::Research::LlmFormatter do
  fab!(:user) { Fabricate(:user, username: "test_user") }
  fab!(:topic) { Fabricate(:topic, title: "This is a Test Topic", user: user) }
  fab!(:post) { Fabricate(:post, topic: topic, user: user) }
  let(:tokenizer) { DiscourseAi::Tokenizer::OpenAiTokenizer }
  let(:filter) { PostsFilter.new("username:#{user.username}") }

  before { enable_current_plugin }

  describe "#each_chunk" do
    subject(:listed_tag_names) { research_text[/^Tags: (.*)$/, 1].to_s.split(", ") }

    fab!(:moderator) { Fabricate(:moderator, refresh_auto_groups: true) }
    fab!(:public_tag) { Fabricate(:tag, name: "public-tag") }
    fab!(:staff_tag) { Fabricate(:tag, name: "staff-tag") }
    fab!(:staff_tag_group) do
      Fabricate(:tag_group, permissions: { "staff" => 1 }, tag_names: [staff_tag.name])
    end

    let(:formatter) do
      described_class.new(
        filter,
        max_tokens_per_batch: 1000,
        tokenizer: tokenizer,
        max_tokens_per_post: 100,
        guardian: guardian,
      )
    end
    let(:guardian) { nil }
    let(:research_text) { formatter.to_enum(:each_chunk).map { |chunk| chunk[:text] }.join }

    before { topic.tags = [public_tag, staff_tag] }

    it "keeps short posts intact and elides the middle of long posts" do
      long_post =
        Fabricate(:post, raw: ("first " * 100 + "last " * 100).strip, topic: topic, user: user)

      expect(research_text).to include(
        post.raw,
        "## Post by #{user.username}",
        "Post url: /t/-/#{topic.id}/#{long_post.post_number}",
        "... elided 100 tokens ...",
      )
      opening, ending = research_text.split("... elided 100 tokens ...")
      expect(opening.strip.lines.last.strip).to eq(("first " * 50).strip)
      expect(ending.strip.lines.first.strip).to eq(("last " * 50).strip)
    end

    it "lists the tags that an anonymous user can see" do
      expect(listed_tag_names).to contain_exactly(public_tag.name)
    end

    context "when an anonymous user cannot see any tag of the topic" do
      before { topic.tags = [staff_tag] }

      it "omits the tags line" do
        expect(research_text).not_to include("Tags:")
      end
    end

    context "when the guardian can see a restricted tag of the topic" do
      let(:guardian) { moderator.guardian }

      it "lists the restricted tag" do
        expect(listed_tag_names).to contain_exactly(public_tag.name, staff_tag.name)
      end
    end

    context "when the guardian cannot see a restricted tag of the topic" do
      let(:guardian) { user.guardian }

      it "lists the visible tags only" do
        expect(listed_tag_names).to contain_exactly(public_tag.name)
      end
    end

    context "when tagging is disabled" do
      before { SiteSetting.tagging_enabled = false }

      it "omits the tags line" do
        expect(research_text).not_to include("Tags:")
      end
    end
  end
end
