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
      user = Fabricate(:user)
      pm = Fabricate(:private_message_topic, user:, recipient: Fabricate(:user))
      post = Fabricate(:post, topic: pm, user:)
      reader = private_reader(pm.id, user: Fabricate(:user), guardian: user.guardian)
      expect(reader.invoke[:content]).to include(post.raw)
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
      pm = Fabricate(:private_message_topic, user:, recipient: bot_user, tags: [tag_funny])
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

    it "pages through posts matching MCP GetTopic, hides PM tags in MCP when disallowed, and keeps legacy lookup" do
      expect(described_class.name).to eq("discourse_read_topic")
      expect(described_class::LEGACY_NAME).to eq("read")

      page1 =
        described_class.new(
          { topic_id: topic_with_tags.id, start_post_number: 1, post_limit: 1 },
          bot_user:,
          llm:,
        ).invoke
      expect(page1[:content]).to include(post1.raw)
      expect(page1[:content]).not_to include(post2.raw)
      expect(page1[:has_more]).to eq(true)
      expect(page1[:next_start_post_number]).to eq(post2.post_number)

      page2 =
        described_class.new(
          { topic_id: topic_with_tags.id, start_post_number: 2, post_limit: 1 },
          bot_user:,
          llm:,
        ).invoke
      expect(page2[:content]).to include(post2.raw)
      expect(page2[:has_more]).to eq(false)
      expect(page2).not_to have_key(:next_start_post_number)

      SiteSetting.tagging_enabled = true
      SiteSetting.pm_tags_allowed_for_groups = ""
      user = Fabricate(:user)
      pm = Fabricate(:private_message_topic, user:, recipient: bot_user, tags: [tag_funny])
      Fabricate(:post, topic: pm, user:)

      mcp_pm =
        DiscourseMcp::Tools::GetTopic.call(
          arguments: {
            "topic_id" => pm.id,
          },
          request_context:
            instance_double(
              DiscourseMcp::RequestContext,
              user:,
              guardian: user.guardian,
              ensure_scopes!: true,
            ),
        ).fetch(:structuredContent)
      expect(mcp_pm[:tags]).to be_empty

      expect(AiToolAction.new(tool_name: "read").tool_class).to eq(described_class)
      expect(DiscourseAi::Agents::WorkflowTool.find("builtin:read")).to be_present

      admin = Fabricate(:admin)
      SiteSetting.whispers_allowed_groups = Group::AUTO_GROUPS[:staff].to_s
      whisper =
        Fabricate(:post, topic: topic_with_tags, user: admin, post_type: Post.types[:whisper])
      shared_reader = private_reader(topic_with_tags.id, user: admin, topic: topic_with_tags)
      expect(shared_reader.invoke[:content]).not_to include(whisper.raw)
      expect(
        described_class.new(
          { topic_id: topic_with_tags.id },
          bot_user:,
          llm:,
          agent_options: {
            "read_private" => true,
          },
          context: private_conversation_context(admin),
        ).invoke[
          :content
        ],
      ).to include(whisper.raw)

      allow(llm).to receive(:max_prompt_tokens).and_return(100)
      post1.update!(raw: "long opening post " * 60)
      budget_page =
        described_class.new(
          { topic_id: topic_with_tags.id, start_post_number: 1, post_limit: 2 },
          bot_user:,
          llm:,
        ).invoke
      expect(budget_page[:content]).not_to include(post2.raw)
      expect(budget_page[:has_more]).to eq(true)
      expect(budget_page[:next_start_post_number]).to eq(post2.post_number)

      # explicit post_numbers still includes later requested posts instead of silently dropping them
      allow(llm).to receive(:max_prompt_tokens).and_return(1000)
      post1.update!(raw: "short opening post")
      post2.update!(raw: "answer token " * 200)
      explicit =
        described_class.new(
          { topic_id: topic_with_tags.id, post_numbers: [1, 2] },
          bot_user:,
          llm:,
        ).invoke
      expect(explicit[:content]).to include("short opening post", "answer token")

      # fit_result shrinks a paged response at post boundaries and updates next_start_post_number
      allow(llm).to receive(:max_prompt_tokens).and_return(20_000)
      paged_tool =
        described_class.new(
          { topic_id: topic_with_tags.id, start_post_number: 1, post_limit: 2 },
          bot_user:,
          llm:,
        )
      paged_result = paged_tool.invoke
      fitted = paged_tool.fit_result(paged_result.deep_dup, ->(v) { v[:content].length < 200 })
      expect(fitted[:content]).to include("short opening post")
      expect(fitted[:content]).not_to include("answer token")
      expect(fitted[:has_more]).to eq(true)
      expect(fitted[:next_start_post_number]).to eq(post2.post_number)

      # when not even the first post fits past the header, return no_room instead of advancing
      header_only =
        paged_tool.fit_result(paged_result.deep_dup, ->(v) { v[:content].to_s.length < 30 })
      expect(header_only).to include(status: "error")
    end
  end
end
