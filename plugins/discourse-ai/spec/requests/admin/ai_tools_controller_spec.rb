# frozen_string_literal: true

RSpec.describe DiscourseAi::Admin::AiToolsController do
  fab!(:llm_model)
  fab!(:admin)
  fab!(:ai_secret)
  fab!(:ai_tool) do
    AiTool.create!(
      name: "Test Tool",
      tool_name: "test_tool",
      description: "A test tool",
      script: "function invoke(params) { return params; }",
      parameters: [
        {
          name: "unit",
          type: "string",
          description: "the unit of measurement celcius c or fahrenheit f",
          enum: %w[c f],
          required: true,
        },
      ],
      summary: "Test tool summary",
      created_by_id: -1,
    )
  end

  before do
    enable_current_plugin
    sign_in(admin)
    SiteSetting.ai_embeddings_enabled = true
  end

  describe "GET #index" do
    it "returns a success response" do
      get "/admin/plugins/discourse-ai/ai-tools.json"
      expect(response).to be_successful
      expect(response.parsed_body["ai_tools"].length).to eq(AiTool.count)
      expect(response.parsed_body["meta"]["presets"].length).to be > 0
      expect(response.parsed_body["meta"]["llms"].length).to be > 0
      expect(response.parsed_body["meta"]["ai_secrets"].length).to be > 0
    end
  end

  describe "GET #edit" do
    it "returns a success response" do
      get "/admin/plugins/discourse-ai/ai-tools/#{ai_tool.id}/edit.json"
      expect(response).to be_successful
      expect(response.parsed_body["ai_tool"]["name"]).to eq(ai_tool.name)
    end
  end

  describe "GET #export" do
    it "returns the ai_tool as JSON attachment" do
      get "/admin/plugins/discourse-ai/ai-tools/#{ai_tool.id}/export.json"

      expect(response).to be_successful
      expect(response.headers["Content-Disposition"]).to eq(
        "attachment; filename=\"#{ai_tool.tool_name}.json\"",
      )
      expect(response.parsed_body["ai_tool"]["name"]).to eq(ai_tool.name)
      expect(response.parsed_body["ai_tool"]["tool_name"]).to eq(ai_tool.tool_name)
      expect(response.parsed_body["ai_tool"]["description"]).to eq(ai_tool.description)
      expect(response.parsed_body["ai_tool"]["parameters"]).to eq(ai_tool.parameters)
    end

    it "returns 404 for non-existent ai_tool" do
      get "/admin/plugins/discourse-ai/ai-tools/99999/export.json"

      expect(response).to have_http_status(:not_found)
    end

    it "returns 404 for a blank tool id" do
      get "/admin/plugins/discourse-ai/ai-tools/%20/export.json"

      expect(response).to have_http_status(:not_found)
    end

    it "does not include secret bindings in export payload" do
      ai_tool.update!(secret_contracts: [{ alias: "external_api_key" }])
      AiToolSecretBinding.create!(
        ai_tool: ai_tool,
        alias: "external_api_key",
        ai_secret_id: ai_secret.id,
      )

      get "/admin/plugins/discourse-ai/ai-tools/#{ai_tool.id}/export.json"

      expect(response).to be_successful
      expect(response.parsed_body["ai_tool"]["secret_contracts"]).to be_present
      expect(response.parsed_body["ai_tool"]["secret_bindings"]).to be_nil
    end
  end

  describe "POST #import" do
    let(:import_attributes) do
      {
        name: "Imported Tool",
        tool_name: "imported_tool",
        description: "An imported test tool",
        parameters: [
          { name: "groups", type: "array", item_type: "array", description: "Search groups" },
        ],
        script: "function invoke(params) { return params; }",
        summary: "Imported tool summary",
      }
    end

    it "imports a new AI tool successfully" do
      expect {
        post "/admin/plugins/discourse-ai/ai-tools/import.json",
             params: { ai_tool: import_attributes }.to_json,
             headers: {
               "CONTENT_TYPE" => "application/json",
             }
      }.to change(AiTool, :count).by(1)

      expect(response).to have_http_status(:created)
      expect(response.parsed_body["ai_tool"]["name"]).to eq("Imported Tool")
      expect(response.parsed_body["ai_tool"]["tool_name"]).to eq("imported_tool")
      expect(response.parsed_body["ai_tool"]["parameters"]).to eq(
        import_attributes[:parameters].as_json,
      )
    end

    it "restores legacy array choices with untyped values and workflow item types" do
      parameters = [
        { name: "categories", description: "Categories", type: "array", enum: [[42, nil]] },
        {
          name: "tags",
          description: "Tags",
          type: "array",
          item_type: "string",
          enum: %w[help docs],
        },
        {
          name: "topics",
          description: "Topics",
          type: "array",
          item_type: "object",
          enum: [[{ topic_id: 42 }]],
        },
      ]

      post "/admin/plugins/discourse-ai/ai-tools/import.json",
           params: {
             ai_tool: import_attributes.merge(parameters:),
           },
           as: :json

      expect(response).to have_http_status(:created)
      tool = AiTool.find_by!(tool_name: "imported_tool")
      expect(tool.parameters).to eq(parameters.as_json)
    end

    it "returns conflict error when tool with same tool_name exists without force" do
      _existing_tool =
        AiTool.create!(
          name: "Existing Tool",
          tool_name: "imported_tool",
          description: "Existing tool",
          script: "function invoke(params) { return 'existing'; }",
          summary: "Existing summary",
          created_by_id: admin.id,
        )

      expect {
        post "/admin/plugins/discourse-ai/ai-tools/import.json",
             params: { ai_tool: import_attributes }.to_json,
             headers: {
               "CONTENT_TYPE" => "application/json",
             }
      }.not_to change(AiTool, :count)

      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body["errors"]).to include(
        "Tool with tool_name 'imported_tool' already exists. Use force=true to overwrite.",
      )
    end

    it "force updates existing tool when force=true" do
      existing_tool =
        AiTool.create!(
          name: "Existing Tool",
          tool_name: "imported_tool",
          description: "Existing tool",
          script: "function invoke(params) { return 'existing'; }",
          summary: "Existing summary",
          created_by_id: admin.id,
        )

      expect {
        post "/admin/plugins/discourse-ai/ai-tools/import.json?force=true",
             params: { ai_tool: import_attributes }.to_json,
             headers: {
               "CONTENT_TYPE" => "application/json",
             }
      }.not_to change(AiTool, :count)

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["ai_tool"]["name"]).to eq("Imported Tool")
      expect(response.parsed_body["ai_tool"]["description"]).to eq("An imported test tool")

      existing_tool.reload
      expect(existing_tool.name).to eq("Imported Tool")
      expect(existing_tool.description).to eq("An imported test tool")
      expect(existing_tool.parameters).to eq(import_attributes[:parameters].as_json)
    end

    it "prunes orphan bindings when force import changes contracts" do
      existing_tool =
        AiTool.create!(
          name: "Existing Tool",
          tool_name: "imported_tool",
          description: "Existing tool",
          script: "function invoke(params) { return 'existing'; }",
          summary: "Existing summary",
          created_by_id: admin.id,
          secret_contracts: [{ alias: "old_key" }],
        )
      AiToolSecretBinding.create!(
        ai_tool: existing_tool,
        alias: "old_key",
        ai_secret_id: ai_secret.id,
      )

      attrs = import_attributes.merge(secret_contracts: [{ alias: "new_key" }])

      post "/admin/plugins/discourse-ai/ai-tools/import.json?force=true",
           params: { ai_tool: attrs }.to_json,
           headers: {
             "CONTENT_TYPE" => "application/json",
           }

      expect(response).to have_http_status(:ok)
      expect(AiToolSecretBinding.where(ai_tool: existing_tool).pluck(:alias)).to be_empty
    end
  end

  describe "POST #create" do
    let(:valid_attributes) do
      {
        name: "Test Tool 1",
        tool_name: "test_tool_1",
        description: "A test tool",
        parameters: [{ name: "query", type: "string", description: "perform a search" }],
        script: "function invoke(params) { return params; }",
        summary: "Test tool summary",
      }
    end

    it "creates a new AiTool" do
      expect {
        post "/admin/plugins/discourse-ai/ai-tools.json",
             params: { ai_tool: valid_attributes }.to_json,
             headers: {
               "CONTENT_TYPE" => "application/json",
             }
      }.to change(AiTool, :count).by(1)

      expect(response).to have_http_status(:created)
      expect(response.parsed_body["ai_tool"]["name"]).to eq("Test Tool 1")
      expect(response.parsed_body["ai_tool"]["tool_name"]).to eq("test_tool_1")
    end

    it "creates a new AiTool with secret bindings" do
      attrs =
        valid_attributes.merge(
          secret_contracts: [{ alias: "weather_api_key" }],
          secret_bindings: [{ alias: "weather_api_key", ai_secret_id: ai_secret.id }],
        )

      post "/admin/plugins/discourse-ai/ai-tools.json",
           params: { ai_tool: attrs }.to_json,
           headers: {
             "CONTENT_TYPE" => "application/json",
           }

      expect(response).to have_http_status(:created)
      tool_id = response.parsed_body.dig("ai_tool", "id")
      binding = AiToolSecretBinding.find_by(ai_tool_id: tool_id, alias: "weather_api_key")
      expect(binding).to be_present
      expect(binding.ai_secret_id).to eq(ai_secret.id)
    end

    it "logs the creation with StaffActionLogger" do
      expect {
        post "/admin/plugins/discourse-ai/ai-tools.json",
             params: { ai_tool: valid_attributes }.to_json,
             headers: {
               "CONTENT_TYPE" => "application/json",
             }
      }.to change {
        UserHistory.where(
          action: UserHistory.actions[:custom_staff],
          custom_type: "create_ai_tool",
        ).count
      }.by(1)

      history =
        UserHistory.where(
          action: UserHistory.actions[:custom_staff],
          custom_type: "create_ai_tool",
        ).last
      expect(history.details).to include("name: Test Tool 1")
      expect(history.details).to include("tool_name: test_tool_1")
      expect(history.subject).to eq("Test Tool 1") # Verify subject field is included
    end

    context "when the parameter is a enum" do
      it "creates the tool with the correct parameters" do
        attrs = valid_attributes
        attrs[:parameters] = [attrs[:parameters].first.merge(enum: %w[c f])]

        expect {
          post "/admin/plugins/discourse-ai/ai-tools.json",
               params: { ai_tool: valid_attributes }.to_json,
               headers: {
                 "CONTENT_TYPE" => "application/json",
               }
        }.to change(AiTool, :count).by(1)

        expect(response).to have_http_status(:created)
        expect(response.parsed_body.dig("ai_tool", "parameters", 0, "enum")).to contain_exactly(
          "c",
          "f",
        )
      end
    end

    context "when enum validation fails" do
      it "fails to create tool with empty enum" do
        attrs = valid_attributes
        attrs[:parameters] = [attrs[:parameters].first.merge(enum: [])]

        expect {
          post "/admin/plugins/discourse-ai/ai-tools.json",
               params: { ai_tool: attrs }.to_json,
               headers: {
                 "CONTENT_TYPE" => "application/json",
               }
        }.not_to change(AiTool, :count)

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body["errors"]).to include(match(/enum cannot be empty/))
      end

      it "fails to create tool with duplicate enum values" do
        attrs = valid_attributes
        attrs[:parameters] = [attrs[:parameters].first.merge(enum: %w[c f c])]

        expect {
          post "/admin/plugins/discourse-ai/ai-tools.json",
               params: { ai_tool: attrs }.to_json,
               headers: {
                 "CONTENT_TYPE" => "application/json",
               }
        }.not_to change(AiTool, :count)

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body["errors"]).to include(match(/enum values must be unique/))
      end
    end
  end

  describe "PUT #update" do
    it "updates the requested ai_tool" do
      put "/admin/plugins/discourse-ai/ai-tools/#{ai_tool.id}.json",
          params: {
            ai_tool: {
              name: "Updated Tool",
            },
          }

      expect(response).to be_successful
      expect(ai_tool.reload.name).to eq("Updated Tool")
    end

    it "logs the update with StaffActionLogger" do
      expect {
        put "/admin/plugins/discourse-ai/ai-tools/#{ai_tool.id}.json",
            params: {
              ai_tool: {
                name: "Updated Tool",
                description: "Updated description",
              },
            }
      }.to change {
        UserHistory.where(
          action: UserHistory.actions[:custom_staff],
          custom_type: "update_ai_tool",
        ).count
      }.by(1)

      history =
        UserHistory.where(
          action: UserHistory.actions[:custom_staff],
          custom_type: "update_ai_tool",
        ).last
      expect(history.details).to include("tool_id: #{ai_tool.id}")
      expect(history.details).to include("name")
      expect(history.details).to include("description")
      expect(history.subject).to eq("Updated Tool")
    end

    it "prunes orphan bindings when contracts are removed" do
      ai_tool.update!(secret_contracts: [{ alias: "old_key" }])
      AiToolSecretBinding.create!(ai_tool: ai_tool, alias: "old_key", ai_secret_id: ai_secret.id)

      put "/admin/plugins/discourse-ai/ai-tools/#{ai_tool.id}.json",
          params: {
            ai_tool: {
              secret_contracts: [],
            },
          }

      expect(response).to be_successful
      expect(AiToolSecretBinding.where(ai_tool: ai_tool).count).to eq(0)
    end

    context "when updating an enum parameters" do
      it "updates the enum fixed values" do
        put "/admin/plugins/discourse-ai/ai-tools/#{ai_tool.id}.json",
            params: {
              ai_tool: {
                parameters: [
                  {
                    name: "unit",
                    type: "string",
                    description: "the unit of measurement celcius c or fahrenheit f",
                    enum: %w[g d],
                  },
                ],
              },
            }

        expect(response).to be_successful
        expect(ai_tool.reload.parameters.dig(0, "enum")).to contain_exactly("g", "d")
      end
    end

    it "persists array-valued choices and returns them in the updated tool" do
      parameter = {
        name: "categories",
        type: "array",
        item_type: "string",
        description: "Categories to search",
        enum: [%w[help docs], ["feedback"]],
      }

      put "/admin/plugins/discourse-ai/ai-tools/#{ai_tool.id}.json",
          params: {
            ai_tool: {
              parameters: [parameter],
            },
          },
          as: :json

      expect(response).to be_successful
      expect(response.parsed_body.dig("ai_tool", "parameters", 0, "enum")).to eq(parameter[:enum])
      expect(ai_tool.reload.parameters.dig(0, "enum")).to eq(parameter[:enum])
    end

    it "tests and saves script edits with an unchanged legacy array choice" do
      choice = [42, nil, { "topic_id" => 42 }]
      parameter = {
        "name" => "categories",
        "type" => "array",
        "description" => "Categories",
        "enum" => [choice],
      }
      objects = [{ "topic_id" => 84 }]
      object_parameter = {
        "name" => "topics",
        "type" => "array",
        "item_type" => "object",
        "description" => "Topic records",
        "enum" => [objects],
      }
      nested_parameter = {
        "name" => "groups",
        "type" => "array",
        "item_type" => "array",
        "description" => "Topic groups",
        "enum" => [[[42]]],
      }
      flat_parameter = {
        "name" => "tags",
        "type" => "array",
        "item_type" => "string",
        "description" => "Tags",
        "enum" => %w[help docs],
      }
      declarations = [parameter, object_parameter, nested_parameter, flat_parameter]
      ai_tool.update_column(:parameters, declarations)
      url = "/admin/plugins/discourse-ai/ai-tools/#{ai_tool.id}"
      edits = { script: "function invoke(params) { return params; }", parameters: declarations }

      post "#{url}/test.json",
           params: {
             ai_tool: edits,
             parameters: {
               categories: choice,
               topics: objects,
             },
           },
           as: :json
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["output"]).to eq("categories" => choice, "topics" => objects)

      put "#{url}.json", params: { ai_tool: edits }, as: :json
      expect(response).to have_http_status(:ok)
      expect(ai_tool.reload).to have_attributes(script: edits[:script], parameters: declarations)

      updated_object_parameter = object_parameter.merge("description" => "Related topic records")
      declarations = [parameter, updated_object_parameter, nested_parameter, flat_parameter]
      put "#{url}.json", params: { ai_tool: { parameters: declarations } }, as: :json
      expect(response).to have_http_status(:ok)
      expect(ai_tool.reload.parameters).to eq(declarations)

      [
        declarations + [parameter],
        [parameter, object_parameter.merge("enum" => ["bad"]), nested_parameter],
        [parameter, updated_object_parameter, nested_parameter.merge("enum" => [[objects]])],
      ].each do |invalid_parameters|
        put "#{url}.json", params: { ai_tool: { parameters: invalid_parameters } }, as: :json
        expect(response).to have_http_status(:bad_request)
        expect(ai_tool.reload.parameters).to eq(declarations)
      end
    end

    it "rejects numeric array choices when the item type is string or unset" do
      [nil, "string"].each do |item_type|
        parameter = {
          name: "categories",
          type: "array",
          item_type:,
          description: "Categories to search",
          enum: [[42]],
        }.compact

        expect {
          put "/admin/plugins/discourse-ai/ai-tools/#{ai_tool.id}.json",
              params: {
                ai_tool: {
                  parameters: [parameter],
                },
              },
              as: :json
        }.not_to change { ai_tool.reload.parameters }

        expect(response).to have_http_status(:bad_request)
      end
    end
  end

  describe "DELETE #destroy" do
    it "destroys the requested ai_tool" do
      expect { delete "/admin/plugins/discourse-ai/ai-tools/#{ai_tool.id}.json" }.to change(
        AiTool,
        :count,
      ).by(-1)

      expect(response).to have_http_status(:no_content)
    end

    it "logs the deletion with StaffActionLogger" do
      tool_id = ai_tool.id

      expect { delete "/admin/plugins/discourse-ai/ai-tools/#{ai_tool.id}.json" }.to change {
        UserHistory.where(
          action: UserHistory.actions[:custom_staff],
          custom_type: "delete_ai_tool",
        ).count
      }.by(1)

      history =
        UserHistory.where(
          action: UserHistory.actions[:custom_staff],
          custom_type: "delete_ai_tool",
        ).last
      expect(history.details).to include("tool_id: #{tool_id}")
      expect(history.subject).to eq("Test Tool") # Verify subject field is included
    end
  end

  describe "#test" do
    it "runs a new tool with typed inputs without saving it" do
      expect {
        post "/admin/plugins/discourse-ai/ai-tools/test.json",
             params: {
               ai_tool: {
                 script: "function invoke(params) { return params; }",
               },
               parameters: {
                 limit: 3,
                 include_closed: false,
                 tags: %w[help docs],
               },
             },
             as: :json
      }.not_to change(AiTool, :count)

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["output"]).to eq(
        "limit" => 3,
        "include_closed" => false,
        "tags" => %w[help docs],
      )
    end

    it "runs an existing tool and returns the result" do
      post "/admin/plugins/discourse-ai/ai-tools/#{ai_tool.id}/test.json",
           params: {
             parameters: {
               input: "Hello, World!",
             },
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body["output"]).to eq("input" => "Hello, World!")
    end

    it "accept changes to the ai_tool parameters that redefine stuff" do
      post "/admin/plugins/discourse-ai/ai-tools/#{ai_tool.id}/test.json",
           params: {
             ai_tool: {
               script: "function invoke(params) { return 'hi there'; }",
             },
             parameters: {
               input: "Hello, World!",
             },
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body["output"]).to eq("hi there")
    end

    it "rejects output in the wrong shape from a tool used as an Ask AI source" do
      SiteSetting.ai_ask_ai_external_sources = ai_tool.id.to_s
      ai_tool.update!(script: "function invoke() { return [{ title: 'No link' }]; }")

      post "/admin/plugins/discourse-ai/ai-tools/#{ai_tool.id}/test.json"

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"]).to eq(
        [I18n.t("discourse_ai.ask_ai.external_sources.invalid_result", position: 1)],
      )
    end

    it "returns an error for invalid tool_id" do
      post "/admin/plugins/discourse-ai/ai-tools/-1/test.json",
           params: {
             parameters: {
               input: "Hello, World!",
             },
           }

      expect(response.status).to eq(404)
    end

    it "handles missing parameters gracefully" do
      post "/admin/plugins/discourse-ai/ai-tools/#{ai_tool.id}/test.json", params: {}

      expect(response.status).to eq(200)
      expect(response.parsed_body["output"]).to eq({})
    end

    it "handles exceptions during tool execution" do
      ai_tool.update!(script: "function invoke(params) { throw new Error('Test error'); }")

      post "/admin/plugins/discourse-ai/ai-tools/#{ai_tool.id}/test.json",
           params: {
             id: ai_tool.id,
             parameters: {
               input: "Hello, World!",
             },
           }

      expect(response.status).to eq(400)
      expect(response.parsed_body["errors"].to_s).to include("Error executing the tool")
    end

    it "fails when a required secret alias is missing" do
      ai_tool.update!(
        secret_contracts: [{ alias: "external_api_key" }],
        script: "function invoke() { return secrets.get('external_api_key'); }",
      )

      post "/admin/plugins/discourse-ai/ai-tools/#{ai_tool.id}/test.json", params: {}

      expect(response.status).to eq(400)
      expect(response.parsed_body["errors"].to_s).to include("Missing required credential bindings")
    end

    it "returns custom_raw when the tool sets it" do
      ai_tool.update!(
        script:
          "function invoke(params) { chain.setCustomRaw('![image](upload://abc123)'); return { status: 'ok' }; }",
      )

      post "/admin/plugins/discourse-ai/ai-tools/#{ai_tool.id}/test.json", params: {}

      expect(response.status).to eq(200)
      expect(response.parsed_body["output"]).to eq("status" => "ok")
      expect(response.parsed_body["custom_raw"]).to eq("![image](upload://abc123)")
    end

    it "does not include custom_raw when not set" do
      post "/admin/plugins/discourse-ai/ai-tools/#{ai_tool.id}/test.json",
           params: {
             parameters: {
               input: "test",
             },
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body).not_to have_key("custom_raw")
    end

    it "uses in-flight secret_bindings for testing" do
      ai_tool.update!(
        secret_contracts: [{ alias: "external_api_key" }],
        script: "function invoke() { return { key: secrets.get('external_api_key') }; }",
      )

      post "/admin/plugins/discourse-ai/ai-tools/#{ai_tool.id}/test.json",
           params: {
             ai_tool: {
               secret_bindings: [{ alias: "external_api_key", ai_secret_id: ai_secret.id }],
             },
           }.to_json,
           headers: {
             "CONTENT_TYPE" => "application/json",
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body["output"]["key"]).to eq(ai_secret.secret)
    end

    it "passes the admin user's guardian via context for staged user discourse operations" do
      category = Fabricate(:category)
      staged_user = Fabricate(:user, staged: true)

      guardians_used = []
      original_pc = PostCreator.instance_method(:initialize)
      PostCreator.define_method(:initialize) do |user, opts = {}|
        guardians_used << opts[:guardian] if opts[:guardian]
        original_pc.bind(self).call(user, opts)
      end

      post "/admin/plugins/discourse-ai/ai-tools/#{ai_tool.id}/test.json",
           params: {
             ai_tool: {
               script:
                 "function invoke(params) { return discourse.createTopic({ title: 'Test topic from tool test action', raw: 'This is a test body for the topic created during tool testing', category_id: #{category.id}, username: '#{staged_user.username}' }); }",
             },
             parameters: {
               input: "test",
             },
           }
      expect(response.status).to eq(200)
      expect(response.parsed_body["output"]["success"]).to eq(true)
      expect(guardians_used).not_to be_empty
      expect(guardians_used.last.user.id).to eq(admin.id)
    ensure
      PostCreator.define_method(:initialize, original_pc)
    end
  end
end
