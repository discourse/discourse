# frozen_string_literal: true

describe DiscourseAi::Translation::BaseTranslator do
  let!(:agent) do
    AiAgent.find(DiscourseAi::Agents::Agent.system_agents[DiscourseAi::Agents::PostRawTranslator])
  end

  before do
    enable_current_plugin
    assign_fake_provider_to(:ai_default_llm_model)
    SiteSetting.ai_translation_enabled = true
  end

  describe ".translate" do
    let(:text) { "cats are great" }
    let(:target_locale) { "de" }
    let(:content_description) { "A tag about cats" }
    let(:llm_response) { "hur dur hur dur!" }

    fab!(:post)
    fab!(:topic) { post.topic }

    it "sends unescaped content, post context, and the output limit to the model" do
      text = "List<string> and ?a=1&b=2"
      llm_model = Fabricate(:fake_model, max_output_tokens: 256)
      translator =
        DiscourseAi::Translation::PostRawTranslator.new(
          text:,
          target_locale:,
          content_description:,
          post:,
          topic:,
          llm_model:,
        )

      DiscourseAi::Completions::Llm.with_prepared_responses(
        [llm_response],
      ) do |_, _, prompts, options|
        translator.translate
        prompt = prompts.last

        expect(prompt.system_message_text).to eq(agent.system_prompt)
        expect(prompt.messages.last).to eq(
          type: :user,
          content: JSON.generate(content: text, target_locale:, content_description:),
        )
        expect([prompt.post_id, prompt.topic_id]).to eq([post.id, topic.id])
        expect(options.last[:max_tokens]).to eq(llm_model.max_output_tokens)
      end
    end

    it "fits a post by token count without charging descriptive context to the output budget" do
      llm_model = Fabricate(:fake_model, max_output_tokens: 256)
      source = "hello world " * 30
      translator =
        DiscourseAi::Translation::PostRawTranslator.new(
          text: source,
          target_locale:,
          content_description: "Background context " * 100,
          llm_model:,
        )

      DiscourseAi::Completions::Llm.with_prepared_responses([llm_response]) do |_, _, prompts|
        expect(translator.translate).to eq(llm_response)
        expect(JSON.parse(prompts.last.messages.last[:content])["content"]).to eq(source)
      end
    end

    it "reserves output headroom and preserves all source text across requests" do
      llm_model = Fabricate(:fake_model, max_output_tokens: 128)
      source = "猫と犬が好きです。" * 40
      translator =
        DiscourseAi::Translation::PostRawTranslator.new(text: source, target_locale:, llm_model:)

      DiscourseAi::Completions::Llm.with_prepared_responses(
        Array.new(40, "translated"),
      ) do |_, _, prompts|
        result = translator.translate
        chunks = prompts.map { |prompt| JSON.parse(prompt.messages.last[:content])["content"] }

        expect(result).to eq("translated" * chunks.size)
        expect(chunks.join).to eq(source)
        expect(chunks.map { |chunk| llm_model.tokenizer_class.size(chunk) }).to all(be <= 64)
      end
    end

    it "accounts for the system prompt, examples, and content description" do
      agent.update!(thinking_effort: nil)
      allow(agent.class_instance).to receive(:compression_threshold).and_return(nil)
      llm_model = Fabricate(:fake_model, max_output_tokens: 8192, max_prompt_tokens: 4096)
      source = "hello world " * 3000
      translator =
        DiscourseAi::Translation::PostRawTranslator.new(
          text: source,
          target_locale:,
          content_description: "A long description " * 100,
          llm_model:,
        )

      DiscourseAi::Completions::Llm.with_prepared_responses(
        Array.new(40, "translated"),
      ) do |_, _, prompts, options|
        translator.translate
        chunks = prompts.map { |prompt| JSON.parse(prompt.messages.last[:content])["content"] }

        expect(chunks.join).to eq(source)
        request_tokens =
          prompts
            .zip(options)
            .map do |prompt, option|
              prompt.messages.sum { |message| llm_model.tokenizer_class.size(message[:content]) } +
                option[:max_tokens]
            end
        expect(request_tokens).to all(be <= llm_model.max_prompt_tokens)
      end
    end

    it "bounds output by the agent work allowance when the model has no output limit" do
      agent.update!(thinking_effort: nil)
      llm_model = Fabricate(:fake_model, max_output_tokens: nil, max_prompt_tokens: 8192)
      translator =
        DiscourseAi::Translation::PostRawTranslator.new(text:, target_locale:, llm_model:)

      DiscourseAi::Completions::Llm.with_prepared_responses([llm_response]) do |_, _, _, options|
        expect(translator.translate).to eq(llm_response)
        expect(options.last[:max_tokens]).to eq(2500)
        expect(options.last[:max_response_tokens]).to eq(2500)
      end
    end

    it "offers the agent's tools without forcing them, so each chunk takes one request" do
      custom_agent = Fabricate(:ai_agent, tools: [["Time", {}, true]])
      SiteSetting.ai_translation_post_raw_translator_agent = custom_agent.id

      DiscourseAi::Completions::Llm.with_prepared_responses([llm_response]) do |_, _, prompts|
        expect(
          DiscourseAi::Translation::PostRawTranslator.new(text:, target_locale:).translate,
        ).to eq(llm_response)
        expect(prompts.first.tools.map(&:name)).to include("time")
        expect(prompts.first.tool_choice).to be_nil
      end
    end

    it "strips control characters from the model response but keeps newlines" do
      DiscourseAi::Completions::Llm.with_prepared_responses(["hur\u001Cdur \u001Ehur\ndur!"]) do
        expect(
          DiscourseAi::Translation::PostRawTranslator.new(text:, target_locale:).translate,
        ).to eq "hurdur hur\ndur!"
      end
    end

    describe "markup validation" do
      let(:text) do
        "My cat ![cat|690x388](upload://cat.jpeg)\n\n[details=More]\nShe is great\n[/details]"
      end
      let(:valid) do
        "Meine Katze ![Katze|690x388](upload://cat.jpeg)\n\n[details=Mehr]\nSie ist toll\n[/details]"
      end
      let(:without_image) { "Meine Katze\n\n[details=Mehr]\nSie ist toll\n[/details]" }

      def translator(klass = DiscourseAi::Translation::PostRawTranslator, **args)
        klass.new(text:, target_locale:, post:, **args)
      end

      it "does not retry a translation that keeps the markup" do
        DiscourseAi::Completions::Llm.with_prepared_responses([valid, "unused"]) do |_, _, prompts|
          expect(translator.translate).to eq(valid)
          expect(prompts.size).to eq(1)
        end
      end

      it "asks again with the failures listed in the request and uses the corrected translation" do
        DiscourseAi::Completions::Llm.with_prepared_responses(
          [without_image, valid],
        ) do |_, _, prompts|
          expect(translator.translate).to eq(valid)
          expect(prompts.size).to eq(2)

          first, second = prompts.map(&:messages)
          expect(first.last).to eq(
            type: :user,
            content: JSON.generate(content: text, target_locale:),
          )
          expect(second.size).to eq(first.size)
          expect(second.last).to eq(
            type: :user,
            content:
              JSON.generate(
                content: text,
                target_locale:,
                markup_errors_in_previous_translation: [
                  "image upload://cat.jpeg: expected 1, found 0",
                ],
              ),
          )
        end
      end

      it "keeps the first translation when the retry only fixes some of the failures" do
        first = "Meine Katze\n\nSie ist toll"
        retried = "Meine Katze ![Katze|690x388](upload://cat.jpeg)\n\nSie ist toll"

        DiscourseAi::Completions::Llm.with_prepared_responses([first, retried]) do
          expect(translator.translate).to eq(first)
        end
      end

      it "retries only once and keeps the first translation when the retry is no better" do
        SiteSetting.ai_translation_verbose_logs = true
        fake_logger = FakeLogger.new
        Rails.logger.broadcast_to(fake_logger)
        retried = "Meine Katze ![Katze|690x388](upload://cat.jpeg)\n\nSie ist toll"

        DiscourseAi::Completions::Llm.with_prepared_responses(
          [without_image, retried, "unused"],
        ) do |_, _, prompts|
          expect(translator.translate).to eq(without_image)
          expect(prompts.size).to eq(2)
        end

        expect(fake_logger.warnings.last).to include(
          "Translation of post #{post.id} to de still fails validation after retry",
          "BBCode tag [/details]: expected 1, found 0",
        )
      ensure
        Rails.logger.stop_broadcasting_to(fake_logger)
      end

      it "keeps the first translation when the retry comes back empty" do
        DiscourseAi::Completions::Llm.with_prepared_responses([without_image, ""]) do
          expect(translator.translate).to eq(without_image)
        end
      end

      it "validates each chunk against its own source" do
        llm_model = Fabricate(:fake_model, max_output_tokens: 128)
        text = "![a](upload://one.png) #{"cats are great. " * 30}![b](upload://two.png)"

        DiscourseAi::Completions::Llm.with_prepared_responses(
          Array.new(40, "Katzen sind toll. "),
        ) do |_, _, prompts|
          DiscourseAi::Translation::PostRawTranslator.new(
            text:,
            target_locale:,
            llm_model:,
          ).translate

          reported =
            prompts.filter_map do |prompt|
              JSON.parse(prompt.messages.last[:content])["markup_errors_in_previous_translation"]
            end

          expect(prompts.size).to be > 4
          expect(reported).to eq(
            [
              ["image upload://one.png: expected 1, found 0"],
              ["image upload://two.png: expected 1, found 0"],
            ],
          )
        end
      end

      it "skips the retry when it would not fit the context without compression" do
        agent.update!(thinking_effort: nil)
        allow(agent.class_instance).to receive(:compression_threshold).and_return(nil)
        llm_model = Fabricate(:fake_model, max_output_tokens: 8192, max_prompt_tokens: 4096)
        text = "![a](upload://one.png) #{"hello world " * 3000}"

        DiscourseAi::Completions::Llm.with_prepared_responses(
          Array.new(40, "translated"),
        ) do |_, _, prompts|
          DiscourseAi::Translation::PostRawTranslator.new(
            text:,
            target_locale:,
            llm_model:,
          ).translate
          chunks = prompts.map { |prompt| JSON.parse(prompt.messages.last[:content])["content"] }

          expect(chunks.join).to eq(text)
        end
      end

      it "does not validate plain text translators" do
        DiscourseAi::Completions::Llm.with_prepared_responses(
          [without_image, "unused"],
        ) do |_, _, prompts|
          expect(translator(DiscourseAi::Translation::ShortTextTranslator).translate).to eq(
            without_image,
          )
          expect(prompts.size).to eq(1)
        end
      end
    end
  end
end
