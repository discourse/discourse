# frozen_string_literal: true
require_relative "../dummy_provider"
RSpec.describe "Triggering notifications" do
  include_context "with validated dummy provider"

  context "with automation installed", if: defined?(DiscourseAutomation) do
    fab!(:admin)
    fab!(:category)
    fab!(:tag)
    let(:valid_attrs) { Fabricate.attributes_for(:topic) }

    fab!(:automation) do
      Fabricate(
        :automation,
        script: "send_chat_integration_message",
        trigger: "topic_tags_changed",
        enabled: true,
      )
    end
    let(:channel1) do
      DiscourseChatIntegration::Channel.create!(provider: "dummy2", data: { val: "channel" })
    end

    before do
      SiteSetting.chat_integration_enabled = true
      SiteSetting.discourse_automation_enabled = true

      SiteSetting.tagging_enabled = true
      SiteSetting.create_tag_allowed_groups = Group::AUTO_GROUPS[:everyone]
      SiteSetting.tag_topic_allowed_groups = Group::AUTO_GROUPS[:everyone]

      automation.upsert_field!(
        "watching_categories",
        "categories",
        { "value" => [category.id] },
        target: "trigger",
      )
      automation.upsert_field!(
        "watching_tags",
        "tags",
        { "value" => [tag.name] },
        target: "trigger",
      )
      automation.upsert_field!(
        "provider",
        "choices",
        { "value" => channel1.provider },
        target: "script",
      )
      automation.upsert_field!("channel_name", "text", { "value" => "channel" }, target: "script")
    end

    it "triggers a notification" do
      topic = Fabricate(:topic, user: admin, tags: [], category: category)

      DiscourseTagging.tag_topic_by_names(topic, Guardian.new(admin), [tag.name])

      expect(validated_provider.sent_messages.length).to eq(1)
      expect(validated_provider.sent_messages.first[:post]).to eq(topic.id)
      expect(validated_provider.sent_messages.first[:channel]).to eq(channel1)
    end

    it "only triggers for the correct tag" do
      topic = Fabricate(:topic, user: admin, tags: [], category: category)

      DiscourseTagging.tag_topic_by_names(topic, Guardian.new(admin), ["other_tag"])

      expect(validated_provider.sent_messages.length).to eq(0)
    end

    it "only triggers for the correct category" do
      topic = Fabricate(:topic, user: admin, tags: [], category: Fabricate(:category))

      DiscourseTagging.tag_topic_by_names(topic, Guardian.new(admin), [tag.name])

      expect(validated_provider.sent_messages.length).to eq(0)
    end

    it "should not trigger a provider notification on topic creation for topic_tags_changed script" do
      TopicCreator.create(
        admin,
        Guardian.new(admin),
        valid_attrs.merge(tags: [tag.name], category: category.id),
      )
      expect(validated_provider.sent_messages.length).to eq(0)
    end

    context "with restricted tags and a non-admin integration user" do
      fab!(:integration_user, :user)
      fab!(:restricted_tag) { Fabricate(:tag, name: "chat-restricted-tag") }
      fab!(:staff_tag_group) do
        Fabricate(
          :tag_group,
          permissions: {
            "staff" => TagGroupPermission.permission_types[:full],
          },
          tags: [restricted_tag],
        )
      end

      before do
        SiteSetting.chat_integration_discourse_username = integration_user.username
        automation.upsert_field!(
          "watching_tags",
          "tags",
          { "value" => [tag.name, restricted_tag.name] },
          target: "trigger",
        )
      end

      it "skips notifications when all changed tags are restricted" do
        topic = Fabricate(:topic, user: admin, tags: [], category: category)

        DiscourseTagging.tag_topic_by_names(topic, Guardian.new(admin), [restricted_tag.name])

        expect(validated_provider.sent_messages).to eq([])
      end

      it "omits restricted tags from Slack automation titles and placeholders" do
        SiteSetting.chat_integration_slack_access_token = "magic"
        SiteSetting.chat_integration_slack_enabled = true

        slack_automation =
          Fabricate(
            :automation,
            script: "send_slack_message",
            trigger: "topic_tags_changed",
            enabled: true,
          )
        slack_automation.upsert_field!(
          "watching_categories",
          "categories",
          { "value" => [category.id] },
          target: "trigger",
        )
        slack_automation.upsert_field!(
          "watching_tags",
          "tags",
          { "value" => [tag.name, restricted_tag.name] },
          target: "trigger",
        )
        slack_automation.upsert_field!(
          "channel",
          "text",
          { "value" => "general" },
          target: "script",
        )
        slack_automation.upsert_field!(
          "message",
          "message",
          { "value" => "${ADDED_AND_REMOVED}" },
          target: "script",
        )

        sent_bodies = []
        stub_request(:post, "https://slack.com/api/chat.postMessage")
          .with do |req|
            sent_bodies << req.body
            true
          end
          .to_return(status: 200, body: '{"ok":true}')

        topic = Fabricate(:topic, user: admin, tags: [], category: category)
        Fabricate(:post, topic: topic)

        DiscourseTagging.tag_topic_by_names(
          topic,
          Guardian.new(admin),
          [restricted_tag.name, tag.name],
        )

        expect(sent_bodies.length).to eq(1)
        expect(sent_bodies.first).to include(tag.name)
        expect(sent_bodies.first).not_to include(restricted_tag.name)
      end
    end
  end
end
