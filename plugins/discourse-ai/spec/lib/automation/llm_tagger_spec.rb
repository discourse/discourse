# frozen_string_literal: true

RSpec.describe DiscourseAi::Automation::LlmTagger do
  fab!(:user)
  fab!(:topic) { Fabricate(:topic, user: user) }
  fab!(:post) { Fabricate(:post, topic: topic, user: user, post_number: 1) }
  fab!(:ai_agent)
  fab!(:llm_model)

  before do
    enable_current_plugin
    SiteSetting.tagging_enabled = true
    ai_agent.update!(default_llm: llm_model)

    Fabricate(:tag, name: "bug")
    Fabricate(:tag, name: "feature")
    Fabricate(:tag, name: "question")
  end

  describe "stalled_topic trigger" do
    let(:automation) { Fabricate(:automation, script: "llm_tagger", enabled: true) }

    before do
      automation.fields.create!(
        component: "choices",
        name: "tagger_agent",
        metadata: {
          value: ai_agent.id,
        },
        target: "script",
      )
      automation.fields.create!(
        component: "tags",
        name: "available_tags",
        metadata: {
          value: %w[bug feature question],
        },
        target: "script",
      )
    end

    it "resolves post from topic context and applies tags" do
      mock_response = { "tags" => ["bug"], "confidence" => 90 }.to_json

      DiscourseAi::Completions::Llm.with_prepared_responses([mock_response]) do
        automation.running_in_background!
        automation.trigger!(
          "kind" => DiscourseAutomation::Triggers::STALLED_TOPIC,
          "topic" => topic,
          "placeholders" => {
            "topic_url" => topic.url,
          },
        )
      end

      expect(topic.reload.tags.map(&:name)).to include("bug")
    end
  end

  describe ".handle" do
    let(:available_tags) { %w[bug feature question] }

    before do
      Tag.find_by(name: "bug")&.update!(public_topic_count: 5)
      Tag.find_by(name: "feature")&.update!(public_topic_count: 3)
      Tag.find_by(name: "question")&.update!(public_topic_count: 1)
    end

    it "processes a post and applies appropriate tags without bumping the topic" do
      mock_response = { "tags" => ["bug"], "confidence" => 90 }.to_json
      bumped_at = topic.bumped_at

      DiscourseAi::Completions::Llm.with_prepared_responses([mock_response]) do
        described_class.handle(
          post: post,
          tagger_agent_id: ai_agent.id,
          available_tags: available_tags,
          confidence_threshold: 70,
          max_tags: 3,
          max_post_tokens: 4000,
          allow_restricted_tags: false,
          max_posts_for_context: 5,
        )
      end

      expect(topic.reload.tags.map(&:name)).to include("bug")
      expect(topic.bumped_at).to eq_time(bumped_at)
    end

    it "includes document uploads independently from image uploads" do
      ai_agent.update!(vision_enabled: false)
      llm_model.update!(allowed_attachment_types: ["txt"])
      SiteSetting.authorized_extensions = "*"
      image_upload = Fabricate(:image_upload, posts: [post])
      document_upload = Fabricate(:upload, original_filename: "notes.txt", extension: "txt")
      UploadReference.create!(target: post, upload: document_upload)

      mock_response = { "tags" => ["bug"], "confidence" => 90 }.to_json

      DiscourseAi::Completions::Llm.with_prepared_responses([mock_response]) do
        described_class.handle(
          post: post.reload,
          tagger_agent_id: ai_agent.id,
          available_tags: available_tags,
          confidence_threshold: 70,
          max_tags: 3,
          max_post_tokens: 4000,
          allow_restricted_tags: false,
          max_posts_for_context: 5,
        )

        tagger_prompt = DiscourseAi::Completions::Llm.prompts.last
        content = tagger_prompt.messages.last[:content]

        expect(content).to include({ upload_id: document_upload.id })
        expect(content).not_to include({ upload_id: image_upload.id })
      end
    end

    it "respects confidence threshold" do
      mock_response = { "tags" => ["bug"], "confidence" => 50 }.to_json

      DiscourseAi::Completions::Llm.with_prepared_responses([mock_response]) do
        described_class.handle(
          post: post,
          tagger_agent_id: ai_agent.id,
          available_tags: available_tags,
          confidence_threshold: 70,
          max_tags: 3,
          max_post_tokens: 4000,
          allow_restricted_tags: false,
          max_posts_for_context: 5,
        )
      end

      expect(topic.reload.tags).to be_empty
    end

    it "filters out invalid tags" do
      mock_response = { "tags" => %w[bug invalid_tag], "confidence" => 90 }.to_json

      DiscourseAi::Completions::Llm.with_prepared_responses([mock_response]) do
        described_class.handle(
          post: post,
          tagger_agent_id: ai_agent.id,
          available_tags: available_tags,
          confidence_threshold: 70,
          max_tags: 3,
          max_post_tokens: 4000,
          allow_restricted_tags: false,
          max_posts_for_context: 5,
        )
      end

      tags = topic.reload.tags.map(&:name)
      expect(tags).to include("bug")
      expect(tags).not_to include("invalid_tag")
    end

    it "respects max tags limit" do
      mock_response = { "tags" => %w[bug feature question extra], "confidence" => 90 }.to_json

      DiscourseAi::Completions::Llm.with_prepared_responses([mock_response]) do
        described_class.handle(
          post: post,
          tagger_agent_id: ai_agent.id,
          available_tags: available_tags,
          confidence_threshold: 70,
          max_tags: 2,
          max_post_tokens: 4000,
        )
      end

      expect(topic.reload.tags.count).to eq(2)
    end

    it "handles malformed JSON gracefully" do
      allow(Rails.logger).to receive(:warn)

      DiscourseAi::Completions::Llm.with_prepared_responses(["invalid json"]) do
        described_class.handle(
          post: post,
          tagger_agent_id: ai_agent.id,
          available_tags: available_tags,
          confidence_threshold: 70,
          max_tags: 3,
          max_post_tokens: 4000,
          allow_restricted_tags: false,
          max_posts_for_context: 5,
        )
      end

      expect(Rails.logger).to have_received(:warn).with(/Failed to parse JSON response/)
      expect(topic.reload.tags).to be_empty
    end

    describe "discover mode" do
      it "processes a post using discover mode with all site tags" do
        mock_response = { "tags" => ["feature"], "confidence" => 80 }.to_json

        DiscourseAi::Completions::Llm.with_prepared_responses([mock_response]) do
          described_class.handle(
            post: post,
            tagger_agent_id: ai_agent.id,
            tag_mode: "discover",
            available_tags: [],
            confidence_threshold: 70,
            max_tags: 3,
            max_post_tokens: 4000,
            allow_restricted_tags: false,
          )
        end

        expect(topic.reload.tags.map(&:name)).to include("feature")
      end

      it "validates against all site tags in discover mode" do
        # Create an additional tag that's not in manual list
        Fabricate(:tag, name: "discovery", public_topic_count: 2)

        mock_response = { "tags" => ["discovery"], "confidence" => 80 }.to_json

        DiscourseAi::Completions::Llm.with_prepared_responses([mock_response]) do
          described_class.handle(
            post: post,
            tagger_agent_id: ai_agent.id,
            tag_mode: "discover",
            available_tags: %w[bug feature], # discovery tag not in this list
            confidence_threshold: 70,
            max_tags: 3,
            max_post_tokens: 4000,
            allow_restricted_tags: false,
          )
        end

        expect(topic.reload.tags.map(&:name)).to include("discovery")
      end

      it "filters out invalid tags in discover mode" do
        mock_response = { "tags" => %w[feature nonexistent_tag], "confidence" => 80 }.to_json

        DiscourseAi::Completions::Llm.with_prepared_responses([mock_response]) do
          described_class.handle(
            post: post,
            tagger_agent_id: ai_agent.id,
            tag_mode: "discover",
            available_tags: [],
            confidence_threshold: 70,
            max_tags: 3,
            max_post_tokens: 4000,
            allow_restricted_tags: false,
          )
        end

        tags = topic.reload.tags.map(&:name)
        expect(tags).to include("feature")
        expect(tags).not_to include("nonexistent_tag")
      end

      it "handles cache errors in discover mode" do
        allow(Rails.cache).to receive(:fetch).and_raise(StandardError.new("Cache error"))
        allow(Rails.logger).to receive(:warn)

        mock_response = { "tags" => ["bug"], "confidence" => 80 }.to_json

        DiscourseAi::Completions::Llm.with_prepared_responses([mock_response]) do
          described_class.handle(
            post: post,
            tagger_agent_id: ai_agent.id,
            tag_mode: "discover",
            available_tags: [],
            confidence_threshold: 70,
            max_tags: 3,
            max_post_tokens: 4000,
            allow_restricted_tags: false,
          )
        end

        expect(Rails.logger).to have_received(:warn).with(/Cache failed.*using direct query/)
        expect(topic.reload.tags.map(&:name)).to include("bug")
      end

      context "with restricted tags" do
        fab!(:staff_group) { Group.find(Group::AUTO_GROUPS[:staff]) }
        fab!(:restricted_tag_group) { Fabricate(:tag_group, name: "Staff Only Tags") }
        fab!(:restricted_tag) { Fabricate(:tag, name: "restricted") }

        before do
          restricted_tag_group.tags = [restricted_tag]
          restricted_tag_group.save!

          restricted_tag_group.permissions = [
            [staff_group, TagGroupPermission.permission_types[:full]],
          ]
          restricted_tag_group.save!
        end

        it "excludes restricted tags when allow_restricted_tags is false" do
          mock_response = { "tags" => ["restricted"], "confidence" => 80 }.to_json

          DiscourseAi::Completions::Llm.with_prepared_responses([mock_response]) do
            described_class.handle(
              post: post,
              tagger_agent_id: ai_agent.id,
              tag_mode: "discover",
              available_tags: [],
              confidence_threshold: 70,
              max_tags: 3,
              max_post_tokens: 4000,
              allow_restricted_tags: false,
            )
          end

          expect(topic.reload.tags.map(&:name)).not_to include("restricted")
        end

        it "includes restricted tags when allow_restricted_tags is true" do
          mock_response = { "tags" => ["restricted"], "confidence" => 80 }.to_json

          DiscourseAi::Completions::Llm.with_prepared_responses([mock_response]) do
            described_class.handle(
              post: post,
              tagger_agent_id: ai_agent.id,
              tag_mode: "discover",
              available_tags: [],
              confidence_threshold: 70,
              max_tags: 3,
              max_post_tokens: 4000,
              allow_restricted_tags: true,
              max_posts_for_context: 5,
            )
          end

          expect(topic.reload.tags.map(&:name)).to include("restricted")
        end

        context "when a tag group is readable by everyone but only staff can use it" do
          fab!(:everyone_group) { Group.find(Group::AUTO_GROUPS[:everyone]) }
          fab!(:staff_only_tag) { Fabricate(:tag, name: "staff-only") }

          before do
            restricted_tag_group.tags = [restricted_tag, staff_only_tag]
            restricted_tag_group.permissions = [
              [everyone_group, TagGroupPermission.permission_types[:readonly]],
              [staff_group, TagGroupPermission.permission_types[:full]],
            ]
            restricted_tag_group.save!
            Rails.cache.delete("discourse_ai_visible_tag_names")
          end

          def apply_suggested_tag(post)
            mock_response = { "tags" => ["staff-only"], "confidence" => 90 }.to_json

            DiscourseAi::Completions::Llm.with_prepared_responses([mock_response]) do
              described_class.handle(
                post: post,
                tagger_agent_id: ai_agent.id,
                tag_mode: "discover",
                available_tags: [],
                confidence_threshold: 70,
                max_tags: 3,
                max_post_tokens: 4000,
                allow_restricted_tags: false,
                max_posts_for_context: 5,
              )
            end
          end

          it "applies the tag only when the author is allowed to use it" do
            apply_suggested_tag(post)
            expect(topic.reload.tags.map(&:name)).not_to include("staff-only")

            user.grant_moderation!
            apply_suggested_tag(post.reload)
            expect(topic.reload.tags.map(&:name)).to include("staff-only")
          end
        end
      end
    end

    describe "tag mode selection" do
      it "uses manual mode by default" do
        mock_response = { "tags" => ["bug"], "confidence" => 80 }.to_json

        DiscourseAi::Completions::Llm.with_prepared_responses([mock_response]) do
          described_class.handle(
            post: post,
            tagger_agent_id: ai_agent.id,
            available_tags: available_tags,
            confidence_threshold: 70,
            max_tags: 3,
            max_post_tokens: 4000,
          )
        end

        expect(topic.reload.tags.map(&:name)).to include("bug")
      end

      it "skips processing when manual mode has no available tags" do
        described_class.handle(
          post: post,
          tagger_agent_id: ai_agent.id,
          tag_mode: "manual",
          available_tags: [],
          confidence_threshold: 70,
          max_tags: 3,
          max_post_tokens: 4000,
          allow_restricted_tags: false,
          max_posts_for_context: 5,
        )

        expect(topic.reload.tags).to be_empty
      end
    end

    describe "multi-post context" do
      let!(:reply_post1) do
        Fabricate(
          :post,
          topic: topic,
          user: user,
          post_number: 2,
          raw: "This is about features and performance",
        )
      end
      let!(:reply_post2) do
        Fabricate(
          :post,
          topic: topic,
          user: user,
          post_number: 3,
          raw: "Definitely a bug report here",
        )
      end

      it "includes multiple posts for context when max_posts_for_context > 1" do
        mock_response = { "tags" => %w[bug feature], "confidence" => 90 }.to_json

        DiscourseAi::Completions::Llm.with_prepared_responses([mock_response]) do
          described_class.handle(
            post: post,
            tagger_agent_id: ai_agent.id,
            available_tags: available_tags,
            confidence_threshold: 70,
            max_tags: 3,
            max_post_tokens: 4000,
            allow_restricted_tags: false,
            max_posts_for_context: 3,
          )
        end

        expect(topic.reload.tags.map(&:name)).to include("bug", "feature")
      end

      it "limits context to max_posts_for_context setting" do
        mock_response = { "tags" => ["question"], "confidence" => 80 }.to_json

        DiscourseAi::Completions::Llm.with_prepared_responses([mock_response]) do
          described_class.handle(
            post: post,
            tagger_agent_id: ai_agent.id,
            available_tags: available_tags,
            confidence_threshold: 70,
            max_tags: 3,
            max_post_tokens: 4000,
            allow_restricted_tags: false,
            max_posts_for_context: 1,
          )
        end

        expect(topic.reload.tags.map(&:name)).to include("question")
      end
    end

    describe "with system posts" do
      fab!(:system_topic) { Fabricate(:topic, user: Discourse.system_user) }
      fab!(:system_post) do
        Fabricate(:post, topic: system_topic, user: Discourse.system_user, post_number: 1)
      end

      it "can process posts from system users when automation has allow_system_posts enabled" do
        mock_response = { "tags" => ["bug"], "confidence" => 90 }.to_json

        DiscourseAi::Completions::Llm.with_prepared_responses([mock_response]) do
          described_class.handle(
            post: system_post,
            tagger_agent_id: ai_agent.id,
            available_tags: available_tags,
            confidence_threshold: 70,
            max_tags: 3,
            max_post_tokens: 4000,
            allow_restricted_tags: false,
            max_posts_for_context: 5,
          )
        end

        expect(system_topic.reload.tags.map(&:name)).to include("bug")
      end
    end
  end
end
