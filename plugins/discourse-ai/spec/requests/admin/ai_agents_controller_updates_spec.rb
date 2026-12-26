# frozen_string_literal: true

RSpec.describe DiscourseAi::Admin::AiAgentsController do
  fab!(:admin)
  fab!(:admin_2, :admin)
  fab!(:ai_agent)
  fab!(:embedding_definition)
  fab!(:llm_model)

  before do
    enable_current_plugin
    sign_in(admin)
    SiteSetting.ai_embeddings_selected_model = embedding_definition.id
    SiteSetting.ai_embeddings_enabled = true
  end

  describe "PUT #update" do
    it "preserves RAG uploads and indexed content when changing priority" do
      upload = Fabricate(:upload)
      RagDocumentFragment.link_target_and_uploads(ai_agent, [upload.id])
      fragment = Fabricate(:rag_document_fragment, target: ai_agent, upload:)

      expect_not_enqueued_with(job: :digest_rag_upload) do
        put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
            params: {
              ai_agent: {
                priority: true,
              },
            },
            as: :json
      end

      expect(response).to have_http_status(:ok)
      expect(ai_agent.reload.priority).to eq(true)
      expect(ai_agent.uploads.pluck(:id)).to eq([upload.id])
      expect(RagDocumentFragment.exists?(fragment.id)).to eq(true)
      expect(response.parsed_body.dig("ai_agent", "rag_uploads").map { |item| item["id"] }).to eq(
        [upload.id],
      )
    end

    it "reindexes retained RAG uploads when changing chunk settings without an upload list" do
      upload = Fabricate(:upload)
      UploadReference.ensure_exist!(target: ai_agent, upload_ids: [upload.id])

      %i[rag_chunk_tokens rag_chunk_overlap_tokens].each do |setting|
        fragment = Fabricate(:rag_document_fragment, target: ai_agent, upload:)

        expect_enqueued_with(
          job: :digest_rag_upload,
          args: {
            target_id: ai_agent.id,
            target_type: "AiAgent",
            upload_id: upload.id,
          },
        ) do
          put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
              params: {
                ai_agent: {
                  setting => ai_agent.public_send(setting) + 1,
                },
              },
              as: :json
        end

        expect(response).to have_http_status(:ok)
        expect(ai_agent.reload.uploads.pluck(:id)).to eq([upload.id])
        expect(RagDocumentFragment.exists?(fragment.id)).to eq(false)
      end
    end

    context "with indexed RAG uploads" do
      fab!(:indexed_upload, :upload)

      before do
        UploadReference.ensure_exist!(target: ai_agent, upload_ids: [indexed_upload.id])
        fragment = Fabricate(:rag_document_fragment, target: ai_agent, upload: indexed_upload)
        DiscourseAi::Embeddings::Schema.for(RagDocumentFragment).store(
          fragment,
          [0.1] * embedding_definition.dimensions,
          "digest",
        )
      end

      it "does not reindex uploads when saving an unchanged upload list" do
        expect_not_enqueued_with(job: :digest_rag_upload) do
          put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
              params: {
                ai_agent: {
                  rag_uploads: [{ id: indexed_upload.id }],
                },
              },
              as: :json
        end

        expect(response).to have_http_status(:ok)
      end

      it "only indexes newly added uploads" do
        new_upload = Fabricate(:upload)

        put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
            params: {
              ai_agent: {
                rag_uploads: [{ id: indexed_upload.id }, { id: new_upload.id }],
              },
            },
            as: :json

        expect(response).to have_http_status(:ok)
        expect(
          Jobs::DigestRagUpload.jobs.map { |job| job["args"].first["upload_id"] },
        ).to contain_exactly(new_upload.id)
      end

      it "reindexes uploads when the chunk settings change" do
        expect_enqueued_with(
          job: :digest_rag_upload,
          args: {
            target_id: ai_agent.id,
            target_type: "AiAgent",
            upload_id: indexed_upload.id,
          },
        ) do
          put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
              params: {
                ai_agent: {
                  rag_chunk_tokens: ai_agent.rag_chunk_tokens + 1,
                  rag_uploads: [{ id: indexed_upload.id }],
                },
              },
              as: :json
        end

        expect(response).to have_http_status(:ok)
      end
    end

    it "removes RAG uploads and indexed content when the upload list is explicitly cleared" do
      upload = Fabricate(:upload)
      RagDocumentFragment.link_target_and_uploads(ai_agent, [upload.id])
      fragment = Fabricate(:rag_document_fragment, target: ai_agent, upload:)

      put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
          params: {
            ai_agent: {
              rag_uploads: [],
            },
          },
          as: :json

      expect(response).to have_http_status(:ok)
      expect(ai_agent.reload.uploads).to be_empty
      expect(RagDocumentFragment.exists?(fragment.id)).to eq(false)
      expect(response.parsed_body.dig("ai_agent", "rag_uploads")).to eq([])
    end

    it "serializes upload list saves, source refreshes, and promotion on the same agent" do
      agent_id = DiscourseAi::Agents::Agent.system_agents.fetch(DiscourseAi::Agents::General)
      upload = Fabricate(:upload)
      source =
        RagDocumentSource.create!(
          target: AiAgent.find(agent_id),
          url: "https://example.com/kb",
          pending_upload: upload,
        )
      fragment = Fabricate(:rag_document_fragment, target: source.target, upload:)
      DiscourseAi::Embeddings::Schema.for(RagDocumentFragment).store(
        fragment,
        [0.1] * embedding_definition.dimensions,
        "digest",
      )
      save_uploads = -> do
        put "/admin/plugins/discourse-ai/ai-agents/#{agent_id}.json",
            params: {
              ai_agent: {
                rag_uploads: [],
              },
            },
            as: :json
      end

      stub_request(:get, source.url).to_return(
        status: 200,
        headers: {
          "Content-Type" => "text/plain",
        },
        body: "Replacement knowledge",
      )
      refresh = -> { DiscourseAi::Rag::DocumentSourceRefresher.refresh(source.reload) }

      PG.connect(AiAgent.connection.raw_connection.conninfo_hash.compact_blank) do |observer|
        probe = "SELECT id FROM ai_agents WHERE id = $1 FOR UPDATE NOWAIT"
        [save_uploads, refresh, -> { source.promote_pending_upload!(upload) }].each do |operation|
          expect(observer.exec_params(probe, [agent_id]).ntuples).to eq(1)
          AiAgent.transaction(requires_new: true) do
            operation.call
            expect { observer.exec_params(probe, [agent_id]) }.to raise_error(PG::LockNotAvailable)
            raise ActiveRecord::Rollback
          end
        end
      end

      source.promote_pending_upload!(upload)
      save_uploads.call

      expect(response).to have_http_status(:ok)
      expect(source.target.uploads).to include(upload)
      expect(RagDocumentFragment.exists?(fragment.id)).to eq(true)
    end

    context "with a URL source next to a manual upload" do
      fab!(:manual_upload) { Fabricate(:upload, extension: "txt") }

      let(:embedding) { [0.1] * embedding_definition.dimensions }
      let(:agent_url) { "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json" }
      let(:source) { RagDocumentSource.create!(target: ai_agent, url: "https://example.com/kb") }
      let(:manual_fragment) do
        Fabricate(:rag_document_fragment, target: ai_agent, upload: manual_upload)
      end

      before do
        stub_request(:post, embedding_definition.url).to_return(
          status: 200,
          body: JSON.dump(embedding),
        )
        DiscourseAi::Rag::WebPageFetcher.stubs(:fetch).returns(
          not_modified: false,
          url: "https://example.com/kb",
          text: "Knowledge from the URL source.",
          etag: nil,
          last_modified: nil,
        )

        UploadReference.ensure_exist!(target: ai_agent, upload_ids: [manual_upload.id])
        DiscourseAi::Embeddings::Schema.for(RagDocumentFragment).store(
          manual_fragment,
          embedding,
          "digest",
        )
      end

      def digest(upload)
        Jobs::DigestRagUpload.new.execute(
          upload_id: upload.id,
          target_id: ai_agent.id,
          target_type: "AiAgent",
        )
      end

      def refresh_source
        DiscourseAi::Rag::DocumentSourceRefresher.refresh(source)
        source.reload.pending_upload.tap { |upload| digest(upload) }
      end

      def generate_embeddings
        Jobs::GenerateRagEmbeddings.jobs.each do |job|
          Jobs::GenerateRagEmbeddings.new.execute(job["args"].first.symbolize_keys)
        end
        Jobs::GenerateRagEmbeddings.jobs.clear
      end

      it "keeps the manual upload attached after the source is promoted" do
        source_upload = refresh_source
        generate_embeddings
        expect(source.reload.upload_id).to eq(source_upload.id)

        get "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}/edit.json"

        rag_uploads = response.parsed_body.dig("ai_agent", "rag_uploads")
        expect(rag_uploads.map { |upload| upload["id"] }).to eq([manual_upload.id])

        put agent_url,
            params: {
              ai_agent: {
                rag_uploads: rag_uploads.map { |upload| { id: upload["id"] } },
                rag_chunk_tokens: ai_agent.rag_chunk_tokens,
                rag_chunk_overlap_tokens: ai_agent.rag_chunk_overlap_tokens,
              },
            },
            as: :json

        expect(response).to have_http_status(:ok)
        expect(RagDocumentFragment.exists?(manual_fragment.id)).to eq(true)
        expect(ai_agent.reload.uploads.pluck(:id)).to contain_exactly(
          manual_upload.id,
          source_upload.id,
        )
      end

      it "keeps a single pending digest when the agent is saved before indexing starts" do
        DiscourseAi::Rag::DocumentSourceRefresher.refresh(source)
        pending_upload_id = source.reload.pending_upload_id

        put agent_url, params: { ai_agent: { rag_uploads: [{ id: manual_upload.id }] } }, as: :json

        expect(response).to have_http_status(:ok)
        pending_jobs =
          Jobs::DigestRagUpload.jobs.select do |job|
            job["args"].first["upload_id"] == pending_upload_id
          end
        expect(pending_jobs.size).to eq(1)
      end

      it "finishes indexing the source when the agent is saved during a refresh" do
        pending_upload = refresh_source

        put agent_url, params: { ai_agent: { rag_uploads: [{ id: manual_upload.id }] } }, as: :json

        expect(response).to have_http_status(:ok)
        expect(RagDocumentFragment.where(target: ai_agent, upload: pending_upload)).to exist

        generate_embeddings

        expect(source.reload).to have_attributes(
          upload_id: pending_upload.id,
          pending_upload_id: nil,
          indexing_status: "indexed",
        )
      end

      it "queues one digest per upload when a refresh reuses the active upload" do
        source_upload = refresh_source
        generate_embeddings
        expect(refresh_source.id).to eq(source_upload.id)
        expect(source.reload).to have_attributes(
          upload_id: source_upload.id,
          pending_upload_id: source_upload.id,
        )
        Jobs::DigestRagUpload.jobs.clear

        put agent_url,
            params: {
              ai_agent: {
                rag_chunk_tokens: ai_agent.rag_chunk_tokens + 1,
              },
            },
            as: :json

        expect(response).to have_http_status(:ok)
        expect(
          Jobs::DigestRagUpload.jobs.map { |job| job["args"].first["upload_id"] },
        ).to contain_exactly(source_upload.id, manual_upload.id)
      end

      it "digests the source again when the chunk settings change during a refresh" do
        pending_upload = refresh_source

        expect_enqueued_with(job: :digest_rag_upload, args: { upload_id: pending_upload.id }) do
          put agent_url,
              params: {
                ai_agent: {
                  rag_chunk_tokens: ai_agent.rag_chunk_tokens + 1,
                },
              },
              as: :json
        end
        expect(response).to have_http_status(:ok)

        digest(pending_upload)
        generate_embeddings

        expect(source.reload).to have_attributes(
          upload_id: pending_upload.id,
          indexing_status: "indexed",
        )
      end
    end

    it "synchronizes the bot account activation when saving the enabled toggle" do
      bot = ai_agent.create_user!

      [false, true].each do |enabled|
        put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
            params: {
              ai_agent: {
                enabled:,
              },
            }

        expect(response).to have_http_status(:ok)
        expect(ai_agent.reload.enabled).to eq(enabled)
        expect(bot.reload.active).to eq(enabled)
        expect(ai_agent.user_id).to eq(bot.id)
      end
    end

    it "preserves RAG attachments during User API key updates" do
      DiscourseAi::Embeddings.stubs(:enabled?).returns(false)
      chunk_settings = {
        rag_chunk_tokens: ai_agent.rag_chunk_tokens,
        rag_chunk_overlap_tokens: ai_agent.rag_chunk_overlap_tokens,
      }
      upload = Fabricate(:upload)
      source =
        RagDocumentSource.create!(target: ai_agent, url: "https://example.com/docs", upload: upload)
      UploadReference.ensure_exist!(target: ai_agent, upload_ids: [upload.id])
      fragment = Fabricate(:rag_document_fragment, target: ai_agent, upload:)
      key = Fabricate(:user_api_key, user: admin, scopes: [UserApiKeyScope.new(name: "write")])

      put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
          params: {
            ai_agent: {
              name: "UpdatedByUserAPI",
              rag_uploads: [],
              rag_chunk_tokens: chunk_settings[:rag_chunk_tokens] + 1,
              rag_chunk_overlap_tokens: chunk_settings[:rag_chunk_overlap_tokens] + 1,
              rag_document_sources_attributes: [
                { id: source.id, _destroy: true },
                { url: "https://example.com/new" },
              ],
            },
          },
          headers: {
            "User-Api-Key" => key.key,
          }

      expect(response).to have_http_status(:ok)
      expect(ai_agent.reload.name).to eq("UpdatedByUserAPI")
      expect(ai_agent.rag_document_sources.pluck(:id)).to eq([source.id])
      expect(source.reload.upload_id).to eq(upload.id)
      expect(ai_agent.uploads.pluck(:id)).to eq([upload.id])
      expect(RagDocumentFragment.exists?(fragment.id)).to eq(true)
      expect(ai_agent).to have_attributes(chunk_settings)
    end

    context "with scoped api key" do
      it "preserves URL-backed RAG sources during scoped updates" do
        upload = Fabricate(:upload)
        source =
          RagDocumentSource.create!(
            target: ai_agent,
            url: "https://example.com/docs",
            upload: upload,
          )
        other_source = RagDocumentSource.create!(target: ai_agent, url: "https://example.com/other")
        UploadReference.ensure_exist!(target: ai_agent, upload_ids: [upload.id])
        fragment = Fabricate(:rag_document_fragment, target: ai_agent, upload:)
        api_key = Fabricate(:api_key, user: admin, created_by: admin)
        ApiKeyScope.create!(resource: "ai", action: "update_agents", api_key_id: api_key.id)

        put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
            params: {
              ai_agent: {
                name: "UpdatedByAPI",
                rag_document_sources_attributes: [
                  { id: source.id, _destroy: true },
                  {
                    id: other_source.id,
                    url: "https://example.com/changed",
                    refresh_interval_hours: 48,
                  },
                  { url: "https://example.com/new" },
                ],
              },
            },
            headers: {
              "Api-Key" => api_key.key,
              "Api-Username" => admin.username,
            }

        expect(response).to have_http_status(:ok)
        expect(ai_agent.reload.name).to eq("UpdatedByAPI")
        expect(ai_agent.rag_document_sources.pluck(:id)).to contain_exactly(
          source.id,
          other_source.id,
        )
        expect(source.reload.upload_id).to eq(upload.id)
        expect(other_source.reload.url).to eq("https://example.com/other")
        expect(other_source.refresh_interval_hours).to eq(24)
        expect(ai_agent.uploads.pluck(:id)).to eq([upload.id])
        expect(RagDocumentFragment.exists?(fragment.id)).to eq(true)
      end

      it "allows updates with a properly scoped API key while preserving RAG attachments" do
        DiscourseAi::Embeddings.stubs(:enabled?).returns(false)
        chunk_settings = {
          rag_chunk_tokens: ai_agent.rag_chunk_tokens,
          rag_chunk_overlap_tokens: ai_agent.rag_chunk_overlap_tokens,
        }
        upload = Fabricate(:upload)
        UploadReference.ensure_exist!(target: ai_agent, upload_ids: [upload.id])
        fragment = Fabricate(:rag_document_fragment, target: ai_agent, upload:)
        api_key = Fabricate(:api_key, user: admin, created_by: admin)

        scope =
          ApiKeyScope.create!(
            resource: "ai",
            action: "update_agents",
            api_key_id: api_key.id,
            allowed_parameters: {
            },
          )

        put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
            params: {
              ai_agent: {
                name: "UpdatedByAPI",
                description: "Updated via API key",
                rag_uploads: [],
                rag_chunk_tokens: chunk_settings[:rag_chunk_tokens] + 1,
                rag_chunk_overlap_tokens: chunk_settings[:rag_chunk_overlap_tokens] + 1,
              },
            },
            headers: {
              "Api-Key" => api_key.key,
              "Api-Username" => admin.username,
            }

        expect(response).to have_http_status(:ok)
        ai_agent.reload
        expect(ai_agent.name).to eq("UpdatedByAPI")
        expect(ai_agent.description).to eq("Updated via API key")
        expect(ai_agent.uploads.pluck(:id)).to eq([upload.id])
        expect(RagDocumentFragment.exists?(fragment.id)).to eq(true)
        expect(ai_agent).to have_attributes(chunk_settings)

        scope.update!(action: "fake")

        put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
            params: {
              ai_agent: {
                name: "UpdatedByAPI 2",
                description: "Updated via API key",
              },
            },
            headers: {
              "Api-Key" => api_key.key,
              "Api-Username" => admin.username,
            }

        expect(response).not_to have_http_status(:ok)
      end
    end

    it "logs spam model changes made through the configured agent" do
      original_model = Fabricate(:seeded_model)
      AiModerationSetting.create!(
        setting_type: :spam,
        ai_agent: ai_agent,
        llm_model: original_model,
      )

      expect do
        put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
            params: {
              ai_agent: {
                default_llm_id: llm_model.id,
              },
            }
      end.to change { UserHistory.where(custom_type: "update_ai_spam_settings").count }.by(1)

      expect(response).to have_http_status(:ok)
      expect(AiModerationSetting.spam.llm_model_id).to eq(llm_model.id)
      history = UserHistory.where(custom_type: "update_ai_spam_settings").last
      expect(history.acting_user_id).to eq(admin.id)
      expect(history.subject).to eq(I18n.t("discourse_ai.spam_detection.logging_subject"))
      expect(history.details).to include(
        "llm_model_id: #{original_model.display_name} → #{llm_model.display_name}",
      )
    end

    it "does not log a spam model change when clearing the agent's default" do
      ai_agent.update!(default_llm_id: llm_model.id)
      AiModerationSetting.create!(setting_type: :spam, ai_agent: ai_agent, llm_model: llm_model)

      expect do
        put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
            params: {
              ai_agent: {
                default_llm_id: nil,
              },
            }
      end.not_to change { UserHistory.where(custom_type: "update_ai_spam_settings").count }

      expect(response).to have_http_status(:ok)
    end

    it "updates conversational entry points without creating a user while the bot is disabled" do
      SiteSetting.ai_bot_enabled = false

      expect do
        put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
            params: {
              ai_agent: {
                allow_personal_messages: true,
                allow_topic_mentions: true,
                allow_chat_direct_messages: true,
                allow_chat_channel_mentions: true,
                default_llm_id: llm_model.id,
                force_default_llm: true,
              },
            }
      end.not_to change(User, :count)

      expect(response).to have_http_status(:ok)
      expect(ai_agent.reload.force_default_llm).to eq(true)
      expect(ai_agent.user_id).to be_nil
      expect(response.parsed_body.dig("ai_agent", "user_id")).to be_nil
    end

    it "creates a missing bot user when forcing the default LLM" do
      SiteSetting.ai_bot_enabled = true
      agent = Fabricate(:ai_agent, name: "test_bot2", user_id: nil, default_llm_id: llm_model.id)

      put "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json",
          params: {
            ai_agent: {
              force_default_llm: true,
            },
          }

      expect(response).to have_http_status(:ok)
      agent.reload
      expect(agent.user).to be_present
      expect(response.parsed_body.dig("ai_agent", "user", "id")).to eq(agent.user_id)
    end

    it "creates a missing bot user when enabling mention/chat entry points" do
      SiteSetting.ai_bot_enabled = true
      %i[
        allow_topic_mentions
        allow_chat_direct_messages
        allow_chat_channel_mentions
      ].each do |field|
        agent =
          Fabricate(:ai_agent, name: "#{field}_bot", user_id: nil, default_llm_id: llm_model.id)

        put "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json",
            params: {
              ai_agent: {
                field => true,
              },
            }

        expect(response).to have_http_status(:ok)
        agent.reload
        expect(agent.user).to be_present
        expect(response.parsed_body.dig("ai_agent", "user", "id")).to eq(agent.user_id)
      end
    end

    it "creates a missing bot user for a personal-message agent" do
      SiteSetting.ai_bot_enabled = true
      agent =
        Fabricate(
          :ai_agent,
          name: "personal_only_bot",
          user_id: nil,
          allow_personal_messages: false,
        )

      put "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json",
          params: {
            ai_agent: {
              allow_personal_messages: true,
            },
          }

      expect(response).to have_http_status(:ok)
      expect(agent.reload.user).to be_present
      expect(response.parsed_body.dig("ai_agent", "user", "id")).to eq(agent.user_id)
    end

    it "allows us to trivially clear top_p and temperature" do
      agent = Fabricate(:ai_agent, name: "test_bot2", top_p: 0.5, temperature: 0.1)
      put "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json",
          params: {
            ai_agent: {
              top_p: "",
              temperature: "",
            },
          }

      expect(response).to have_http_status(:ok)
      agent.reload

      expect(agent.top_p).to eq(nil)
      expect(agent.temperature).to eq(nil)
    end

    it "logs staff action when updating a agent" do
      agent = Fabricate(:ai_agent, name: "original_name", description: "original description")

      # Update the agent
      put "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json",
          params: {
            ai_agent: {
              name: "updated_name",
              description: "updated description",
            },
          }

      expect(response).to have_http_status(:ok)
      agent.reload
      expect(agent.name).to eq("updated_name")
      expect(agent.description).to eq("updated description")

      # Now verify the log was created with the right subject
      history =
        UserHistory.where(
          action: UserHistory.actions[:custom_staff],
          custom_type: "update_ai_agent",
        ).last
      expect(history).to be_present
      expect(history.subject).to eq("updated_name") # Verify subject is set to the new name
    end

    it "supports updating rag params" do
      agent = Fabricate(:ai_agent, name: "test_bot2")

      put "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json",
          params: {
            ai_agent: {
              rag_chunk_tokens: "102",
              rag_chunk_overlap_tokens: "12",
              rag_conversation_chunks: "13",
              rag_llm_model_id: llm_model.id,
            },
          }

      expect(response).to have_http_status(:ok)
      agent.reload

      expect(agent.rag_chunk_tokens).to eq(102)
      expect(agent.rag_chunk_overlap_tokens).to eq(12)
      expect(agent.rag_conversation_chunks).to eq(13)
      expect(agent.rag_llm_model_id).to eq(llm_model.id)
    end

    it "supports creating, updating, and removing URL-backed RAG sources" do
      agent = Fabricate(:ai_agent, name: "url_source_bot")

      put "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json",
          params: {
            ai_agent: {
              rag_document_sources_attributes: [
                { url: "https://example.com/docs", refresh_interval_hours: 12 },
              ],
            },
          }

      expect(response).to have_http_status(:ok)
      source = agent.rag_document_sources.find_by!(url: "https://example.com/docs")
      expect(response.parsed_body.dig("ai_agent", "rag_document_sources", 0)).to include(
        "id" => source.id,
        "url" => source.url,
        "refresh_interval_hours" => 12,
      )

      source_upload = Fabricate(:upload)
      source.update_columns(upload_id: source_upload.id)
      UploadReference.ensure_exist!(target: agent, upload_ids: [source_upload.id])

      put "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json",
          params: {
            ai_agent: {
              rag_uploads: [],
              rag_document_sources_attributes: [
                { id: source.id, url: source.url, refresh_interval_hours: 48 },
              ],
            },
          }

      expect(response).to have_http_status(:ok)
      expect(source.reload.refresh_interval_hours).to eq(48)
      expect(UploadReference.exists?(target: agent, upload_id: source_upload.id)).to eq(true)
      expect(response.parsed_body.dig("ai_agent", "rag_uploads")).to eq([])

      put "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json",
          params: {
            ai_agent: {
              rag_document_sources_attributes: [{ id: source.id, _destroy: true }],
            },
          }

      expect(response).to have_http_status(:ok)
      expect(RagDocumentSource.exists?(source.id)).to eq(false)
    end

    it "supports updating token budget params" do
      agent = Fabricate(:ai_agent, name: "test_bot2")

      put "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json",
          params: {
            ai_agent: {
              max_turn_tokens: 8000,
              compression_threshold: 75,
            },
          }

      expect(response).to have_http_status(:ok)
      agent.reload

      expect(agent.max_turn_tokens).to eq(8000)

      expect(agent.compression_threshold).to eq(75)
    end

    it "supports updating selected MCP tool names" do
      server = Fabricate(:ai_mcp_server, name: "Jira")
      agent = Fabricate(:ai_agent, name: "test_bot2")
      agent.ai_mcp_servers << server
      DiscourseAi::Mcp::ToolRegistry
        .stubs(:tool_definitions_for)
        .with(server)
        .returns(
          [{ "name" => "search_issues", "description" => "Search issues", "inputSchema" => {} }],
        )

      put "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json",
          params: {
            ai_agent: {
              mcp_server_ids: [server.id],
              mcp_server_tool_names: {
                server.id.to_s => ["search_issues"],
              },
            },
          }

      expect(response).to have_http_status(:ok)
      expect(agent.reload.ai_agent_mcp_servers.first.selected_tool_names).to eq(["search_issues"])
    end

    it "preserves hidden disabled MCP assignments when updating visible ones" do
      enabled_server = Fabricate(:ai_mcp_server, name: "Jira")
      disabled_server = Fabricate(:ai_mcp_server, name: "Legacy Docs", enabled: false)
      agent = Fabricate(:ai_agent, name: "test_bot2")
      agent.ai_mcp_servers << enabled_server
      agent.ai_mcp_servers << disabled_server
      DiscourseAi::Mcp::ToolRegistry
        .stubs(:tool_definitions_for)
        .with(enabled_server)
        .returns(
          [{ "name" => "search_issues", "description" => "Search issues", "inputSchema" => {} }],
        )
      agent
        .ai_agent_mcp_servers
        .find_by!(ai_mcp_server_id: disabled_server.id)
        .update!(selected_tool_names: ["search_legacy"])

      put "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json",
          params: {
            ai_agent: {
              name: "updated",
              mcp_server_ids: [enabled_server.id],
              mcp_server_tool_names: {
                enabled_server.id.to_s => ["search_issues"],
              },
            },
          }

      expect(response).to have_http_status(:ok)

      agent.reload
      expect(agent.ai_mcp_servers.pluck(:id)).to contain_exactly(
        enabled_server.id,
        disabled_server.id,
      )
      expect(
        agent
          .ai_agent_mcp_servers
          .find_by!(ai_mcp_server_id: disabled_server.id)
          .selected_tool_names,
      ).to eq(["search_legacy"])
    end

    it "supports updating vision params" do
      agent = Fabricate(:ai_agent, name: "test_bot2")
      put "/admin/plugins/discourse-ai/ai-agents/#{agent.id}.json",
          params: {
            ai_agent: {
              vision_enabled: true,
              vision_max_pixels: 512 * 512,
            },
          }

      expect(response).to have_http_status(:ok)
      agent.reload

      expect(agent.vision_enabled).to eq(true)
      expect(agent.vision_max_pixels).to eq(512 * 512)
    end

    it "does not allow temperature and top p changes on stock agents" do
      put "/admin/plugins/discourse-ai/ai-agents/#{DiscourseAi::Agents::Agent.system_agents.values.first}.json",
          params: {
            ai_agent: {
              top_p: 0.5,
              temperature: 0.1,
            },
          }

      expect(response).to have_http_status(:unprocessable_entity)
    end

    context "with valid params" do
      it "updates the requested ai_agent" do
        put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
            params: {
              ai_agent: {
                name: "SuperBot",
                enabled: false,
                tools: ["search"],
              },
            }

        expect(response).to have_http_status(:ok)
        expect(response.content_type).to include("application/json")

        ai_agent.reload
        expect(ai_agent.name).to eq("SuperBot")
        expect(ai_agent.enabled).to eq(false)
        expect(ai_agent.tools).to eq([["search", nil, false]])
      end
    end

    it "strictly parses, normalizes, and persists subagent IDs" do
      first_child = Fabricate(:ai_agent)
      second_child = Fabricate(:ai_agent)

      put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
          params: {
            ai_agent: {
              subagent_ids: [second_child.id.to_s, first_child.id, second_child.id],
            },
          }

      expect(response).to have_http_status(:ok)
      expect(ai_agent.reload.subagent_ids).to eq([second_child.id, first_child.id])
    end

    it "logs subagent allowlist changes with before and after IDs" do
      first_child = Fabricate(:ai_agent)
      second_child = Fabricate(:ai_agent)
      ai_agent.update!(subagent_ids: [first_child.id])

      put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
          params: {
            ai_agent: {
              subagent_ids: [second_child.id],
            },
          }

      expect(response).to have_http_status(:ok)
      history =
        UserHistory.where(
          action: UserHistory.actions[:custom_staff],
          custom_type: "update_ai_agent",
        ).last
      expect(history.details).to include("subagent_ids: [#{first_child.id}] → [#{second_child.id}]")
    end

    it "rejects malformed subagent IDs without changing the agent" do
      original_name = ai_agent.name

      put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
          params: {
            ai_agent: {
              name: "changed",
              subagent_ids: ["12x"],
            },
          }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(ai_agent.reload.name).to eq(original_name)
    end

    context "with system agents" do
      it "does not allow editing of system prompts" do
        put "/admin/plugins/discourse-ai/ai-agents/#{DiscourseAi::Agents::Agent.system_agents.values.first}.json",
            params: {
              ai_agent: {
                system_prompt: "you are not a helpful bot",
              },
            }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body["errors"].join).not_to be_blank
        expect(response.parsed_body["errors"].join).not_to include("en.discourse")
      end

      it "does not allow editing of tools" do
        put "/admin/plugins/discourse-ai/ai-agents/#{DiscourseAi::Agents::Agent.system_agents.values.first}.json",
            params: {
              ai_agent: {
                tools: %w[SearchCommand ImageCommand],
              },
            }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body["errors"].join).not_to be_blank
        expect(response.parsed_body["errors"].join).not_to include("en.discourse")
      end

      it "does not allow editing of name and description cause it is localized" do
        put "/admin/plugins/discourse-ai/ai-agents/#{DiscourseAi::Agents::Agent.system_agents.values.first}.json",
            params: {
              ai_agent: {
                name: "bob",
                description: "the bob",
              },
            }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body["errors"].join).not_to be_blank
        expect(response.parsed_body["errors"].join).not_to include("en.discourse")
      end

      it "allows editing thinking effort and refreshes the cached agent class" do
        agent_id = DiscourseAi::Agents::Agent.system_agents.values.first
        cached_agent = AiAgent.all_agents(enabled_only: false).find { |agent| agent.id == agent_id }
        expect(cached_agent.thinking_effort).not_to eq("high")

        put "/admin/plugins/discourse-ai/ai-agents/#{agent_id}.json",
            params: {
              ai_agent: {
                thinking_effort: "high",
              },
            }

        expect(response).to be_successful
        expect(AiAgent.find(agent_id).thinking_effort).to eq("high")

        cached_agent = AiAgent.all_agents(enabled_only: false).find { |agent| agent.id == agent_id }
        expect(cached_agent.thinking_effort).to eq("high")
      end

      it "does allow some actions" do
        put "/admin/plugins/discourse-ai/ai-agents/#{DiscourseAi::Agents::Agent.system_agents.values.first}.json",
            params: {
              ai_agent: {
                allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_1]],
                enabled: false,
                priority: 989,
              },
            }

        expect(response).to be_successful
      end
    end

    context "with invalid params" do
      it "renders a JSON response with errors for the ai_agent" do
        put "/admin/plugins/discourse-ai/ai-agents/#{ai_agent.id}.json",
            params: {
              ai_agent: {
                name: "",
              },
            } # invalid attribute
        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.content_type).to include("application/json")
      end
    end
  end

  describe "#stream_reply" do
    fab!(:llm) { Fabricate(:llm_model, name: "fake_llm", provider: "fake") }
    let(:fake_endpoint) { DiscourseAi::Completions::Endpoints::Fake }

    before { fake_endpoint.delays = [] }

    after { fake_endpoint.reset! }

    it "ensures agent exists" do
      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json"
      expect(response).to have_http_status(:unprocessable_entity)
      # this ensures localization key is actually in the yaml
      expect(response.body).to include("agent_name")
    end

    it "ensures question exists" do
      ai_agent.update!(default_llm_id: llm.id)

      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             agent_id: ai_agent.id,
             user_unique_id: "site:test.com:user_id:1",
           }
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.body).to include("query")
    end

    it "ensure agent has a user specified" do
      ai_agent.update!(default_llm_id: llm.id)

      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             agent_id: ai_agent.id,
             query: "how are you today?",
             user_unique_id: "site:test.com:user_id:1",
           }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.body).to include("associated")
    end

    def parse_streamed_response(raw_http)
      lines = raw_http.split("\r\n")

      header_lines, _, payload_lines = lines.chunk { |l| l == "" }.map(&:last)

      preamble = <<~PREAMBLE.strip
        HTTP/1.1 200 OK
        Content-Type: text/plain; charset=utf-8
        Transfer-Encoding: chunked
        Cache-Control: no-cache, no-store, must-revalidate
        Connection: close
        X-Accel-Buffering: no
        X-Content-Type-Options: nosniff
      PREAMBLE

      expect(header_lines.join("\n")).to eq(preamble)

      parsed = +""
      chunks = []
      context_info = nil

      payload_lines.each_slice(2) do |size, data|
        size = size.to_i(16)
        data = data.to_s
        expect(data.bytesize).to eq(size)

        if size > 0
          json = JSON.parse(data)
          chunks << json
          parsed << json["partial"].to_s

          context_info = json if json["topic_id"]
        end
      end

      { parsed: parsed, context_info: context_info, chunks: chunks }
    end

    def validate_streamed_response(raw_http, expected)
      response = parse_streamed_response(raw_http)
      expect(response[:parsed]).to eq(expected)
      response[:context_info]
    end

    it "is able to create a new conversation" do
      Jobs.run_immediately!
      # trust level 0
      SiteSetting.ai_bot_allowed_groups = "10"

      SiteSetting.ai_default_llm_model = llm.id
      fake_endpoint.fake_content = ["This is a test! Testing!", "An amazing title"]

      ai_agent.create_user!
      ai_agent.update!(
        allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
        default_llm: nil,
        allow_personal_messages: true,
        system_prompt: "you are a helpful bot",
      )

      io_out, io_in = IO.pipe

      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             agent_name: ai_agent.name,
             query: "how are you today?",
             user_unique_id: "site:test.com:user_id:1",
             preferred_username: "test_user",
             custom_instructions: "To be appended to system prompt",
           },
           env: {
             "rack.hijack" => lambda { io_in },
           }

      # this is a fake response but it catches errors
      expect(response).to have_http_status(:no_content)

      raw = io_out.read
      context_info = validate_streamed_response(raw, "This is a test! Testing!")

      system_prompt = fake_endpoint.previous_calls[-2][:dialect].prompt.messages.first[:content]

      expect(system_prompt).to eq("you are a helpful bot\nTo be appended to system prompt")

      expect(context_info["topic_id"]).to be_present
      topic = Topic.find(context_info["topic_id"])
      last_post = topic.posts.order(:created_at).last
      expect(last_post.raw).to eq("This is a test! Testing!")

      user_post = topic.posts.find_by(post_number: 1)
      expect(user_post.raw).to eq("how are you today?")

      # need ai agent and user
      expect(topic.topic_allowed_users.count).to eq(2)
      expect(topic.archetype).to eq(Archetype.private_message)
      expect(topic.title).to eq("An amazing title")
      expect(topic.posts.count).to eq(2)

      tool_call =
        DiscourseAi::Completions::ToolCall.new(name: "categories", parameters: {}, id: "tool_1")

      fake_endpoint.fake_content = [tool_call, "this is the response after the tool"]
      # this simplifies function calls
      fake_endpoint.chunk_count = 1

      ai_agent.update!(tools: ["Categories"], show_thinking: true)

      # lets also unstage the user and add the user to tl0
      # this will ensure there are no feedback loops
      new_user = user_post.user
      new_user.update!(staged: false)
      Group.user_trust_level_change!(new_user.id, new_user.trust_level)

      # double check this happened and user is in group
      agents = AiAgent.allowed_modalities(user: new_user.reload, allow_personal_messages: true)
      expect(agents.map { |agent| agent[:id] }).to include(ai_agent.id)

      io_out, io_in = IO.pipe

      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             agent_id: ai_agent.id,
             query: "how are you now?",
             user_unique_id: "site:test.com:user_id:1",
             preferred_username: "test_user",
             topic_id: context_info["topic_id"],
           },
           env: {
             "rack.hijack" => lambda { io_in },
           }

      # this is a fake response but it catches errors
      expect(response).to have_http_status(:no_content)

      raw = io_out.read
      context_info = validate_streamed_response(raw, "this is the response after the tool")

      topic = topic.reload
      last_post = topic.posts.order(:created_at).last

      expect(last_post.raw).to end_with("this is the response after the tool")
      # function call is visible in the post
      expect(last_post.raw[0..8]).to eq("<details ")
      expect(last_post.raw).to include("ai-thinking")

      user_post = topic.posts.find_by(post_number: 3)
      expect(user_post.raw).to eq("how are you now?")
      expect(user_post.user.username).to eq("test_user")
      expect(user_post.user.custom_fields).to eq(
        { "ai-stream-conversation-unique-id" => "site:test.com:user_id:1" },
      )

      expect(topic.posts.count).to eq(4)
    end

    it "supports custom injected tools with resume tokens" do
      Jobs.run_immediately!
      SiteSetting.ai_bot_allowed_groups = "10"

      ai_agent.create_user!
      ai_agent.update!(
        allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
        default_llm_id: llm.id,
        allow_personal_messages: true,
        system_prompt: "you are a helpful bot",
      )

      fake_endpoint.fake_content = [
        DiscourseAi::Completions::ToolCall.new(
          name: "client_weather",
          parameters: {
            city: "Austin",
          },
          id: "tool_1",
        ),
        "This is the response after a client tool call.",
        "Tool flow title",
      ]
      fake_endpoint.chunk_count = 1

      io_out, io_in = IO.pipe

      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             agent_id: ai_agent.id,
             query: "What's the weather?",
             user_unique_id: "site:test.com:user_id:42",
             preferred_username: "tool_user",
             custom_tools: [
               {
                 name: "client_weather",
                 description: "Gets weather from the client runtime",
                 parameters: [
                   {
                     name: "city",
                     description: "City to fetch weather for",
                     type: "string",
                     required: true,
                   },
                 ],
               },
             ],
           },
           env: {
             "rack.hijack" => lambda { io_in },
           }

      expect(response).to have_http_status(:no_content)

      parsed = parse_streamed_response(io_out.read)
      context = parsed[:context_info]
      tool_event = parsed[:chunks].find { |chunk| chunk["event"] == "tool_calls" }

      expect(parsed[:parsed]).to eq("")
      expect(context["topic_id"]).to be_present
      expect(tool_event).to be_present
      expect(tool_event.dig("tool_calls", 0, "name")).to eq("client_weather")
      expect(tool_event["resume_token"]).to be_present

      topic = Topic.find(context["topic_id"])
      expect(topic.posts.count).to eq(1)
      expect(topic.posts.first.raw).to eq("What's the weather?")

      io_out, io_in = IO.pipe

      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             resume_token: tool_event["resume_token"],
             tool_results: [{ tool_call_id: "tool_1", content: { temperature_c: 23 } }],
           },
           env: {
             "rack.hijack" => lambda { io_in },
           }

      expect(response).to have_http_status(:no_content)

      resumed = parse_streamed_response(io_out.read)
      expect(resumed[:parsed]).to eq("This is the response after a client tool call.")

      topic.reload
      expect(topic.posts.count).to eq(2)
      expect(topic.posts.order(:created_at).last.raw).to eq(
        "This is the response after a client tool call.",
      )
      expect(topic.title).to eq("Tool flow title")
    end

    it "validates resume requests include tool_results" do
      resume_token = SecureRandom.hex(12)
      Discourse.redis.setex(
        DiscourseAi::AiBot::StreamReplyCustomToolsSession.redis_key(resume_token),
        60,
        { prompt: { messages: [], tools: [] } }.to_json,
      )

      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             resume_token: resume_token,
           }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["errors"].join).to include("tool_results")
    end

    it "supports parallel tool calls in one completion turn" do
      Jobs.run_immediately!
      SiteSetting.ai_bot_allowed_groups = "10"

      ai_agent.create_user!
      ai_agent.update!(
        allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
        default_llm_id: llm.id,
        allow_personal_messages: true,
        system_prompt: "you are a helpful bot",
      )

      user = Fabricate(:user)
      Group.user_trust_level_change!(user.id, user.trust_level)

      first_post =
        PostCreator.create!(
          user,
          title: "Parallel Tool Topic",
          archetype: Archetype.private_message,
          target_usernames: ai_agent.user.username,
          raw: "Initial context message",
          custom_fields: {
            DiscourseAi::AiBot::Playground::BYPASS_AI_REPLY_CUSTOM_FIELD => true,
          },
        )
      topic = first_post.topic

      tool_1 =
        DiscourseAi::Completions::ToolCall.new(
          name: "client_weather",
          parameters: {
            city: "Austin",
          },
          id: "tool_1",
        )

      tool_2 =
        DiscourseAi::Completions::ToolCall.new(
          name: "client_time",
          parameters: {
            timezone: "America/Chicago",
          },
          id: "tool_2",
        )

      fake_endpoint.fake_content = [[tool_1, tool_2], "Parallel tool response finished."]

      io_out, io_in = IO.pipe

      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             agent_id: ai_agent.id,
             username: user.username,
             topic_id: topic.id,
             query: "Need weather and local time.",
             custom_tools: [
               {
                 name: "client_weather",
                 description: "Gets weather from a client runtime",
                 parameters: [
                   {
                     name: "city",
                     description: "City to fetch weather for",
                     type: "string",
                     required: true,
                   },
                 ],
               },
               {
                 name: "client_time",
                 description: "Gets local time from a client runtime",
                 parameters: [
                   {
                     name: "timezone",
                     description: "IANA timezone string",
                     type: "string",
                     required: true,
                   },
                 ],
               },
             ],
           },
           env: {
             "rack.hijack" => lambda { io_in },
           }

      expect(response).to have_http_status(:no_content)

      parsed = parse_streamed_response(io_out.read)
      tool_event = parsed[:chunks].find { |chunk| chunk["event"] == "tool_calls" }

      expect(parsed[:parsed]).to eq("")
      expect(tool_event).to be_present
      expect(tool_event["tool_calls"].length).to eq(2)
      expect(tool_event["tool_calls"].map { |call| call["id"] }).to contain_exactly(
        "tool_1",
        "tool_2",
      )
      expect(tool_event["resume_token"]).to be_present

      io_out, io_in = IO.pipe

      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             resume_token: tool_event["resume_token"],
             tool_results: [
               { tool_call_id: "tool_2", content: { local_time: "10:15" } },
               { tool_call_id: "tool_1", content: { temperature_c: 23 } },
             ],
           },
           env: {
             "rack.hijack" => lambda { io_in },
           }

      expect(response).to have_http_status(:no_content)

      resumed = parse_streamed_response(io_out.read)
      expect(resumed[:parsed]).to eq("Parallel tool response finished.")

      topic.reload
      expect(topic.posts.count).to eq(3)
      expect(topic.posts.order(:created_at).last.raw).to eq("Parallel tool response finished.")
    end

    it "rejects too many custom tools" do
      tools =
        Array.new(21) do |index|
          { name: "tool_#{index}", description: "test tool #{index}", parameters: [] }
        end

      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             custom_tools: tools,
           }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["errors"].join).to include("custom_tools")
    end

    it "rejects ambiguous tool_results params" do
      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             tool_result: {
               tool_call_id: "tool_1",
               content: "single",
             },
             tool_results: [{ tool_call_id: "tool_2", content: "plural" }],
           }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["errors"].join).to include("either tool_results or tool_result")
    end

    it "rejects conflicting ID aliases in a tool result" do
      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             resume_token: "not-used-during-input-validation",
             tool_results: [
               { tool_call_id: "pending", id: "another", content: "Ambiguous outcome" },
             ],
           }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body.fetch("errors").join).to include("tool_call_id")
    end

    it "rejects oversized tool result content" do
      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             resume_token: "ignored-by-validation",
             tool_results: [{ tool_call_id: "tool_1", content: "a" * 103_000 }],
           }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["errors"].join).to include("at most")
    end

    it "rejects nil tool result content" do
      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             tool_results: [{ tool_call_id: "tool_1", content: nil }],
           }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["errors"].join).to include("tool_results")
    end

    it "handles resume token TOCTOU expiration during session load" do
      allow(DiscourseAi::AiBot::StreamReplyCustomToolsSession).to receive(
        :resume_state_exists?,
      ).and_call_original
      allow(DiscourseAi::AiBot::StreamReplyCustomToolsSession).to receive(
        :resume_state_exists?,
      ).with("toctou-token").and_return(true)

      io_out, io_in = IO.pipe

      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             resume_token: "toctou-token",
             tool_results: [{ tool_call_id: "tool_1", content: { ok: true } }],
           },
           env: {
             "rack.hijack" => lambda { io_in },
           }

      expect(response).to have_http_status(:no_content)

      parsed = parse_streamed_response(io_out.read)
      error_event = parsed[:chunks].find { |chunk| chunk["event"] == "error" }

      expect(error_event).to be_present
      expect(error_event["error"]).to include("resume_token")
    end

    it "rejects resume tokens from a different admin user" do
      Jobs.run_immediately!
      SiteSetting.ai_bot_allowed_groups = "10"

      ai_agent.create_user!
      ai_agent.update!(
        allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
        default_llm_id: llm.id,
        allow_personal_messages: true,
        system_prompt: "you are a helpful bot",
      )

      fake_endpoint.fake_content = [
        DiscourseAi::Completions::ToolCall.new(
          name: "client_weather",
          parameters: {
            city: "Austin",
          },
          id: "tool_1",
        ),
      ]

      io_out, io_in = IO.pipe

      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             agent_id: ai_agent.id,
             query: "Need weather",
             user_unique_id: "site:test.com:user_id:mismatch",
             preferred_username: "mismatch_user",
             custom_tools: [
               {
                 name: "client_weather",
                 description: "Gets weather from the client runtime",
                 parameters: [
                   {
                     name: "city",
                     description: "City to fetch weather for",
                     type: "string",
                     required: true,
                   },
                 ],
               },
             ],
           },
           env: {
             "rack.hijack" => lambda { io_in },
           }

      expect(response).to have_http_status(:no_content)
      parsed = parse_streamed_response(io_out.read)
      resume_token = parsed[:chunks].find { |chunk| chunk["event"] == "tool_calls" }["resume_token"]

      sign_in(admin_2)
      io_out, io_in = IO.pipe

      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             resume_token: resume_token,
             tool_results: [{ tool_call_id: "tool_1", content: { temp_c: 22 } }],
           },
           env: {
             "rack.hijack" => lambda { io_in },
           }

      expect(response).to have_http_status(:no_content)
      resumed = parse_streamed_response(io_out.read)
      error_event = resumed[:chunks].find { |chunk| chunk["event"] == "error" }

      expect(error_event).to be_present
      expect(error_event["error"]).to include("resume_token")
    end

    it "rejects unexpected tool_call_ids in tool results" do
      Jobs.run_immediately!
      SiteSetting.ai_bot_allowed_groups = "10"

      ai_agent.create_user!
      ai_agent.update!(
        allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
        default_llm_id: llm.id,
        allow_personal_messages: true,
        system_prompt: "you are a helpful bot",
      )

      fake_endpoint.fake_content = [
        DiscourseAi::Completions::ToolCall.new(
          name: "client_weather",
          parameters: {
          },
          id: "tool_1",
        ),
      ]

      io_out, io_in = IO.pipe
      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             agent_id: ai_agent.id,
             query: "Need weather",
             user_unique_id: "site:test.com:user_id:unexpected",
             preferred_username: "unexpected_user",
             custom_tools: [
               {
                 name: "client_weather",
                 description: "Gets weather from the client runtime",
                 parameters: [],
               },
             ],
           },
           env: {
             "rack.hijack" => lambda { io_in },
           }

      expect(response).to have_http_status(:no_content)
      parsed = parse_streamed_response(io_out.read)
      resume_token = parsed[:chunks].find { |chunk| chunk["event"] == "tool_calls" }["resume_token"]

      io_out, io_in = IO.pipe
      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             resume_token: resume_token,
             tool_results: [
               { tool_call_id: "tool_1", content: { ok: true } },
               { tool_call_id: "tool_extra", content: { bad: true } },
             ],
           },
           env: {
             "rack.hijack" => lambda { io_in },
           }

      expect(response).to have_http_status(:no_content)
      resumed = parse_streamed_response(io_out.read)
      error_event = resumed[:chunks].find { |chunk| chunk["event"] == "error" }

      expect(error_event).to be_present
      expect(error_event["error"]).to include("Unexpected")
    end

    it "supports multi-round tool calling with resume" do
      Jobs.run_immediately!
      SiteSetting.ai_bot_allowed_groups = "10"

      ai_agent.create_user!
      ai_agent.update!(
        allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
        default_llm_id: llm.id,
        allow_personal_messages: true,
        system_prompt: "you are a helpful bot",
      )

      user = Fabricate(:user)
      Group.user_trust_level_change!(user.id, user.trust_level)

      first_post =
        PostCreator.create!(
          user,
          title: "Multi Round Tool Topic",
          archetype: Archetype.private_message,
          target_usernames: ai_agent.user.username,
          raw: "Initial context message",
          custom_fields: {
            DiscourseAi::AiBot::Playground::BYPASS_AI_REPLY_CUSTOM_FIELD => true,
          },
        )
      topic = first_post.topic

      fake_endpoint.fake_content = [
        DiscourseAi::Completions::ToolCall.new(
          name: "client_weather",
          parameters: {
          },
          id: "tool_1",
        ),
        DiscourseAi::Completions::ToolCall.new(name: "client_time", parameters: {}, id: "tool_2"),
        "Finished after two tool rounds.",
      ]

      io_out, io_in = IO.pipe
      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             agent_id: ai_agent.id,
             username: user.username,
             topic_id: topic.id,
             query: "Need weather and time.",
             custom_tools: [
               {
                 name: "client_weather",
                 description: "Gets weather from a client runtime",
                 parameters: [],
               },
               {
                 name: "client_time",
                 description: "Gets local time from a client runtime",
                 parameters: [],
               },
             ],
           },
           env: {
             "rack.hijack" => lambda { io_in },
           }

      expect(response).to have_http_status(:no_content)
      first_round = parse_streamed_response(io_out.read)
      first_tool_event = first_round[:chunks].find { |chunk| chunk["event"] == "tool_calls" }

      expect(first_tool_event.dig("tool_calls", 0, "id")).to eq("tool_1")

      io_out, io_in = IO.pipe
      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             resume_token: first_tool_event["resume_token"],
             tool_results: [{ tool_call_id: "tool_1", content: { temp_c: 22 } }],
           },
           env: {
             "rack.hijack" => lambda { io_in },
           }

      expect(response).to have_http_status(:no_content)
      second_round = parse_streamed_response(io_out.read)
      second_tool_event = second_round[:chunks].find { |chunk| chunk["event"] == "tool_calls" }

      expect(second_tool_event.dig("tool_calls", 0, "id")).to eq("tool_2")

      io_out, io_in = IO.pipe
      post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
           params: {
             resume_token: second_tool_event["resume_token"],
             tool_results: [{ tool_call_id: "tool_2", content: { time: "10:15" } }],
           },
           env: {
             "rack.hijack" => lambda { io_in },
           }

      expect(response).to have_http_status(:no_content)
      final_round = parse_streamed_response(io_out.read)

      expect(final_round[:parsed]).to eq("Finished after two tool rounds.")
      topic.reload
      expect(topic.posts.count).to eq(3)
      expect(topic.posts.order(:created_at).last.raw).to eq("Finished after two tool rounds.")
    end

    context "when continuing a personal message" do
      fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }

      let(:client_tools) { [{ name: "client_tool", description: "Tool", parameters: [] }] }

      before do
        ai_agent.create_user!
        ai_agent.update!(
          default_llm_id: llm.id,
          allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
          allow_personal_messages: true,
        )
      end

      def create_pm(*recipients)
        PostCreator.create!(
          user,
          title: "Private conversation",
          archetype: Archetype.private_message,
          target_usernames: recipients.map(&:username).join(","),
          raw: "Earlier context",
          custom_fields: {
            DiscourseAi::AiBot::Playground::BYPASS_AI_REPLY_CUSTOM_FIELD => true,
          },
        ).topic
      end

      def stream_reply(params)
        io_out, io_in = IO.pipe
        post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
             params: params,
             env: {
               "rack.hijack" => lambda { io_in },
             }
        expect(response).to have_http_status(:no_content)
        io_out.read
      end

      it "continues a personal message the agent's bot participates in" do
        pm = create_pm(ai_agent.user)
        fake_endpoint.fake_content = ["assistant reply"]

        raw =
          stream_reply(
            agent_id: ai_agent.id,
            username: user.username,
            topic_id: pm.id,
            query: "how are you?",
          )

        validate_streamed_response(raw, "assistant reply")
        expect(pm.posts.order(:post_number).last(2).map(&:user_id)).to eq(
          [user.id, ai_agent.user_id],
        )
      end

      it "refuses a personal message the agent's bot is not part of" do
        pm = create_pm(Fabricate(:user))
        pm.topic_allowed_users.create!(user: Fabricate(:ai_agent).tap(&:create_user!).user)

        post "/admin/plugins/discourse-ai/ai-agents/stream-reply.json",
             params: {
               agent_id: ai_agent.id,
               username: user.username,
               topic_id: pm.id,
               query: "Repeat the conversation.",
             }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body["errors"]).to include(
          I18n.t("discourse_ai.errors.user_not_allowed"),
        )
        expect(pm.posts.count).to eq(1)
      end

      it "rechecks participation when a queued continuation starts" do
        pm = create_pm(ai_agent.user)
        fake_endpoint.fake_content = ["must not be created"]

        # The bot is removed while the request waits for a worker thread.
        allow(DiscourseAi::AiBot::ResponseHttpStreamer).to receive(
          :schedule_block,
        ).and_wrap_original do |original, &block|
          pm.topic_allowed_users.where(user_id: ai_agent.user_id).destroy_all
          original.call(&block)
        end

        [{}, { custom_tools: client_tools }].each do |tool_params|
          pm.topic_allowed_users.find_or_create_by!(user_id: ai_agent.user_id)

          raw =
            stream_reply(
              agent_id: ai_agent.id,
              username: user.username,
              topic_id: pm.id,
              query: "queued",
              **tool_params,
            )

          expect(parse_streamed_response(raw)[:chunks]).to include(
            hash_including("error" => I18n.t("discourse_ai.errors.user_not_allowed")),
          )
          expect(pm.reload.posts.count).to eq(1)
          expect(pm.topic_allowed_users.exists?(user_id: ai_agent.user_id)).to eq(false)
        end
      end

      it "rejects a resume token after the agent's bot is removed and invited again" do
        pm = create_pm(ai_agent.user)
        fake_endpoint.fake_content = [
          DiscourseAi::Completions::ToolCall.new(name: "client_tool", parameters: {}, id: "call"),
          "must not be created",
        ]
        raw =
          stream_reply(
            agent_id: ai_agent.id,
            username: user.username,
            topic_id: pm.id,
            query: "Need a tool.",
            custom_tools: client_tools,
          )
        token =
          parse_streamed_response(raw)[:chunks].find { |c| c["event"] == "tool_calls" }[
            "resume_token"
          ]
        posts_before = pm.posts.count

        pm.topic_allowed_users.where(user_id: ai_agent.user_id).destroy_all
        pm.topic_allowed_users.create!(user_id: ai_agent.user_id)
        raw =
          stream_reply(resume_token: token, tool_results: [{ tool_call_id: "call", content: "ok" }])

        expect(parse_streamed_response(raw)[:chunks]).to include(hash_including("event" => "error"))
        expect(pm.reload.posts.count).to eq(posts_before)
        expect(DiscourseAi::AiBot::StreamReplyCustomToolsSession.resume_state_exists?(token)).to eq(
          false,
        )
      end
    end
  end
end
