# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools::UpdateArtifact do
  fab!(:llm_model)
  fab!(:bot_user, :admin)

  fab!(:post)
  fab!(:artifact) do
    AiArtifact.create!(
      user: Fabricate(:user),
      post: post,
      name: "Test Artifact",
      html: "<div>Original</div>",
      css: ".test { color: blue; }",
      js: "console.log('original');\nconsole.log('world');\nconsole.log('hello');",
    )
  end

  include_context "with AI bot enabled"

<<<<<<< refs/backport/target
=======
  describe ".inject_prompt" do
    let(:context) { DiscourseAi::Agents::BotContext.new(post: post) }
    let(:message) { "Please update the artifact" }

    def prompted_content(options)
      prompt = DiscourseAi::Completions::Prompt.new(messages: [{ type: :user, content: message }])
      described_class.inject_prompt(prompt: prompt, context: context, agent: stub(options: options))
      prompt.messages.last[:content]
    end

    it "omits source unless echo is enabled for this tool" do
      expect(prompted_content({})).to eq(message)
      expect(prompted_content(described_class => { "do_not_echo_artifact" => true })).to eq(message)
      expect(prompted_content("do_not_echo_artifact" => false)).to eq(message)
    end

    it "echoes the latest version from the newest visible source post" do
      version = Fabricate(:ai_artifact_version, ai_artifact: artifact)
      hidden = Fabricate(:ai_artifact, post: Fabricate(:post, topic: post.topic, hidden: true))
      context.guardian = bot_user.guardian

      [false, "false"].each do |setting|
        content = prompted_content(described_class => { "do_not_echo_artifact" => setting })
        expect(content).to include(version.html, version.css, version.js, message)
        expect(content).not_to include(hidden.html)
      end
    end

    it "echoes artifacts from a shared private message" do
      private_post = Fabricate(:private_message_post)
      source = Fabricate(:ai_artifact, post: private_post)
      context = DiscourseAi::Agents::BotContext.new(post: private_post)
      context.shared_conversation = true

      artifacts = described_class.artifacts_for_reply(context)

      expect(artifacts).to contain_exactly(source)
    end

    it "includes whisper artifacts for staff only when replying to a whisper" do
      source = Fabricate(:ai_artifact, post: Fabricate(:whisper, topic: post.topic))
      context.guardian = bot_user.guardian
      options = { described_class => { "do_not_echo_artifact" => false } }

      content = prompted_content(options)
      expect(content).to include(artifact.html)
      expect(content).not_to include(source.html)

      context.whisper_reply = true
      expect(prompted_content(options)).to include(source.html)
    end
  end

  describe "#invoke" do
    it "renders the first CSS addition to an HTML-only artifact" do
      source = Fabricate(:ai_artifact, post: post, css: nil, js: nil)
      response = <<~RESPONSE
        [CSS]
        <<<<<<< SEARCH
        =======
        body { color: blue; }
        >>>>>>> REPLACE
        [/CSS]
      RESPONSE

      DiscourseAi::Completions::Llm.with_prepared_responses([response]) do
        tool =
          described_class.new(
            { artifact_id: source.id, instructions: "Make the text blue" },
            bot_user: bot_user,
            llm: llm_model.to_llm,
            agent_options: {
              "update_algorithm" => "diff",
            },
            context: DiscourseAi::Agents::BotContext.new(messages: [], post: post),
          )

        expect(tool.invoke {}).to include(status: "success", version: 1)
        expect(source.versions).to contain_exactly(
          have_attributes(html: source.html, css: "body { color: blue; }", js: nil),
        )
        expect(tool.custom_raw).to include("+body { color: blue; }", source.shortcode(1))
      end
    end

    it "limits staff updates to whisper artifacts to whisper replies" do
      source = Fabricate(:ai_artifact, post: Fabricate(:whisper, topic: post.topic))
      context = DiscourseAi::Agents::BotContext.new(post: post, user: bot_user)
      DiscourseAi::Completions::Llm.with_prepared_responses(["[HTML]\n<p>Updated</p>\n[/HTML]"]) do
        tool =
          described_class.new(
            { artifact_id: source.id, instructions: "Update the artifact" },
            agent_options: {
              update_algorithm: "full",
            },
            bot_user: bot_user,
            llm: llm_model.to_llm,
            context: context,
          )

        expect(tool.invoke {}).to eq(status: "error", error: "Artifact not found")
        expect(source.versions).to be_empty

        context.whisper_reply = true
        result = tool.invoke {}
        expect(result[:status]).to eq("success")
      end
      expect(source.latest_version.html).to eq("<p>Updated</p>")
    end

    it "rejects an edit of the latest version if another version is saved meanwhile" do
      DiscourseAi::Completions::Llm.with_prepared_responses(["[HTML]\n<p>Agent</p>\n[/HTML]"]) do
        tool =
          described_class.new(
            { artifact_id: artifact.id, instructions: "Update the artifact" },
            agent_options: {
              update_algorithm: "full",
            },
            bot_user: bot_user,
            llm: llm_model.to_llm,
            context: DiscourseAi::Agents::BotContext.new(post: post),
          )

        result =
          tool.invoke { artifact.create_new_version(css: "api {}") if artifact.versions.none? }
        expect(result).to eq(
          status: "error",
          error: I18n.t("discourse_ai.ai_artifact.stale_version"),
        )
      end
      expect(artifact.versions.map(&:css)).to eq(["api {}"])
    end

    it "rejects hidden and other-topic artifacts even for staff" do
      context =
        DiscourseAi::Agents::BotContext.new(post: post, user: bot_user, guardian: bot_user.guardian)
      hidden = Fabricate(:post, topic: post.topic, hidden: true)
      [Fabricate(:ai_artifact, post: hidden), Fabricate(:ai_artifact)].each do |source|
        tool =
          described_class.new(
            { artifact_id: source.id, instructions: "Update the artifact" },
            bot_user: bot_user,
            llm: llm_model.to_llm,
            context: context,
          )

        expect(tool.invoke {}).to eq(status: "error", error: "Artifact not found")
        expect(source.versions).to be_empty
      end
    end
  end

>>>>>>> refs/backport/source
  describe "#process" do
    it "ignores non-text completion events while updating artifact code" do
      updated_source = <<~TXT.strip
        [HTML]
        <div>Updated safely</div>
        [/HTML]
      TXT
      thinking =
        DiscourseAi::Completions::Thinking.new(
          message: nil,
          provider_info: {
            gemini_interactions: {
              steps: [{ signature: "signed-context" }],
            },
          },
        )
      tool = nil
      result = nil

      DiscourseAi::Completions::Llm.with_prepared_responses([[updated_source, thinking]]) do
        tool =
          described_class.new(
            { artifact_id: artifact.id, instructions: "Update safely" },
            bot_user: bot_user,
            llm: llm_model.to_llm,
            agent_options: {
              "update_algorithm" => "full",
            },
            context: DiscourseAi::Agents::BotContext.new(messages: [], post: post),
          )

        result = tool.invoke {}
      end

      expect(result[:status]).to eq("success")
      expect(artifact.versions.order(:version_number).last.html).to eq("<div>Updated safely</div>")
      expect(tool.custom_raw).not_to include(
        thinking.provider_info_for(:gemini_interactions)[:steps].first[:signature],
      )
    end

    it "correctly updates artifact using section markers" do
      responses = [<<~TXT.strip]
        [HTML]
        <div>Updated</div>
        [/HTML]
        [CSS]
        .test { color: red; }
        [/CSS]
        [JavaScript]
        console.log('updated');
        console.log('world');
        console.log('updated2');
        [/JavaScript]
      TXT

      tool = nil

      DiscourseAi::Completions::Llm.with_prepared_responses(responses) do
        tool =
          described_class.new(
            {
              artifact_id: artifact.id,
              instructions: "Change the text to Updated and color to red",
            },
            bot_user: bot_user,
            llm: llm_model.to_llm,
            agent_options: {
              "update_algorithm" => "full",
            },
            context: DiscourseAi::Agents::BotContext.new(messages: [], post: post),
          )

        result = tool.invoke {}
        expect(result[:status]).to eq("success")
      end

      version = artifact.versions.order(:version_number).last
      expect(version.html).to eq("<div>Updated</div>")
      expect(version.css).to eq(".test { color: red; }")
      expect(version.js).to eq(<<~JS.strip)
        console.log('updated');
        console.log('world');
        console.log('updated2');
      JS

      expect(tool.custom_raw).to include("Change Description")
      expect(tool.custom_raw).to include("[details='View Changes']")
      expect(tool.custom_raw).to include("### HTML Changes")
      expect(tool.custom_raw).to include("### CSS Changes")
      expect(tool.custom_raw).to include("### JS Changes")
      expect(tool.custom_raw).to include(
        %([ai-artifact id="#{artifact.id}" version="#{version.version_number}"]),
      )
    end

    it "handles partial updates with only some sections" do
      responses = [<<~TXT.strip]
        [JavaScript]
        console.log('updated');
        console.log('world');
        console.log('hello');
        [/JavaScript]
      TXT

      tool = nil

      DiscourseAi::Completions::Llm.with_prepared_responses(responses) do
        tool =
          described_class.new(
            { artifact_id: artifact.id, instructions: "Update only JavaScript" },
            bot_user: bot_user,
            llm: llm_model.to_llm,
            agent_options: {
              "update_algorithm" => "full",
            },
            context: DiscourseAi::Agents::BotContext.new(messages: [], post: post),
          )

        result = tool.invoke {}
        expect(result[:status]).to eq("success")
      end

      version = artifact.versions.order(:version_number).last
      expect(version.html).to eq("<div>Original</div>")
      expect(version.css).to eq(".test { color: blue; }")
      expect(version.js).to eq(
        "console.log('updated');\nconsole.log('world');\nconsole.log('hello');",
      )
    end

    it "handles invalid section format" do
      responses = ["Invalid format without proper section markers"]

      DiscourseAi::Completions::Llm.with_prepared_responses(responses) do
        tool =
          described_class.new(
            { artifact_id: artifact.id, instructions: "Invalid update" },
            bot_user: bot_user,
            llm: llm_model.to_llm,
            context: DiscourseAi::Agents::BotContext.new(messages: [], post: post),
          )

        result = tool.invoke {}
        expect(result[:status]).to eq("success") # The strategy will just keep original content
      end
    end

    it "handles invalid artifact ID" do
      tool =
        described_class.new(
          { artifact_id: -1, instructions: "Update something" },
          bot_user: bot_user,
          llm: llm_model.to_llm,
          context: DiscourseAi::Agents::BotContext.new(messages: [], post: post),
        )

      result = tool.invoke {}
      expect(result[:status]).to eq("error")
      expect(result[:error]).to eq("Artifact not found")
    end

    it "preserves unchanged sections in the diff output" do
      responses = [<<~TXT.strip]
        [HTML]
        <div>Updated</div>
        [/HTML]
      TXT

      tool = nil

      DiscourseAi::Completions::Llm.with_prepared_responses(responses) do
        tool =
          described_class.new(
            { artifact_id: artifact.id, instructions: "Just update the HTML" },
            bot_user: bot_user,
            llm: llm_model.to_llm,
            agent_options: {
              "update_algorithm" => "full",
            },
            context: DiscourseAi::Agents::BotContext.new(messages: [], post: post),
          )

        tool.invoke {}
      end

      version = artifact.versions.order(:version_number).last
      expect(version.css).to eq(artifact.css)
      expect(version.js).to eq(artifact.js)
      expect(tool.custom_raw).to include("### HTML Changes")
      expect(tool.custom_raw).not_to include("### CSS Changes")
      expect(tool.custom_raw).not_to include("### JavaScript Changes")
    end

    it "falls back when diff rendering exceeds the comparison budget" do
      responses = [<<~TXT.strip]
        [HTML]
        <div>Updated</div>
        [/HTML]
      TXT

      ONPDiff
        .any_instance
        .stubs(:diff)
        .raises(
          ONPDiff::DiffLimitExceeded.new(
            comparisons_used: 1,
            comparison_budget: 0,
            left_size: 1,
            right_size: 1,
          ),
        )

      tool = nil

      DiscourseAi::Completions::Llm.with_prepared_responses(responses) do
        tool =
          described_class.new(
            { artifact_id: artifact.id, instructions: "Just update the HTML" },
            bot_user: bot_user,
            llm: llm_model.to_llm,
            agent_options: {
              "update_algorithm" => "full",
            },
            context: DiscourseAi::Agents::BotContext.new(messages: [], post: post),
          )

        result = tool.invoke {}
        expect(result[:status]).to eq("success")
      end

      expect(tool.custom_raw).to include(I18n.t("errors.diff_too_complex"))
    end

    it "handles updates to specific versions" do
      # Create first version
      responses = [<<~TXT.strip]
        [HTML]
        <div>Version 1</div>
        [/HTML]
      TXT

      DiscourseAi::Completions::Llm.with_prepared_responses(responses) do
        described_class
          .new(
            { artifact_id: artifact.id, instructions: "Update to version 1" },
            bot_user: bot_user,
            llm: llm_model.to_llm,
            agent_options: {
              "update_algorithm" => "full",
            },
            context: DiscourseAi::Agents::BotContext.new(messages: [], post: post),
          )
          .invoke {}
      end

      first_version = artifact.versions.order(:version_number).last

      responses = [<<~TXT.strip]
        [HTML]
        <div>Updated from version 1</div>
        [/HTML]
      TXT

      DiscourseAi::Completions::Llm.with_prepared_responses(responses) do
        tool =
          described_class.new(
            {
              artifact_id: artifact.id,
              version: first_version.version_number,
              instructions: "Update from version 1",
            },
            bot_user: bot_user,
            llm: llm_model.to_llm,
            agent_options: {
              "update_algorithm" => "full",
            },
            context: DiscourseAi::Agents::BotContext.new(messages: [], post: post),
          )

        result = tool.invoke {}
        expect(result[:status]).to eq("success")
      end

      latest_version = artifact.versions.order(:version_number).last
      expect(latest_version.html).to eq("<div>Updated from version 1</div>")
    end
  end

  it "correctly updates artifact using diff strategy (partial diff)" do
    responses = [<<~TXT.strip]

    [HTML]
    nonsense
    <<<<<<< SEARCH
    <div>Original</div>
    =======
    <div>Updated</div>
    >>>>>>> REPLACE
    garbage llm injects
    [/HTML]

    [CSS]
    garbage llm injects
    <<<<<<< SEARCH
    .test { color: blue; }
    =======
    .test { color: red; }
    >>>>>>> REPLACE
    nonsense
    [/CSS]

    [JavaScript]
    no changes
    [/JavaScript]

    LLMs like to say nonsense that we can ignore here as well
  TXT

    tool = nil

    DiscourseAi::Completions::Llm.with_prepared_responses(responses) do
      tool =
        described_class.new(
          { artifact_id: artifact.id, instructions: "Change the text to Updated and color to red" },
          bot_user: bot_user,
          llm: llm_model.to_llm,
          context: DiscourseAi::Agents::BotContext.new(messages: [], post: post),
          agent_options: {
            "update_algorithm" => "diff",
          },
        )

      result = tool.invoke {}
      expect(result[:status]).to eq("success")
    end

    version = artifact.versions.order(:version_number).last
    expect(version.html).to eq("<div>Updated</div>")
    expect(version.css).to eq(".test { color: red; }")
    expect(version.js).to eq(<<~JS.strip)
    console.log('original');
    console.log('world');
    console.log('hello');
  JS

    expect(tool.custom_raw).to include("Change Description")
    expect(tool.custom_raw).to include("[details='View Changes']")
    expect(tool.custom_raw).to include("### HTML Changes")
    expect(tool.custom_raw).to include("### CSS Changes")
    expect(tool.custom_raw).to include(
      %([ai-artifact id="#{artifact.id}" version="#{version.version_number}"]),
    )
  end

  it "correctly updates artifact using diff strategy" do
    responses = [<<~TXT.strip]

    [HTML]
    <<<<<<< SEARCH
    <div>Original</div>
    =======
    <div>Updated</div>
    >>>>>>> REPLACE
    [/HTML]

    [CSS]
    <<<<<<< SEARCH
    .test { color: blue; }
    =======
    .test { color: red; }
    >>>>>>> REPLACE
    [/CSS]

    [JavaScript]
    <<<<<<< SEARCH
    console.log('original');
    console.log('world');
    console.log('hello');
    =======
    console.log('updated');
    console.log('world');
    console.log('updated sam');
    >>>>>>> REPLACE
    [/JavaScript]

    LLMs like to say nonsense that we can ignore here
  TXT

    tool = nil

    DiscourseAi::Completions::Llm.with_prepared_responses(responses) do
      tool =
        described_class.new(
          { artifact_id: artifact.id, instructions: "Change the text to Updated and color to red" },
          bot_user: bot_user,
          llm: llm_model.to_llm,
          context: DiscourseAi::Agents::BotContext.new(messages: [], post: post),
          agent_options: {
            "update_algorithm" => "diff",
          },
        )

      result = tool.invoke {}
      expect(result[:status]).to eq("success")
    end

    version = artifact.versions.order(:version_number).last
    expect(version.html).to eq("<div>Updated</div>")
    expect(version.css).to eq(".test { color: red; }")
    expect(version.js).to eq(<<~JS.strip)
    console.log('updated');
    console.log('world');
    console.log('updated sam');
  JS

    expect(tool.custom_raw).to include("Change Description")
    expect(tool.custom_raw).to include("[details='View Changes']")
    expect(tool.custom_raw).to include("### HTML Changes")
    expect(tool.custom_raw).to include("### CSS Changes")
    expect(tool.custom_raw).to include("### JS Changes")
    expect(tool.custom_raw).to include(
      %([ai-artifact id="#{artifact.id}" version="#{version.version_number}"]),
    )
  end
end
