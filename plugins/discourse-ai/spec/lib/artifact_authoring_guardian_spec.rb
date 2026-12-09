# frozen_string_literal: true

RSpec.describe DiscourseAi::GuardianExtensions do
  fab!(:author) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:other_member) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:authoring_group) { Fabricate(:group, users: [author, other_member]) }
  fab!(:own_post) { Fabricate(:post, user: author) }
  fab!(:artifact) { Fabricate(:ai_artifact, user: author, post: own_post) }

  let(:anon_guardian) { Guardian.new }

  before do
    enable_current_plugin
    SiteSetting.ai_artifact_authoring_allowed_groups = authoring_group.id.to_s
  end

  describe "#can_author_ai_artifacts?" do
    it "is limited to admins by default" do
      SiteSetting.ai_artifact_authoring_allowed_groups = ""

      expect(Fabricate(:admin).guardian.can_author_ai_artifacts?).to eq(true)
      expect(Fabricate(:moderator).guardian.can_author_ai_artifacts?).to eq(false)
      expect(author.guardian.can_author_ai_artifacts?).to eq(false)
      expect(anon_guardian.can_author_ai_artifacts?).to eq(false)
    end

    it "allows members of the authoring groups" do
      expect(author.guardian.can_author_ai_artifacts?).to eq(true)
      expect(Fabricate(:user).guardian.can_author_ai_artifacts?).to eq(false)
    end

    it "is denied when AI or artifacts are disabled" do
      SiteSetting.ai_artifact_security = "disabled"
      expect(author.guardian.can_author_ai_artifacts?).to eq(false)

      SiteSetting.ai_artifact_security = "strict"
      SiteSetting.discourse_ai_enabled = false
      expect(author.guardian.can_author_ai_artifacts?).to eq(false)
    end

    it "is denied to silenced and suspended members" do
      author.update!(silenced_till: 1.day.from_now)
      expect(author.guardian.can_author_ai_artifacts?).to eq(false)

      author.update!(silenced_till: nil, suspended_till: 1.day.from_now)
      expect(author.guardian.can_author_ai_artifacts?).to eq(false)
    end
  end

  describe "#can_create_ai_artifact_on?" do
    it "allows a non-staff bot member on its own post" do
      bot = Fabricate(:bot, refresh_auto_groups: true)
      authoring_group.add(bot)

      expect(bot.guardian.can_create_ai_artifact_on?(Fabricate(:post, user: bot))).to eq(true)
      expect(bot.guardian.can_create_ai_artifact_on?(own_post)).to eq(false)
    end

    it "requires owning the post, even an editable wiki" do
      wiki_post = Fabricate(:post, user: other_member, wiki: true)

      expect(author.guardian.can_create_ai_artifact_on?(own_post)).to eq(true)
      expect(author.guardian.can_edit_post?(wiki_post)).to eq(true)
      expect(author.guardian.can_create_ai_artifact_on?(wiki_post)).to eq(false)
      expect(author.guardian.can_create_ai_artifact_on?(nil)).to eq(false)
    end

    it "denies deleted, locked and archived posts" do
      own_post.update!(deleted_at: Time.zone.now)
      expect(author.guardian.can_create_ai_artifact_on?(own_post)).to eq(false)

      own_post.update!(deleted_at: nil, locked_by_id: Discourse.system_user.id)
      expect(author.guardian.can_create_ai_artifact_on?(own_post)).to eq(false)

      own_post.update!(locked_by_id: nil)
      own_post.topic.update!(archived: true)
      expect(author.guardian.can_create_ai_artifact_on?(own_post)).to eq(false)
    end

    it "denies posts past the edit window" do
      SiteSetting.post_edit_time_limit = 1
      own_post.update!(created_at: 10.minutes.ago)

      expect(author.guardian.can_create_ai_artifact_on?(own_post)).to eq(false)
    end

    it "allows a PM only while the author can see it" do
      pm = Fabricate(:private_message_topic, user: author)
      pm_post = Fabricate(:post, topic: pm, user: author)
      expect(author.guardian.can_create_ai_artifact_on?(pm_post)).to eq(true)

      pm.topic_allowed_users.where(user: author).delete_all
      expect(author.guardian.can_create_ai_artifact_on?(pm_post.reload)).to eq(false)
    end
  end

  describe "#can_edit_ai_artifact?" do
    it "is limited to the artifact's author" do
      legacy_artifact = Fabricate(:ai_artifact, user: other_member, post: own_post)

      expect(author.guardian.can_edit_ai_artifact?(artifact)).to eq(true)
      expect(author.guardian.can_edit_ai_artifact?(legacy_artifact)).to eq(false)
      expect(other_member.guardian.can_edit_ai_artifact?(legacy_artifact)).to eq(false)
      expect(Fabricate(:admin).guardian.can_edit_ai_artifact?(artifact)).to eq(false)
      expect(anon_guardian.can_edit_ai_artifact?(artifact)).to eq(false)
    end

    it "is denied after the source moves to a hidden category" do
      own_post.topic.update!(category: Fabricate(:private_category, group: Fabricate(:group)))

      expect(author.guardian.can_edit_ai_artifact?(artifact.reload)).to eq(false)
    end
  end
end
