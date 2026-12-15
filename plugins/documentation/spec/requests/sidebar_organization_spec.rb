# frozen_string_literal: true

RSpec.describe "Documentation sidebar organization" do
  fab!(:admin)
  fab!(:category, :category_with_definition)
  fab!(:topic) { Fabricate(:topic_with_op, category:) }

  before do
    SiteSetting.documentation_enabled = true
    SiteSetting.documentation_index_editor = true
    sign_in(admin)
  end

  it "saves optional empty sections on category creation" do
    SiteSetting.documentation_enabled = false
    messages =
      MessageBus.track_publish("/categories") do
        post "/categories.json",
             params: {
               name: "Product guides",
               color: "0088CC",
               category_type: "documentation",
               category_type_settings: {
                 doc_initial_index: [
                   { title: "Setup", items: [] },
                   { title: "Reference", items: [] },
                 ],
               },
             },
             as: :json
      end
    expect(response).to be_successful
    expect(
      Category.find_by!(name: "Product guides").documentation_index.sidebar_structure.pluck(:text),
    ).to eq(%w[Setup Reference])
    completed =
      messages
        .flat_map { |message| message.data.fetch(:categories, []) }
        .filter_map { |data| data[:doc_category_index].presence }
    expect(completed.map { |sections| sections.pluck("text") }).to eq([%w[Setup Reference]])
  end

  it "rolls back category creation when the initial index is invalid" do
    original_provider = SiteSetting.provider
    SiteSetting.provider = SiteSettings::DbProvider.new(SiteSetting)
    SiteSetting.documentation_enabled = false

    expect {
      post "/categories.json",
           params: {
             name: "Product guides",
             color: "0088CC",
             category_type: "documentation",
             category_type_settings: {
               doc_initial_index: [{ title: "Setup", items: [{ type: "unknown" }] }],
             },
           },
           as: :json
    }.not_to change(Category, :count)
    expect(response).to have_http_status(:bad_request)
    expect(SiteSetting.documentation_enabled).to be(false)
  ensure
    SiteSetting.provider = original_provider
  end

  it "persists activation when another transaction has only enabled the cached setting" do
    SiteSetting.provider.destroy(:documentation_enabled)
    expect(SiteSetting.documentation_enabled).to be(true)

    post "/categories.json",
         params: {
           name: "Product guides",
           category_type: "documentation",
         },
         as: :json

    expect(response).to be_successful
    SiteSetting.refresh!(refresh_theme_site_settings: false)
    expect(SiteSetting.documentation_enabled).to be(true)
    expect(Category.find_by!(name: "Product guides")).to be_documentation_visual_index_active
  end

  def set_global_documentation_enabled(value)
    SiteSetting.remove_override!(:documentation_enabled)
    global_setting :documentation_enabled, value
    SiteSetting.stubs(:shadowed_settings).returns(Set[:documentation_enabled])
    SiteSetting.refresh!(refresh_theme_site_settings: false)
  end

  it "hides and rejects Documentation even for admins when disabled globally" do
    set_global_documentation_enabled(false)

    get "/categories/types.json"
    expect(response.parsed_body["types"].pluck("id")).not_to include("documentation")

    expect {
      post "/categories.json",
           params: {
             name: "Product guides",
             category_type: "documentation",
           },
           as: :json
    }.not_to change(Category, :count)
    expect(response).to have_http_status(:unprocessable_entity)
  end

  it "lets moderators use Documentation when enabled globally without a database override" do
    set_global_documentation_enabled(true)
    SiteSetting.moderators_manage_categories = true
    sign_in(Fabricate(:moderator))

    get "/categories/types.json"
    type = response.parsed_body["types"].find { |entry| entry["id"] == "documentation" }
    expect(type).to include("can_enable_plugin" => true)

    post "/categories.json",
         params: {
           name: "Product guides",
           category_type: "documentation",
         },
         as: :json

    expect(response).to be_successful
    expect(Category.find_by!(name: "Product guides")).to be_documentation_visual_index_active
    expect(SiteSetting.provider.find(:documentation_enabled)).to be_nil
  end

  it "prevents moderators from activating Documentation using a stale enabled setting" do
    SiteSetting.moderators_manage_categories = true
    sign_in(Fabricate(:moderator))
    SiteSetting.provider.destroy(:documentation_enabled)

    post "/categories.json",
         params: {
           name: "Product guides",
           category_type: "documentation",
         },
         as: :json

    expect(response).to have_http_status(:unprocessable_entity)
  end

  it "prevents moderators from enabling Documentation through category creation" do
    SiteSetting.documentation_enabled = false
    SiteSetting.moderators_manage_categories = true
    sign_in(Fabricate(:moderator))

    post "/categories.json",
         params: {
           name: "Product guides",
           category_type: "documentation",
         },
         as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(SiteSetting.documentation_enabled).to be(false)
  end

  it "requires an admin to set an initial index when creating a category" do
    SiteSetting.moderators_manage_categories = true
    sign_in(Fabricate(:moderator))
    expect {
      post "/categories.json",
           params: {
             name: "Product guides",
             category_type: "documentation",
             category_type_settings: {
               doc_initial_index: [{ title: "Setup", links: [] }],
             },
           },
           as: :json
    }.not_to change(Category, :count)
    expect(response).to have_http_status(:forbidden)
  end

  it "adds eligible topics once when converting a category" do
    SiteSetting.documentation_enabled = false
    Fabricate(:topic, category:, visible: false)
    params = {
      category_types: %w[discussion documentation],
      doc_index_topic_id: nil,
      category_type_settings: {
        doc_include_topics: true,
      },
    }
    2.times do
      put "/categories/#{category.id}.json", params: params
      expect(response).to be_successful
      expect(category.reload.documentation_index.indexed_topic_ids).to eq([topic.id])
    end
    expect(category.documentation_index.sidebar_sections.size).to eq(1)
  end

  it "keeps the original category when its topics exceed the sidebar capacity" do
    stub_const(Documentation::Index, :MAX_SECTIONS, 0) do
      put "/categories/#{category.id}.json",
          params: {
            category_types: %w[discussion documentation],
            category_type_settings: {
              doc_include_topics: true,
            },
          }
    end
    expect(response.status).to eq(400)
    expect(category.reload.documentation_index).to be_nil
    expect(category.category_types).not_to include(:documentation)
  end

  context "when publishing" do
    fab!(:index) { Fabricate(:documentation_index, category:, index_topic_id: -1) }
    fab!(:section) { Fabricate(:documentation_sidebar_section, index:) }
    let(:params) do
      {
        title: "How to install the software",
        raw: "Step by step instructions for installing the software.",
        category: category.id,
      }
    end

    it "adds the new topic to the selected section" do
      post "/posts.json", params: params.merge(doc_sidebar_section_id: section.id)
      expect(response).to be_successful
      expect(section.sidebar_links.pluck(:topic_id)).to eq([response.parsed_body.fetch("topic_id")])
    end

    it "rejects a new section without creating the topic when the sidebar is full" do
      stub_const(Documentation::Index, :MAX_SECTIONS, 1) do
        expect {
          post "/posts.json", params: params.merge(doc_sidebar_new_section: "Installation")
        }.not_to change(Topic, :count)
      end
      expect(response.status).to eq(400)
      expect(response.parsed_body["errors"].join).to include(
        I18n.t("documentation.errors.too_many_sections", max: 1),
      )
    end

    it "creates a section with the topic atomically" do
      post "/posts.json", params: params.merge(doc_sidebar_new_section: "Installation")
      expect(response).to be_successful
      expect(
        index.sidebar_sections.find_by!(title: "Installation").sidebar_links.pluck(:topic_id),
      ).to eq([response.parsed_body.fetch("topic_id")])
    end

    it "rejects stale placements after Documentation is removed and accepts them when restored" do
      type = Documentation::Categories::Types::Documentation
      type.configure_category(category, guardian: admin.guardian)
      type.unconfigure_category(category, guardian: admin.guardian)

      expect {
        post "/posts.json", params: params.merge(doc_sidebar_section_id: section.id)
      }.not_to change(Topic, :count)
      expect(response).to have_http_status(:bad_request)
      put "/posts/#{topic.first_post.id}.json",
          params: {
            post: {
              raw: topic.first_post.raw,
              doc_sidebar_placement: {
                category_id: category.id,
                new_section: "Stale",
              },
            },
          }
      expect(response).to have_http_status(:bad_request)
      expect(index.sidebar_sections.pluck(:id)).to eq([section.id])

      type.configure_category(category, guardian: admin.guardian)
      post "/posts.json", params: params.merge(doc_sidebar_section_id: section.id)
      expect(response).to be_successful
      expect(section.sidebar_links.pluck(:topic_id)).to eq([response.parsed_body.fetch("topic_id")])
    end

    it "keeps the topic unpublished if its section disappeared" do
      expect {
        post "/posts.json", params: params.merge(doc_sidebar_section_id: 999_999)
      }.not_to change(Topic, :count)
      expect(response).to have_http_status(:bad_request)
    end

    it "reuses a root section created after the composer opened" do
      expect {
        post "/posts.json", params: params.merge(doc_sidebar_new_section: section.title.upcase)
      }.not_to change(index.sidebar_sections, :count)
      expect(response).to be_successful
      expect(section.sidebar_links.pluck(:topic_id)).to eq([response.parsed_body.fetch("topic_id")])
    end

    it "lets a member publish for later review and reserves placement for admins" do
      sign_in(Fabricate(:trust_level_2))
      post "/posts.json", params: params.merge(doc_sidebar_section_id: section.id)
      expect(response).to have_http_status(:forbidden), response.body
      post "/posts.json", params: params
      expect(response).to be_successful
      expect(section.sidebar_links).to be_empty
    end
  end

  context "when editing a topic's sidebar placement" do
    fab!(:index) { Fabricate(:documentation_index, category:, index_topic_id: -1) }
    fab!(:section) { Fabricate(:documentation_sidebar_section, index:) }
    let(:path) { "/posts/#{topic.first_post.id}.json" }
    let(:placement) { { category_id: category.id, new_section: "New guides" } }

    context "when the edit also moves the topic to the sidebar's category" do
      fab!(:source) { Fabricate(:private_category, group: Fabricate(:group)) }
      fab!(:moved_topic) { Fabricate(:topic_with_op, category: source) }
      let(:path) { "/posts/#{moved_topic.first_post.id}.json" }
      let(:edit) do
        {
          raw: "This is the updated installation guide.",
          category_id: category.id,
          doc_sidebar_placement: {
            category_id: category.id,
            section_id: section.id,
          },
        }
      end

      it "moves, edits and places the topic in one request" do
        put path, params: { post: edit }
        expect(response).to be_successful
        expect(moved_topic.reload.category_id).to eq(category.id)
        expect(moved_topic.first_post.raw).to eq(edit[:raw])
        expect(section.sidebar_links.pluck(:topic_id)).to eq([moved_topic.id])
      end

      it "rolls back the placement when the post edit fails" do
        put path, params: { post: edit.merge(raw: "x", doc_sidebar_placement: placement) }
        expect(response.status).to eq(422)
        expect(index.sidebar_sections.pluck(:id)).to eq([section.id])
        expect(moved_topic.reload.category_id).to eq(source.id)
      end

      it "preserves the category and post when the placement is stale" do
        original_raw = moved_topic.first_post.raw
        stale = placement.merge(from_section_id: section.id)
        put path, params: { post: edit.merge(doc_sidebar_placement: stale) }
        expect(response).to have_http_status(:bad_request)
        expect(index.sidebar_sections.pluck(:id)).to eq([section.id])
        expect(moved_topic.reload.category_id).to eq(source.id)
        expect(moved_topic.first_post.raw).to eq(original_raw)
      end

      it "rejects a placement for a different destination category" do
        put path, params: { post: edit.merge(category_id: source.id) }
        expect(response).to have_http_status(:bad_request)
        expect(moved_topic.reload.category_id).to eq(source.id)
        expect(section.sidebar_links).to be_empty
      end

      it "keeps a category definition topic in its own category" do
        definition = Fabricate(:category_with_definition).topic
        put "/posts/#{definition.first_post.id}.json", params: { post: edit }
        expect(response).to have_http_status(:bad_request)
        expect(section.sidebar_links).to be_empty
      end
    end

    it "waits for a successful edit before committing a new section and can clear it" do
      expect {
        put path, params: { post: { raw: "x", doc_sidebar_placement: placement } }
      }.not_to change(index.sidebar_sections, :count)
      expect(response.status).to eq(422)
      put path, params: { post: { raw: topic.first_post.raw, doc_sidebar_placement: placement } }
      expect(response).to be_successful
      created = index.sidebar_sections.find_by!(title: "New guides")
      expect(created.sidebar_links.pluck(:topic_id)).to eq([topic.id])
      put path,
          params: {
            post: {
              raw: topic.first_post.raw,
              doc_sidebar_placement: {
                category_id: category.id,
                from_section_id: created.id,
              },
            },
          }
      expect(response).to be_successful
      expect(created.sidebar_links.reload).to be_empty
    end

    it "rejects edits from non-admins and preserves a concurrent placement" do
      link = Fabricate(:documentation_sidebar_link, sidebar_section: section, topic:)
      put path, params: { post: { raw: topic.first_post.raw, doc_sidebar_placement: placement } }
      expect(response).to have_http_status(:bad_request)
      expect(link.reload.sidebar_section_id).to eq(section.id)
      sign_in(topic.user)
      put path, params: { post: { raw: topic.first_post.raw, doc_sidebar_placement: placement } }
      expect(response).to have_http_status(:forbidden)
      expect(index.sidebar_sections.pluck(:id)).to eq([section.id])
    end
  end
end
