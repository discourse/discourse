# frozen_string_literal: true

RSpec.describe ::Documentation::IndexesController do
  before { SiteSetting.documentation_enabled = true }

  describe "#unindexed_topics" do
    fab!(:admin)
    fab!(:category, :category_with_definition)
    fab!(:topic) { Fabricate(:topic, category: category, title: "Orbit security guide") }
    fab!(:other_topic) { Fabricate(:topic, category: category, title: "Orbit workspace guide") }

    before { SiteSetting.documentation_index_editor = true }

    it "requires an admin and an enabled editor" do
      post "/documentation/indexes/#{category.id}/unindexed_topics.json"
      expect(response.status).to eq(403)

      sign_in(Fabricate(:user))
      post "/documentation/indexes/#{category.id}/unindexed_topics.json"
      expect(response.status).to eq(403)

      sign_in(admin)
      SiteSetting.documentation_index_editor = false
      post "/documentation/indexes/#{category.id}/unindexed_topics.json"
      expect(response.status).to eq(403)
    end

    it "allows an existing visual index when the editor setting is disabled" do
      Fabricate(:documentation_index, category: category, index_topic_id: -1)
      SiteSetting.documentation_index_editor = false
      sign_in(admin)

      post "/documentation/indexes/#{category.id}/unindexed_topics.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["total_count"]).to eq(2)
    end

    it "returns 404 for a missing category" do
      sign_in(admin)

      post "/documentation/indexes/-1/unindexed_topics.json"

      expect(response.status).to eq(404)
    end

    it "returns 404 when the category is hidden from the admin" do
      restricted_category = Fabricate(:private_category, group: Fabricate(:group))
      SiteSetting.suppress_secured_categories_from_admin = true
      sign_in(admin)

      post "/documentation/indexes/#{restricted_category.id}/unindexed_topics.json"

      expect(response.status).to eq(404)
    end

    it "excludes draft topic IDs and category definitions before counting" do
      sign_in(admin)

      post "/documentation/indexes/#{category.id}/unindexed_topics.json",
           params: { exclude_topic_ids: [topic.id] }.to_json,
           headers: {
             "CONTENT_TYPE" => "application/json",
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body["topics"]).to eq(
        [
          {
            "id" => other_topic.id,
            "title" => other_topic.title,
            "slug" => other_topic.slug,
            "category_id" => category.id,
          },
        ],
      )
      expect(response.parsed_body["total_count"]).to eq(1)
    end

    it "returns only a count when requested" do
      sign_in(admin)

      post "/documentation/indexes/#{category.id}/unindexed_topics.json", params: { limit: 0 }

      expect(response.status).to eq(200)
      expect(response.parsed_body["topics"]).to eq([])
      expect(response.parsed_body["total_count"]).to eq(2)
    end

    it "resolves URL-only draft links using the same routes as Apply" do
      sign_in(admin)

      [topic.relative_url, topic.url, "/t/#{topic.id}", "/t/#{topic.id}/1"].each do |href|
        post "/documentation/indexes/#{category.id}/unindexed_topics.json",
             params: { exclude_hrefs: [href] }.to_json,
             headers: {
               "CONTENT_TYPE" => "application/json",
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["topics"].pluck("id")).to eq([other_topic.id])
        expect(response.parsed_body["total_count"]).to eq(1)
      end

      post "/documentation/indexes/#{category.id}/unindexed_topics.json",
           params: {
             exclude_hrefs: ["https://elsewhere.example/t/#{topic.id}"],
           }

      expect(response.parsed_body["total_count"]).to eq(2)
    end

    it "resolves URL-only draft links on a subfolder installation" do
      set_subfolder "/forum"
      sign_in(admin)

      post "/documentation/indexes/#{category.id}/unindexed_topics.json",
           params: { exclude_hrefs: ["#{Discourse.base_url}/t/#{topic.slug}/#{topic.id}"] }.to_json,
           headers: {
             "CONTENT_TYPE" => "application/json",
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body["topics"].pluck("id")).to eq([other_topic.id])
      expect(response.parsed_body["total_count"]).to eq(1)
    end

    it "paginates the remaining candidates rather than the unfiltered category" do
      sign_in(admin)
      stub_const(Documentation::UnindexedTopicsList, :PAGE_SIZE, 1) do
        post "/documentation/indexes/#{category.id}/unindexed_topics.json",
             params: {
               exclude_topic_ids: [topic.id],
             }

        expect(response.parsed_body["topics"].pluck("id")).to eq([other_topic.id])
        expect(response.parsed_body["total_count"]).to eq(1)
        expect(response.parsed_body["page"]).to eq(0)
        expect(response.parsed_body["per_page"]).to eq(1)

        post "/documentation/indexes/#{category.id}/unindexed_topics.json", params: { page: 1 }

        expect(response.parsed_body["topics"].pluck("id")).to eq([other_topic.id])
        expect(response.parsed_body["total_count"]).to eq(2)
      end
    end

    it "finds unindexed topics beyond the original first-page limit" do
      stub_const(Documentation::UnindexedTopicsList, "PAGE_SIZE", 3) do
        indexed_topics =
          3.times.map do |position|
            Fabricate(
              :topic,
              category: category,
              title: "Indexed guide #{position.to_s.rjust(3, "0")}",
            )
          end
        missing_topic = Fabricate(:topic, category: category, title: "Zebra migration guide")
        sign_in(admin)

        post "/documentation/indexes/#{category.id}/unindexed_topics.json",
             params: {
               exclude_topic_ids: indexed_topics.map(&:id) + [topic.id, other_topic.id],
             }.to_json,
             headers: {
               "CONTENT_TYPE" => "application/json",
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["topics"].pluck("id")).to eq([missing_topic.id])
        expect(response.parsed_body["total_count"]).to eq(1)
      end
    end

    it "searches titles case-insensitively and treats wildcard characters literally" do
      sign_in(admin)

      post "/documentation/indexes/#{category.id}/unindexed_topics.json",
           params: {
             search: "SECURITY",
           }

      expect(response.parsed_body["topics"].pluck("id")).to eq([topic.id])
      expect(response.parsed_body["total_count"]).to eq(1)

      post "/documentation/indexes/#{category.id}/unindexed_topics.json", params: { search: "%" }

      expect(response.parsed_body["topics"]).to eq([])
      expect(response.parsed_body["total_count"]).to eq(0)
    end

    it "includes subcategories only when requested and excludes their category definitions" do
      subcategory = Fabricate(:category_with_definition, parent_category: category)
      subtopic = Fabricate(:topic, category: subcategory)
      sign_in(admin)

      post "/documentation/indexes/#{category.id}/unindexed_topics.json"
      expect(response.parsed_body["topics"].pluck("id")).to contain_exactly(
        topic.id,
        other_topic.id,
      )

      post "/documentation/indexes/#{category.id}/unindexed_topics.json",
           params: {
             include_subcategories: true,
           }

      expect(response.parsed_body["topics"].pluck("id")).to contain_exactly(
        topic.id,
        other_topic.id,
        subtopic.id,
      )
      expect(response.parsed_body["total_count"]).to eq(3)
    end

    it "excludes deleted, unlisted, private-message, and other-category topics" do
      topic.trash!
      other_topic.update!(visible: false)
      Fabricate(:private_message_topic, category: category)
      Fabricate(:topic)
      sign_in(admin)

      post "/documentation/indexes/#{category.id}/unindexed_topics.json"

      expect(response.parsed_body["topics"]).to eq([])
      expect(response.parsed_body["total_count"]).to eq(0)
    end

    it "rejects malformed or unbounded parameters" do
      sign_in(admin)
      [
        { exclude_topic_ids: "all" },
        { exclude_topic_ids: ["bad-id"] },
        { exclude_hrefs: "all" },
        { exclude_hrefs: [123] },
        { exclude_hrefs: ["x" * 2001] },
        { limit: 1000 },
        {
          exclude_topic_ids:
            [topic.id] * (Documentation::UnindexedTopicsList::MAX_EXCLUDED_TOPICS + 1),
        },
        { page: -1 },
        { page: "invalid" },
        { search: "x" * 201 },
      ].each do |invalid_params|
        post "/documentation/indexes/#{category.id}/unindexed_topics.json",
             params: invalid_params.to_json,
             headers: {
               "CONTENT_TYPE" => "application/json",
             }

        expect(response.status).to eq(400)
      end
    end
  end

  describe "#update" do
    fab!(:admin)
    fab!(:user)
    fab!(:category)

    before { SiteSetting.documentation_index_editor = true }

    context "when a moderator can manage categories" do
      fab!(:moderator)
      fab!(:index) do
        Fabricate(
          :documentation_index,
          category:,
          index_topic_id: Documentation::Index::INDEX_TOPIC_ID_DIRECT,
        )
      end
      fab!(:section) { Fabricate(:documentation_sidebar_section, index:) }
      fab!(:topic) { Fabricate(:topic_with_op, category:) }

      let(:category_params) do
        { name: "New category name", color: category.color, text_color: category.text_color }
      end

      before do
        SiteSetting.moderators_manage_categories = true
        sign_in(moderator)
      end

      it "rejects sidebar content from the category update route" do
        expect do
          put "/categories/#{category.id}.json",
              params: category_params.merge(doc_index_sections: "[]"),
              as: :json
        end.not_to change { index.sidebar_sections.pluck(:id) }

        expect(response.status).to eq(403)
      end

      it "rejects changing the source topic from the category update route" do
        expect do
          put "/categories/#{category.id}.json",
              params: category_params.merge(doc_index_topic_id: topic.id),
              as: :json
        end.not_to change { index.reload.index_topic_id }

        expect(response.status).to eq(403)
      end

      it "accepts a regular category edit with empty index fields" do
        put "/categories/#{category.id}.json",
            params: category_params.merge(doc_index_topic_id: nil, doc_index_sections: nil),
            as: :json

        expect(response.status).to eq(200)
        expect(category.reload.name).to eq(category_params[:name])
        expect(index.reload).to be_mode_direct
        expect(index.sidebar_sections.pluck(:id)).to eq([section.id])
      end
    end

    it "returns 404 instead of updating a category hidden from the admin" do
      restricted_category = Fabricate(:private_category, group: Fabricate(:group))
      SiteSetting.suppress_secured_categories_from_admin = true
      sign_in(admin)

      put "/documentation/indexes/#{restricted_category.id}.json",
          params: {
            sections: [{ title: "Private", links: [{ title: "Guide", href: "/guide" }] }],
          },
          as: :json

      expect(response.status).to eq(404)
      expect(Documentation::Index.exists?(category: restricted_category)).to eq(false)
    end

    context "when a submitted link references a private subcategory topic" do
      fab!(:group)
      fab!(:private_subcategory) do
        Fabricate(:private_category, parent_category: category, group: group)
      end
      fab!(:private_topic) { Fabricate(:topic, category: private_subcategory) }
      fab!(:index) { Fabricate(:documentation_index, category: category, index_topic_id: -1) }
      fab!(:section) { Fabricate(:documentation_sidebar_section, index: index, title: "Existing") }

      let(:sections) do
        [{ title: "Replacement", links: [{ title: "Private", href: private_topic.relative_url }] }]
      end

      before { sign_in(admin) }

      it "returns a clear validation error without replacing the index" do
        put "/documentation/indexes/#{category.id}.json",
            params: { sections: sections }.to_json,
            headers: {
              "CONTENT_TYPE" => "application/json",
            }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to eq([I18n.t("documentation.errors.private_topic")])
        expect(index.sidebar_sections.pluck(:id)).to eq([section.id])
      end

      it "rejects the category save with the same explanation and leaves its data unchanged" do
        original_name = category.name

        put "/categories/#{category.id}.json",
            params: {
              name: "Changed category name",
              color: category.color,
              text_color: category.text_color,
              doc_index_topic_id: -1,
              doc_index_sections: sections.to_json,
            }

        expect(response.status).to eq(400)
        expect(response.parsed_body["errors"].join).to include(
          I18n.t("documentation.errors.private_topic"),
        )
        expect(category.reload.name).to eq(original_name)
        expect(index.sidebar_sections.pluck(:id)).to eq([section.id])
      end
    end

    it "returns 403 for anonymous users" do
      put "/documentation/indexes/#{category.id}.json",
          params: {
            sections: [{ title: "Section 1", links: [{ title: "Link 1", href: "/t/test/1" }] }],
          }.to_json,
          headers: {
            "CONTENT_TYPE" => "application/json",
          }

      expect(response.status).to eq(403)
    end

    it "returns 403 for non-admin users" do
      sign_in(user)

      put "/documentation/indexes/#{category.id}.json",
          params: {
            sections: [{ title: "Section 1", links: [{ title: "Link 1", href: "/t/test/1" }] }],
          }.to_json,
          headers: {
            "CONTENT_TYPE" => "application/json",
          }

      expect(response.status).to eq(403)
    end

    context "when the index editor setting is disabled" do
      before { SiteSetting.documentation_index_editor = false }

      it "rejects new direct-mode index creation" do
        sign_in(admin)

        put "/documentation/indexes/#{category.id}.json",
            params: {
              sections: [{ title: "Section 1", links: [{ title: "Link 1", href: "/t/test/1" }] }],
            }.to_json,
            headers: {
              "CONTENT_TYPE" => "application/json",
            }

        expect(response.status).to eq(403)
        expect(Documentation::Index.find_by(category_id: category.id)).to be_nil
      end

      it "allows updates to an existing direct-mode index" do
        sign_in(admin)
        Documentation::Index.create!(
          category: category,
          index_topic_id: Documentation::Index::INDEX_TOPIC_ID_DIRECT,
        )

        put "/documentation/indexes/#{category.id}.json",
            params: {
              sections: [{ title: "Updated", links: [{ title: "Link", href: "/t/test/1" }] }],
            }.to_json,
            headers: {
              "CONTENT_TYPE" => "application/json",
            }

        expect(response.status).to eq(200)
        index = Documentation::Index.find_by(category_id: category.id)
        expect(index.sidebar_sections.first.title).to eq("Updated")
      end

      it "rejects new direct-mode index creation via category save" do
        sign_in(admin)

        sections = [
          { title: "Via Category", links: [{ title: "Link", href: "/t/test/1" }] },
        ].to_json

        put "/categories/#{category.id}.json",
            params: {
              name: category.name,
              color: category.color,
              text_color: category.text_color,
              doc_index_sections: sections,
            }

        expect(response.status).to eq(403)
        expect(Documentation::Index.find_by(category_id: category.id)).to be_nil
      end

      shared_examples "rejects direct-mode assignment" do |description, index_params|
        it "rejects direct-mode assignment #{description} via category save" do
          sign_in(admin)
          original_name = category.name

          put "/categories/#{category.id}.json",
              params: {
                name: "Renamed category",
                color: category.color,
                text_color: category.text_color,
                **index_params,
              }.to_json,
              headers: {
                "CONTENT_TYPE" => "application/json",
              }

          expect(response.status).to eq(403)
          expect(Documentation::Index.exists?(category: category)).to eq(false)
          expect(category.reload.name).to eq(original_name)
        end
      end

      include_examples "rejects direct-mode assignment",
                       "without sections",
                       { doc_index_topic_id: -1 }
      include_examples "rejects direct-mode assignment",
                       "with blank sections",
                       { doc_index_topic_id: "-1", doc_index_sections: "" }
      include_examples "rejects direct-mode assignment",
                       "with empty sections",
                       { doc_index_topic_id: -1, doc_index_sections: "[]" }
      include_examples "rejects direct-mode assignment",
                       "with sections",
                       {
                         doc_index_topic_id: "-1",
                         doc_index_sections: [
                           {
                             title: "New section",
                             links: [{ title: "Link", href: "https://example.com" }],
                           },
                         ].to_json,
                       }

      it "keeps the topic index and category unchanged when direct-mode conversion is rejected" do
        sign_in(admin)
        topic = Fabricate(:topic_with_op, category: category)
        index = Fabricate(:documentation_index, category: category, index_topic: topic)
        section = Fabricate(:documentation_sidebar_section, index: index)
        link = Fabricate(:documentation_sidebar_link, sidebar_section: section)
        original_name = category.name

        put "/categories/#{category.id}.json",
            params: {
              name: "Renamed category",
              color: category.color,
              text_color: category.text_color,
              doc_index_topic_id: "-1",
              doc_index_sections: [
                { title: "Replacement", links: [{ title: "Link", href: "https://example.com" }] },
              ].to_json,
            }

        expect(response.status).to eq(403)
        expect(category.reload.name).to eq(original_name)
        expect(index.reload.index_topic_id).to eq(topic.id)
        expect(index.sidebar_sections.pluck(:id)).to eq([section.id])
        expect(section.sidebar_links.pluck(:id)).to eq([link.id])
      end

      it "allows updates to an existing direct-mode index via category save" do
        sign_in(admin)
        Documentation::Index.create!(
          category: category,
          index_topic_id: Documentation::Index::INDEX_TOPIC_ID_DIRECT,
        )

        sections = [{ title: "Updated", links: [{ title: "Link", href: "/t/test/1" }] }].to_json

        put "/categories/#{category.id}.json",
            params: {
              name: category.name,
              color: category.color,
              text_color: category.text_color,
              doc_index_topic_id: "-1",
              doc_index_sections: sections,
            }

        expect(response.status).to eq(200)
        index = Documentation::Index.find_by(category_id: category.id)
        expect(index.sidebar_sections.first.title).to eq("Updated")
      end
    end

    it "rejects updates when the index is in topic mode" do
      sign_in(admin)
      topic = Fabricate(:topic, category: category)
      Fabricate(:documentation_index, category: category, index_topic: topic)

      put "/documentation/indexes/#{category.id}.json",
          params: {
            sections: [{ title: "Section 1", links: [{ title: "Link 1", href: "/t/test/1" }] }],
          }.to_json,
          headers: {
            "CONTENT_TYPE" => "application/json",
          }

      expect(response.status).to eq(403)

      index = Documentation::Index.find_by(category_id: category.id)
      expect(index.mode_topic?).to eq(true)
      expect(index.sidebar_sections.count).to eq(0)
    end

    it "creates an index with sections and links" do
      sign_in(admin)

      put "/documentation/indexes/#{category.id}.json",
          params: {
            sections: [{ title: "Section 1", links: [{ title: "Link 1", href: "/t/test/1" }] }],
          }.to_json,
          headers: {
            "CONTENT_TYPE" => "application/json",
          }

      expect(response.status).to eq(200)

      index = Documentation::Index.find_by(category_id: category.id)
      expect(index).to be_present
      expect(index.sidebar_sections.count).to eq(1)
      expect(index.sidebar_sections.first.title).to eq("Section 1")
      expect(index.sidebar_sections.first.sidebar_links.count).to eq(1)
    end

    it "clears the index when doc_index_sections is empty via category save" do
      sign_in(admin)

      put "/documentation/indexes/#{category.id}.json",
          params: {
            sections: [{ title: "Section 1", links: [{ title: "Link 1", href: "/t/test/1" }] }],
          }.to_json,
          headers: {
            "CONTENT_TYPE" => "application/json",
          }

      expect(Documentation::Index.find_by(category_id: category.id)).to be_present

      put "/categories/#{category.id}.json",
          params: {
            name: category.name,
            color: category.color,
            text_color: category.text_color,
            doc_index_sections: "[]",
          }

      expect(response.status).to eq(200)
      expect(Documentation::Index.find_by(category_id: category.id)).to be_nil

      category_response = response.parsed_body["category"]
      expect(category_response["doc_category_index"]).to be_nil
    end

    it "switches from topic mode to direct mode when force_direct is true" do
      sign_in(admin)
      topic = Fabricate(:topic, category: category)
      Fabricate(:documentation_index, category: category, index_topic: topic)

      put "/documentation/indexes/#{category.id}.json",
          params: {
            force_direct: true,
            sections: [{ title: "Section 1", links: [{ title: "Link 1", href: "/t/test/1" }] }],
          }.to_json,
          headers: {
            "CONTENT_TYPE" => "application/json",
          }

      expect(response.status).to eq(200)

      index = Documentation::Index.find_by(category_id: category.id)
      expect(index.mode_direct?).to eq(true)
      expect(index.sidebar_sections.count).to eq(1)
      expect(index.sidebar_sections.first.title).to eq("Section 1")
    end

    it "allows updates when the index is in direct mode" do
      sign_in(admin)
      Documentation::Index.create!(
        category: category,
        index_topic_id: Documentation::Index::INDEX_TOPIC_ID_DIRECT,
      )

      put "/documentation/indexes/#{category.id}.json",
          params: {
            sections: [{ title: "Updated", links: [{ title: "Link", href: "/t/test/1" }] }],
          }.to_json,
          headers: {
            "CONTENT_TYPE" => "application/json",
          }

      expect(response.status).to eq(200)

      index = Documentation::Index.find_by(category_id: category.id)
      expect(index.sidebar_sections.first.title).to eq("Updated")
    end

    it "ignores retired auto-index options on a standalone save" do
      sign_in(admin)

      put "/documentation/indexes/#{category.id}.json",
          params: {
            auto_index_include_subcategories: true,
            force_sync: true,
            sections: [
              { title: "Topics", auto_index: true, links: [{ title: "Link", href: "/guide" }] },
            ],
          },
          as: :json

      expect(response.status).to eq(200)
      expect(response.parsed_body["index_structure"].first).not_to have_key("auto_index")
      index = Documentation::Index.find_by!(category:)
      expect(index.auto_index_section).to be_nil
      expect(index.auto_index_include_subcategories).to eq(false)
    end

    it "includes hidden slot counts when previewing a topic index for conversion to a visual index" do
      sign_in(admin)
      index = Fabricate(:documentation_index, category:, index_topic: Fabricate(:topic, category:))
      section = Fabricate(:documentation_sidebar_section, index:)
      Fabricate(
        :documentation_sidebar_link,
        sidebar_section: section,
        title: "Start",
        href: "/start",
      )
      topic = Fabricate(:topic, category:, visible: false)
      Fabricate(
        :documentation_sidebar_link,
        sidebar_section: section,
        topic:,
        href: topic.relative_url,
      )

      get "/c/#{category.id}/show.json"
      data = response.parsed_body.fetch("category")
      expect(data.fetch("doc_category_index").sole.fetch("links").pluck("href")).to eq(["/start"])
      expect(data.fetch("doc_index_hidden_link_counts")).to eq(section.id.to_s => 1)
      sign_in(user)
      get "/c/#{category.id}/show.json"
      expect(response.parsed_body.fetch("category")).not_to have_key("doc_index_hidden_link_counts")
    end

    it "preserves temporarily hidden placements when the editor saves its visible links" do
      sign_in(admin)
      index = Fabricate(:documentation_index, category:, index_topic_id: -1)
      untitled = Fabricate(:documentation_sidebar_section, index:, title: "", position: 0)
      guides = Fabricate(:documentation_sidebar_section, index:, title: "Guides", position: 1)
      topic = Fabricate(:topic, category:, visible: false)
      Fabricate(
        :documentation_sidebar_link,
        sidebar_section: untitled,
        topic:,
        href: topic.relative_url,
      )
      Fabricate(
        :documentation_sidebar_link,
        sidebar_section: guides,
        title: "Start",
        href: "/start",
        position: 0,
      )
      Fabricate(
        :documentation_sidebar_link,
        sidebar_section: guides,
        title: "Guide",
        href: topic.relative_url,
        position: 1,
      )
      Fabricate(
        :documentation_sidebar_link,
        sidebar_section: guides,
        title: "Finish",
        href: "/finish",
        position: 2,
      )

      get "/c/#{category.id}/show.json"
      editor = response.parsed_body.fetch("category")
      expect(editor.fetch("doc_category_index").pluck("id")).to eq([guides.id])
      sections = editor.fetch("doc_index_editor_sections")
      expect(sections.pluck("id")).to eq([untitled.id, guides.id])
      expect(editor.fetch("doc_index_hidden_link_counts")).to eq(
        untitled.id.to_s => 1,
        guides.id.to_s => 1,
      )
      expect(sections.pluck("links").map { |links| links.pluck("href") }).to eq(
        [[], %w[/start /finish]],
      )

      messages = MessageBus.track_publish("/categories") { category.publish_category }
      broadcast = messages.sole.data.fetch(:categories).sole
      expect(broadcast.fetch(:doc_category_index)).to eq(editor.fetch("doc_category_index"))
      expect(broadcast).not_to have_key(:doc_index_editor_sections)
      expect(broadcast).not_to have_key(:doc_index_hidden_link_counts)

      changes =
        sections.map do |section|
          {
            id: section.fetch("id"),
            title: section.fetch("text"),
            links:
              section
                .fetch("links")
                .map { |link| { title: link.fetch("text"), href: link.fetch("href") } },
          }
        end
      changes.last[:title] = "Reference"
      put "/categories/#{category.id}.json",
          params: {
            doc_index_topic_id: -1,
            doc_index_revision: editor.fetch("doc_index_revision"),
            doc_index_sections: { sections: changes }.to_json,
          }
      expect(response).to have_http_status(:ok)
      saved = response.parsed_body.fetch("category").fetch("doc_category_index")
      expect(saved.pluck("links").flatten.pluck("href")).to eq(%w[/start /finish])

      topic.update!(visible: true)
      get "/c/#{category.id}/show.json"
      category_data = response.parsed_body.fetch("category")
      expect(category_data.fetch("doc_index_editor_sections")).to be_nil
      expect(category_data.fetch("doc_index_hidden_link_counts")).to be_empty
      restored = category_data.fetch("doc_category_index")
      expect(restored.pluck("text")).to eq(["", "Reference"])
      expect(restored.pluck("links").map { |links| links.pluck("href") }).to eq(
        [[topic.relative_url], ["/start", topic.relative_url, "/finish"]],
      )
    end

    it "keeps a composer selection valid across a category sidebar save" do
      sign_in(admin)
      index = Fabricate(:documentation_index, category:, index_topic_id: -1)
      section = Fabricate(:documentation_sidebar_section, index:)
      get "/c/#{category.id}/show.json"
      editor = response.parsed_body.fetch("category")
      selected_id = editor.fetch("doc_category_index").sole.fetch("id")
      put "/categories/#{category.id}.json",
          params: {
            doc_index_topic_id: -1,
            doc_index_revision: editor.fetch("doc_index_revision"),
            doc_index_sections: {
              sections: [{ id: selected_id, title: "Renamed", links: [] }],
            }.to_json,
          }
      expect(response).to have_http_status(:ok)

      post "/posts.json",
           params: {
             title: "Installing the example tools",
             raw: "Follow these steps to install the example tools.",
             category: category.id,
             doc_sidebar_section_id: selected_id,
           }
      expect(response).to be_successful
      expect(section.sidebar_links.pluck(:topic_id)).to eq([response.parsed_body.fetch("topic_id")])
    end

    it "preserves an existing automatic section on category save without triggering a sync" do
      sign_in(admin)
      topic = Fabricate(:topic, category: category)
      Fabricate(:topic, category: category)
      index =
        Fabricate(
          :documentation_index,
          category:,
          index_topic_id: -1,
          auto_index_include_subcategories: true,
        )
      section = index.sidebar_sections.create!(title: "Topics", position: 0, auto_index: true)
      section.sidebar_links.create!(
        topic:,
        href: topic.relative_url,
        position: 0,
        auto_indexed: true,
      )

      put "/categories/#{category.id}.json",
          params: {
            name: category.name,
            color: category.color,
            text_color: category.text_color,
            doc_index_sections: {
              auto_index_include_subcategories: false,
              force_sync: true,
              sections: [
                {
                  id: section.id,
                  title: "Renamed",
                  links: [{ topic_id: topic.id, href: topic.relative_url }],
                },
              ],
            }.to_json,
          }

      expect(response.status).to eq(200)
      expect(index.reload.auto_index_include_subcategories).to eq(true)
      expect(index.auto_index_section.title).to eq("Renamed")
      expect(index.auto_index_section.sidebar_links.pluck(:topic_id, :auto_indexed)).to eq(
        [[topic.id, true]],
      )
      category_data = response.parsed_body.fetch("category")
      expect(category_data).not_to have_key("doc_category_auto_index_include_subcategories")
      expect(category_data.fetch("doc_index_auto_section_id")).to eq(index.auto_index_section.id)
      section_data = category_data.fetch("doc_category_index").first
      expect(section_data).not_to have_key("auto_index")
      expect(section_data.fetch("links").first).not_to have_key("auto_indexed")
    end

    it "clears the index when empty sections are sent via PUT to indexes endpoint" do
      sign_in(admin)

      put "/documentation/indexes/#{category.id}.json",
          params: {
            sections: [{ title: "Section 1", links: [{ title: "Link 1", href: "/t/test/1" }] }],
          }.to_json,
          headers: {
            "CONTENT_TYPE" => "application/json",
          }

      expect(response.status).to eq(200)
      expect(Documentation::Index.find_by(category_id: category.id)).to be_present

      put "/documentation/indexes/#{category.id}.json",
          params: { sections: [] }.to_json,
          headers: {
            "CONTENT_TYPE" => "application/json",
          }

      expect(response.status).to eq(200)
      expect(Documentation::Index.find_by(category_id: category.id)).to be_nil
    end

    it "returns 400 when sections exceed the limit" do
      sign_in(admin)

      sections =
        (Documentation::Index::MAX_SECTIONS + 1).times.map do |i|
          { title: "Section #{i}", links: [{ title: "Link", href: "/t/s/#{i}" }] }
        end

      put "/documentation/indexes/#{category.id}.json",
          params: { sections: sections }.to_json,
          headers: {
            "CONTENT_TYPE" => "application/json",
          }

      expect(response.status).to eq(400)
      expect(Documentation::Index.find_by(category_id: category.id)).to be_nil
    end

    it "creates a topic-mode index via category save when doc_index_sections is blank" do
      SiteSetting.documentation_index_editor = false
      sign_in(admin)
      topic = Fabricate(:topic, category: category)
      Fabricate(:post, topic: topic)

      put "/categories/#{category.id}.json",
          params: {
            name: category.name,
            color: category.color,
            text_color: category.text_color,
            doc_index_topic_id: topic.id.to_s,
            doc_index_sections: "",
          }

      expect(response.status).to eq(200)

      index = Documentation::Index.find_by(category_id: category.id)
      expect(index).to be_present
      expect(index.index_topic_id).to eq(topic.id)
    end

    context "with nested sections" do
      let(:sections) do
        [
          {
            title: "Guides",
            items: [
              { type: "link", title: "Pages", href: "/pages" },
              {
                type: "section",
                title: "Docs",
                items: [
                  { type: "link", title: "Create a doc", href: "/create" },
                  {
                    type: "section",
                    title: "Sidebar",
                    links: [{ title: "Sidebar items", href: "/sidebar" }],
                  },
                ],
              },
              { type: "link", title: "Reference", href: "/reference" },
            ],
          },
        ]
      end

      before { sign_in(admin) }

      it "round-trips mixed sibling order through Apply" do
        put "/documentation/indexes/#{category.id}.json", params: { sections: }, as: :json

        expect(response.status).to eq(200)
        structure = response.parsed_body["index_structure"]
        expect(structure.first["items"].pluck("text")).to eq(%w[Pages Docs Reference])
        expect(structure.first["items"][1]["items"].pluck("text")).to eq(
          ["Create a doc", "Sidebar"],
        )
        expect(structure.first["items"][1]["items"][1]["links"].pluck("text")).to eq(
          ["Sidebar items"],
        )

        index = Documentation::Index.find_by!(category:)
        guides = index.sidebar_sections.find_by!(title: "Guides")
        docs = index.sidebar_sections.find_by!(title: "Docs")
        sidebar = index.sidebar_sections.find_by!(title: "Sidebar")
        expect([guides.parent_section_id, docs.parent_section_id, sidebar.parent_section_id]).to eq(
          [nil, guides.id, docs.id],
        )
      end

      it "round-trips the same tree through Save Category" do
        put "/categories/#{category.id}.json",
            params: {
              name: category.name,
              color: category.color,
              text_color: category.text_color,
              doc_index_topic_id: -1,
              doc_index_sections: sections.to_json,
            }

        expect(response.status).to eq(200)
        index = Documentation::Index.find_by!(category:)
        expect(index.sidebar_structure.first[:items].pluck(:text)).to eq(%w[Pages Docs Reference])
        expect(index.sidebar_structure.first[:items][1][:items].pluck(:text)).to eq(
          ["Create a doc", "Sidebar"],
        )
      end

      it "rejects a fourth section level before replacing the index" do
        index =
          Documentation::Index.create!(
            category:,
            index_topic_id: Documentation::Index::INDEX_TOPIC_ID_DIRECT,
          )
        existing = index.sidebar_sections.create!(title: "Existing", position: 0)
        sidebar = sections.first[:items][1][:items][1]
        sidebar[:items] = [
          { type: "section", title: "Too deep", links: [{ title: "Link", href: "/link" }] },
        ]
        sidebar.delete(:links)

        put "/documentation/indexes/#{category.id}.json", params: { sections: }, as: :json

        expect(response.status).to eq(400)
        expect(response.parsed_body["errors"]).to eq(
          [I18n.t("documentation.errors.section_depth_limit", max: 3)],
        )
        expect(index.sidebar_sections.pluck(:id)).to eq([existing.id])
      end
    end

    it "creates an index with sections via category save using doc_index_sections" do
      sign_in(admin)

      sections = [{ title: "Via Category", links: [{ title: "Link", href: "/t/test/1" }] }].to_json

      put "/categories/#{category.id}.json",
          params: {
            name: category.name,
            color: category.color,
            text_color: category.text_color,
            doc_index_topic_id: -1,
            doc_index_sections: sections,
          }

      expect(response.status).to eq(200)

      index = Documentation::Index.find_by(category_id: category.id)
      expect(index).to be_present
      expect(index.mode_direct?).to eq(true)
      expect(index.sidebar_sections.count).to eq(1)
      expect(index.sidebar_sections.first.title).to eq("Via Category")
      expect(index.sidebar_sections.first.sidebar_links.first.title).to eq("Link")
    end

    it "switches a topic index to direct mode via category save with the editor enabled" do
      sign_in(admin)
      topic = Fabricate(:topic_with_op, category: category)
      index = Fabricate(:documentation_index, category: category, index_topic: topic)

      put "/categories/#{category.id}.json",
          params: {
            name: category.name,
            color: category.color,
            text_color: category.text_color,
            doc_index_topic_id: "-1",
            doc_index_sections: [
              { title: "Replacement", links: [{ title: "Link", href: "https://example.com" }] },
            ].to_json,
          }

      expect(response.status).to eq(200)
      expect(index.reload).to be_mode_direct
      expect(index.sidebar_sections.pluck(:title)).to eq(["Replacement"])
    end

    it "returns 400 when doc_index_sections contains invalid JSON" do
      sign_in(admin)

      put "/categories/#{category.id}.json",
          params: {
            name: category.name,
            color: category.color,
            text_color: category.text_color,
            doc_index_sections: "not valid json {{{",
          }

      expect(response.status).to eq(400)
    end

    it "returns 400 when doc_index_sections is valid JSON but not an array" do
      sign_in(admin)

      put "/categories/#{category.id}.json",
          params: {
            name: category.name,
            color: category.color,
            text_color: category.text_color,
            doc_index_sections: '{"title":"not an array"}',
          }

      expect(response.status).to eq(400)
    end

    it "rejects doc_index_sections via category save when the index is in topic mode" do
      sign_in(admin)
      topic = Fabricate(:topic, category: category)
      Fabricate(:documentation_index, category: category, index_topic: topic)

      sections = [{ title: "New", links: [{ title: "Link", href: "/t/test/1" }] }].to_json

      put "/categories/#{category.id}.json",
          params: {
            name: category.name,
            color: category.color,
            text_color: category.text_color,
            doc_index_sections: sections,
          }

      expect(response.status).to eq(403)

      index = Documentation::Index.find_by(category_id: category.id)
      expect(index.mode_topic?).to eq(true)
      expect(index.sidebar_sections.count).to eq(0)
    end
  end
end
