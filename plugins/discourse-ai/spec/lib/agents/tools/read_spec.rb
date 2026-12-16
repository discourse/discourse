#frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools::Read do
  fab!(:llm_model)
  fab!(:bot_user, :admin)
  let(:llm) { DiscourseAi::Completions::Llm.proxy(llm_model) }
  let(:tool) { described_class.new({ topic_id: topic_with_tags.id }, bot_user: bot_user, llm: llm) }

  fab!(:parent_category) { Fabricate(:category, name: "animals") }
  fab!(:category) { Fabricate(:category, parent_category: parent_category, name: "amazing-cat") }

  fab!(:tag_funny) { Fabricate(:tag, name: "funny") }
  fab!(:tag_sad) { Fabricate(:tag, name: "sad") }
  fab!(:tag_hidden) { Fabricate(:tag, name: "hidden") }
  fab!(:staff_tag_group) do
    tag_group = Fabricate.build(:tag_group, name: "Staff only", tag_names: ["hidden"])

    tag_group.permissions = [
      [Group::AUTO_GROUPS[:staff], TagGroupPermission.permission_types[:full]],
    ]
    tag_group.save!
    tag_group
  end
  fab!(:topic_with_tags) do
    Fabricate(:topic, category: category, tags: [tag_funny, tag_sad, tag_hidden])
  end

  fab!(:post1) { Fabricate(:post, topic: topic_with_tags, raw: "hello there") }
  fab!(:post2) { Fabricate(:post, topic: topic_with_tags, raw: "mister sam") }

  include_context "with AI bot enabled"

  def private_reader(topic_id, **attributes)
    options = { "read_private" => true }
    context = DiscourseAi::Agents::BotContext.new(**attributes)
    described_class.new({ topic_id: }, bot_user:, llm:, context:, agent_options: options)
  end

  describe "#process" do
    it "uses usernames for authors when names are disabled" do
      SiteSetting.enable_names = false
      post1.user.update!(name: "Hidden Author")

      content = tool.invoke[:content]

      expect(content).to include("#{post1.username} said:")
      expect(content).not_to include(post1.user.name)
    end

    it "uses the configured system runner for private workflow reads" do
      runner = Discourse.system_user
      category.set_permissions(Group::AUTO_GROUPS[:staff] => :full)
      category.save!

      reader =
        private_reader(
          topic_with_tags.id,
          user: runner,
          guardian: runner.guardian,
          feature_name: "workflow",
        )
      expect(reader.invoke[:content]).to include(post1.raw)
    end

    it "uses the retrying reader's Guardian when attribution belongs to another user" do
      group = Fabricate(:group)
      user = Fabricate(:user)
      group.add(user)
      topic = Fabricate(:topic, category: Fabricate(:private_category, group:))
      post = Fabricate(:post, topic:)
      reader = private_reader(topic.id, user: Fabricate(:user), guardian: user.guardian)
      expect(reader.invoke[:content]).to include(post.raw)
    end

    it "leaves PMs and whispers out of conversations other people can read" do
      SiteSetting.whispers_allowed_groups = Group::AUTO_GROUPS[:staff].to_s
      admin = Fabricate(:admin)
      pm_post = Fabricate(:private_message_post, user: admin)
      whisper = Fabricate(:whisper, topic: topic_with_tags)
      shared = { user: admin, topic: topic_with_tags }
      own = {
        user: admin,
        topic: Fabricate(:private_message_topic, user: admin, recipient: Discourse.system_user),
      }

      expect(private_reader(pm_post.topic_id, **shared).invoke[:description]).to eq(
        "Topic not found",
      )
      shared_content = private_reader(topic_with_tags.id, **shared).invoke[:content]
      expect(shared_content).to include(post1.raw)
      expect(shared_content).not_to include(whisper.raw)

      expect(private_reader(pm_post.topic_id, **own).invoke[:content]).to include(pm_post.raw)
      expect(private_reader(topic_with_tags.id, **own).invoke[:content]).to include(whisper.raw)
    end

    it "can read private topics if allowed to" do
      category = topic_with_tags.category
      category.set_permissions(Group::AUTO_GROUPS[:staff] => :full)
      category.save!

      tool =
        described_class.new(
          { topic_id: topic_with_tags.id, post_numbers: [post1.post_number] },
          bot_user: bot_user,
          llm: llm,
        )
      results = tool.invoke

      expect(results[:description]).to eq("Topic not found")

      admin = Fabricate(:admin)

      tool =
        described_class.new(
          { topic_id: topic_with_tags.id, post_numbers: [post1.post_number] },
          bot_user: bot_user,
          llm: llm,
          agent_options: {
            "read_private" => true,
          },
          context: DiscourseAi::Agents::BotContext.new(user: admin),
        )
      results = tool.invoke
      expect(results[:content]).to include("hello there", tag_hidden.name)

      tool =
        described_class.new(
          { topic_id: topic_with_tags.id, post_numbers: [post1.post_number] },
          bot_user: bot_user,
          llm: llm,
          context: DiscourseAi::Agents::BotContext.new(user: admin),
        )

      results = tool.invoke
      expect(results[:description]).to eq("Topic not found")
    end

    it "omits hidden content for anonymous readers and retains authorized reader access" do
      post2.update!(hidden: true)
      expect(tool.invoke[:content]).not_to include(post2.raw)

      [post2.user, Fabricate(:moderator)].each do |viewer|
        authorized_tool =
          described_class.new(
            { topic_id: topic_with_tags.id },
            bot_user: bot_user,
            llm: llm,
            agent_options: {
              "read_private" => true,
            },
            context: DiscourseAi::Agents::BotContext.new(user: viewer),
          )
        expect(authorized_tool.invoke[:content]).to include(post2.raw)
      end
    end

    it "omits PM tags when the requester can read the message but cannot see its tags" do
      SiteSetting.tagging_enabled = true
      SiteSetting.pm_tags_allowed_for_groups = ""
      user = Fabricate(:user)
      pm =
        Fabricate(
          :private_message_topic,
          user:,
          recipient: Discourse.system_user,
          tags: [tag_funny],
        )
      post = Fabricate(:post, topic: pm, user:)
      reader = private_reader(pm.id, user:, topic: pm)

      content = reader.invoke[:content]
      expect(content).to include(post.raw)
      expect(content).not_to include(tag_funny.name)

      SiteSetting.pm_tags_allowed_for_groups = Group::AUTO_GROUPS[:everyone]
      expect(reader.invoke[:content]).to include(tag_funny.name)
    end

    it "can read specific posts" do
      tool =
        described_class.new(
          { topic_id: topic_with_tags.id, post_numbers: [post1.post_number] },
          bot_user: bot_user,
          llm: llm,
        )
      results = tool.invoke

      expect(results[:content]).to include("hello there")
      expect(results[:content]).not_to include("mister sam")
    end

    it "can read a topic" do
      topic_id = topic_with_tags.id
      results = tool.invoke

      expect(results[:topic_id]).to eq(topic_id)
      expect(results[:content]).to include("hello")
      expect(results[:content]).to include("sam")
      expect(results[:content]).to include("amazing-cat")
      expect(results[:content]).to include("funny")
      expect(results[:content]).to include("sad")
      expect(results[:content]).to include("animals")
      expect(results[:content]).not_to include("hidden")
      expect(tool.title).to eq(topic_with_tags.title)
      expect(tool.url).to eq(topic_with_tags.relative_url)
    end
  end
end
