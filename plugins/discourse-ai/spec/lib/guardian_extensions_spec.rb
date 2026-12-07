# frozen_string_literal: true

describe DiscourseAi::GuardianExtensions do
  fab!(:user)
  fab!(:group)
  fab!(:topic)

  before do
    enable_current_plugin
    group.add(user)
    assign_fake_provider_to(:ai_default_llm_model)
    SiteSetting.ai_summarization_enabled = true
    SiteSetting.ai_summary_gists_enabled = true
  end

  let(:anon_guardian) { Guardian.new }
  let(:guardian) { Guardian.new(user) }

  def create_cached_summary(topic)
    strategy = DiscourseAi::Summarization::Strategies::TopicSummary.new(topic)
    content_sha = AiSummary.build_sha(strategy.targets_data.map { |target| target[:id] }.join)

    Fabricate(
      :ai_summary,
      target: topic,
      original_content_sha: content_sha,
      highest_target_number: topic.highest_post_number,
    )
  end

  describe "#can_see_summary?" do
    context "when the user cannot generate a summary" do
      before { assign_agent_to(:ai_summarization_agent, []) }

      it "returns false" do
        expect(guardian.can_see_summary?(topic, cached_summary: nil)).to eq(false)
      end

      it "returns true if there is a cached summary" do
        cached_summary = create_cached_summary(topic)

        expect(guardian.can_see_summary?(topic, cached_summary: cached_summary)).to eq(true)
      end
    end

    context "when the user can generate a summary" do
      before { assign_agent_to(:ai_summarization_agent, [group.id]) }

      it "returns true if the user group is present in the ai_custom_summarization_allowed_groups_map setting" do
        expect(guardian.can_see_summary?(topic, cached_summary: nil)).to eq(true)
      end
    end

    context "when the topic is a PM" do
      before { assign_agent_to(:ai_summarization_agent, [group.id]) }

      let(:pm) { Fabricate(:private_message_topic) }

      it "returns false" do
        expect(guardian.can_see_summary?(pm, cached_summary: nil)).to eq(false)
      end

      it "returns true if user is in a group that is allowed summaries" do
        SiteSetting.ai_pm_summarization_allowed_groups = group.id
        expect(guardian.can_see_summary?(pm, cached_summary: nil)).to eq(true)
      end
    end

    context "when there is no user" do
      it "returns false for anons" do
        expect(anon_guardian.can_see_summary?(topic, cached_summary: nil)).to eq(false)
      end

      it "returns true for anons when there is a fresh cached summary" do
        cached_summary = create_cached_summary(topic)

        expect(anon_guardian.can_see_summary?(topic, cached_summary: cached_summary)).to eq(true)
      end
    end

    context "when summary is provided" do
      it "returns false for non-regenerators when the provided summary is outdated" do
        summary = Fabricate(:ai_summary, target: topic)
        summary.mark_as_outdated

        expect(anon_guardian.can_see_summary?(topic, cached_summary: summary)).to eq(false)
      end

      it "returns true for non-regenerators when the provided summary is fresh" do
        summary = create_cached_summary(topic)

        expect(anon_guardian.can_see_summary?(topic, cached_summary: summary)).to eq(true)
      end
    end
  end

  describe "#can_see_gists?" do
    before { assign_agent_to(:ai_summary_gists_agent, [group.id]) }

    context "when access is restricted to the user's group" do
      it "returns true when there is a user who is a member of an allowed group" do
        expect(guardian.can_see_gists?).to eq(true)
      end

      it "returns false for anons" do
        expect(anon_guardian.can_see_gists?).to eq(false)
      end

      it "returns false for non-group members" do
        other_user_guardian = Guardian.new(Fabricate(:user))

        expect(other_user_guardian.can_see_gists?).to eq(false)
      end
    end

    context "when access is set to everyone" do
      before { assign_agent_to(:ai_summary_gists_agent, [Group::AUTO_GROUPS[:everyone]]) }

      it "allows logged-in and anonymous users when granular permissions are disabled" do
        SiteSetting.granular_anonymous_and_logged_in_groups_permissions = false

        expect(guardian.can_see_gists?).to eq(true)
        expect(anon_guardian.can_see_gists?).to eq(true)
      end

      it "allows only logged-in users when granular permissions are enabled" do
        SiteSetting.granular_anonymous_and_logged_in_groups_permissions = true

        expect(guardian.can_see_gists?).to eq(true)
        expect(anon_guardian.can_see_gists?).to eq(false)
      end
    end

    it "allows only logged-in users when access is set to logged_in_users" do
      assign_agent_to(:ai_summary_gists_agent, [Group::AUTO_GROUPS[:logged_in_users]])

      expect(guardian.can_see_gists?).to eq(true)
      expect(anon_guardian.can_see_gists?).to eq(false)
    end

    it "allows only anonymous users when access is set to anonymous_users" do
      assign_agent_to(:ai_summary_gists_agent, [Group::AUTO_GROUPS[:anonymous_users]])

      expect(guardian.can_see_gists?).to eq(false)
      expect(anon_guardian.can_see_gists?).to eq(true)
    end

    it "denies access when no groups are allowed" do
      assign_agent_to(:ai_summary_gists_agent, [])

      expect(guardian.can_see_gists?).to eq(false)
      expect(anon_guardian.can_see_gists?).to eq(false)
    end
  end

  describe "#can_request_chat_summary?" do
    before { assign_agent_to(:ai_chat_summarization_agent, [group.id]) }

    it "allows logged-in users in an allowed group when summarization is enabled" do
      expect(guardian.can_request_chat_summary?).to eq(true)
    end

    it "denies anonymous users and users outside allowed groups" do
      expect(anon_guardian.can_request_chat_summary?).to eq(false)
      expect(Guardian.new(Fabricate(:user)).can_request_chat_summary?).to eq(false)
    end

    it "denies access when summarization is disabled" do
      SiteSetting.ai_summarization_enabled = false

      expect(guardian.can_request_chat_summary?).to eq(false)
    end

    it "uses ai_chat_summarization_agent independently of ai_summarization_agent" do
      assign_agent_to(:ai_summarization_agent, [group.id])
      assign_agent_to(:ai_chat_summarization_agent, [])

      expect(guardian.can_request_summary?).to eq(true)
      expect(guardian.can_request_chat_summary?).to eq(false)
    end
  end
end
