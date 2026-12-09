# frozen_string_literal: true

RSpec.describe Documentation::IndexSaver do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:category_id) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:category, :category_with_definition)

    let(:params) { { category_id: category.id, sections: sections_data } }
    let(:sections_data) { [{ title: "Intro", links: [{ title: "Link 1", href: "/t/slug/1" }] }] }

    let(:dependencies) { {} }

    before { SiteSetting.documentation_enabled = true }

    def build_sections(*sections)
      sections.map do |title, links|
        { title: title, links: links.map { |t, h| { title: t, href: h } } }
      end
    end

    context "when the contract is invalid" do
      let(:params) { { category_id: nil } }

      it { is_expected.to fail_a_contract }
    end

    context "when the category does not exist" do
      let(:params) { { category_id: -999, sections: [] } }

      it { is_expected.to fail_to_find_a_model(:category) }
    end

    context "when a link references a private subcategory topic" do
      fab!(:group)
      fab!(:private_category) do
        Fabricate(:private_category, parent_category: category, group: group)
      end
      fab!(:private_topic) { Fabricate(:topic, category: private_category) }
      fab!(:public_topic) { Fabricate(:topic, category: category) }
      fab!(:index) { Fabricate(:doc_categories_index, category: category, index_topic_id: -1) }
      fab!(:section) { Fabricate(:doc_categories_sidebar_section, index: index, title: "Existing") }
      fab!(:link) do
        Fabricate(
          :doc_categories_sidebar_link,
          sidebar_section: section,
          topic: public_topic,
          href: public_topic.relative_url,
        )
      end

      let(:sections_data) do
        [
          {
            title: "Private",
            links: [{ title: "Private guide", href: private_topic.relative_url }],
          },
        ]
      end

      it "rejects the save without replacing the existing index" do
        expect(result).to fail_a_step(:validate_topic_visibility)
        expect(result["result.step.validate_topic_visibility"].error).to eq(
          I18n.t("documentation.errors.private_topic"),
        )
        expect(index.reload.sidebar_sections.pluck(:id)).to eq([section.id])
        expect(section.sidebar_links.pluck(:id)).to eq([link.id])
      end

      context "when an explicit public topic ID is paired with a private topic URL" do
        let(:sections_data) do
          [
            {
              title: "Private",
              links: [
                { title: "Guide", href: private_topic.relative_url, topic_id: public_topic.id },
              ],
            },
          ]
        end

        it { is_expected.to fail_a_step(:validate_topic_visibility) }
      end

      context "when the private topic is referenced in a nested section" do
        let(:sections_data) do
          [
            {
              title: "Root",
              items: [
                {
                  type: "section",
                  title: "Nested",
                  items: [
                    { type: "link", title: "Guide", href: "/guide", topic_id: private_topic.id },
                  ],
                },
              ],
            },
          ]
        end

        it { is_expected.to fail_a_step(:validate_topic_visibility) }
      end

      context "when the referenced subcategory becomes public" do
        before do
          private_category.set_permissions(everyone: :full)
          private_category.save!
        end

        it { is_expected.to run_successfully }
      end
    end

    context "when a private category indexes its own topic" do
      fab!(:group)
      fab!(:category) { Fabricate(:private_category, group: group) }
      fab!(:topic) { Fabricate(:topic, category: category) }

      let(:sections_data) do
        [{ title: "Private docs", links: [{ title: topic.title, href: topic.relative_url }] }]
      end

      it { is_expected.to run_successfully }
    end

    context "when the index is in topic mode" do
      before do
        topic = Fabricate(:topic, category: category)
        Fabricate(:doc_categories_index, category: category, index_topic: topic)
      end

      it { is_expected.to fail_a_policy(:not_topic_managed) }
    end

    context "when force_direct converts topic mode to direct mode" do
      let(:params) { { category_id: category.id, sections: sections_data, force_direct: true } }

      before do
        topic = Fabricate(:topic, category: category)
        Fabricate(:doc_categories_index, category: category, index_topic: topic)
      end

      it { is_expected.to run_successfully }

      it "switches the index to direct mode" do
        result
        index = Documentation::Index.find_by(category_id: category.id)
        expect(index.mode_direct?).to eq(true)
        expect(index.sidebar_sections.count).to eq(1)
      end
    end

    context "when force_direct is requested with invalid sections" do
      fab!(:index_topic) { Fabricate(:topic_with_op, category: category) }
      fab!(:index) do
        Fabricate(:doc_categories_index, category: category, index_topic: index_topic)
      end

      let(:params) { { category_id: category.id, sections: { invalid: true }, force_direct: true } }

      it "rejects the save without changing the topic-managed index" do
        expect(result).to fail_a_step(:parse_and_validate_sections)
        expect(index.reload.index_topic_id).to eq(index_topic.id)
      end
    end

    context "when a replacement link cannot be persisted" do
      fab!(:index_topic) { Fabricate(:topic_with_op, category: category) }
      fab!(:index) do
        Fabricate(:doc_categories_index, category: category, index_topic: index_topic)
      end
      fab!(:section) { Fabricate(:doc_categories_sidebar_section, index: index, position: 0) }
      fab!(:link) do
        Fabricate(
          :doc_categories_sidebar_link,
          sidebar_section: section,
          title: "Existing",
          href: "/existing",
          position: 0,
        )
      end
      fab!(:deleted_topic) { Fabricate(:topic, category: category) }

      let(:params) do
        {
          category_id: category.id,
          force_direct: true,
          sections: [
            {
              title: "New",
              links: [{ title: "Deleted", href: "/deleted", topic_id: deleted_topic.id }],
            },
          ],
        }
      end

      before { deleted_topic.trash! }

      it "rolls back the mode and replaced sidebar data" do
        expect { result }.to raise_error(ActiveRecord::RecordInvalid)
        expect(index.reload.index_topic_id).to eq(index_topic.id)
        expect(index.sidebar_sections.pluck(:id)).to eq([section.id])
        expect(section.sidebar_links.pluck(:id)).to eq([link.id])
      end
    end

    context "when sections are valid" do
      it { is_expected.to run_successfully }

      it "creates an index in direct mode with sections and links" do
        result
        index = Documentation::Index.find_by(category_id: category.id)
        expect(index).to be_present
        expect(index.mode_direct?).to eq(true)
        expect(index.sidebar_sections.count).to eq(1)
        expect(index.sidebar_sections.first.title).to eq("Intro")
        expect(index.sidebar_sections.first.sidebar_links.first.href).to eq("/t/slug/1")
      end

      it "replaces existing sections on subsequent saves" do
        described_class.call(
          params: {
            category_id: category.id,
            sections: build_sections(["Old", [%w[A /a]]]),
          },
        )
        described_class.call(
          params: {
            category_id: category.id,
            sections: build_sections(["New", [%w[B /b]]]),
          },
        )

        index = Documentation::Index.find_by(category_id: category.id)
        expect(index.sidebar_sections.count).to eq(1)
        expect(index.sidebar_sections.first.title).to eq("New")
      end

      it "returns the index structure in the response" do
        expect(result[:index_structure]).to be_present
      end
    end

    context "when moving retained sections out of a deleted parent" do
      fab!(:index) { Fabricate(:doc_categories_index, category:, index_topic_id: -1) }
      fab!(:old_parent) { Fabricate(:doc_categories_sidebar_section, index:, position: 0) }
      fab!(:second) { Fabricate(:doc_categories_sidebar_section, index:, position: 1) }
      fab!(:child) do
        Fabricate(:doc_categories_sidebar_section, index:, parent_section: old_parent, position: 0)
      end
      let(:sections_data) do
        [
          {
            id: child.id,
            title: "Promoted",
            items: [{ type: "section", id: second.id, title: second.title, links: [] }],
          },
        ]
      end

      it "updates the retained rows' parents and positions and removes the old parent" do
        expect(result).to run_successfully
        expect(index.sidebar_sections.pluck(:id)).to contain_exactly(child.id, second.id)
        expect(child.reload).to have_attributes(
          title: "Promoted",
          parent_section_id: nil,
          position: 0,
        )
        expect(second.reload).to have_attributes(parent_section_id: child.id, position: 0)
      end
    end

    context "when an existing section is submitted twice" do
      fab!(:index) { Fabricate(:doc_categories_index, category:, index_topic_id: -1) }
      fab!(:section) { Fabricate(:doc_categories_sidebar_section, index:) }
      let(:sections_data) do
        [
          {
            id: section.id,
            title: "First",
            items: [{ type: "section", id: section.id, title: "Repeated", links: [] }],
          },
        ]
      end

      it "rejects the duplicate across nesting levels and leaves the original section intact" do
        expect(result).to fail_a_step(:parse_and_validate_sections)
        expect(index.sidebar_sections.pluck(:id, :title)).to eq([[section.id, section.title]])
      end
    end

    context "when an ID references a section from another category" do
      fab!(:other_section, :doc_categories_sidebar_section)
      let(:sections_data) { [{ id: other_section.id, title: "Replacement", links: [] }] }

      it "rejects the ID and leaves both categories intact" do
        original_title = other_section.title
        expect(result).to fail_a_step(:parse_and_validate_sections)
        expect(category.doc_categories_index).to be_nil
        expect(other_section.reload.title).to eq(original_title)
      end
    end

    context "when a retained hidden topic fills a section" do
      fab!(:index) { Fabricate(:doc_categories_index, category:, index_topic_id: -1) }
      fab!(:section) { Fabricate(:doc_categories_sidebar_section, index:) }
      fab!(:hidden_topic) { Fabricate(:topic, category:, visible: false) }
      fab!(:hidden_link) do
        Fabricate(
          :doc_categories_sidebar_link,
          sidebar_section: section,
          topic: hidden_topic,
          href: hidden_topic.relative_url,
        )
      end
      let(:sections_data) do
        [
          {
            id: section.id,
            title: section.title,
            links: [{ title: "Getting started", href: "/start" }],
          },
        ]
      end

      it "rejects the added link and preserves the stored topic" do
        stub_const(Documentation::Index, :MAX_LINKS_PER_SECTION, 1) do
          expect(result).to fail_a_step(:parse_and_validate_sections)
        end
        expect(section.sidebar_links.pluck(:id)).to eq([hidden_link.id])
      end

      context "when the section itself is removed" do
        let(:sections_data) { [{ title: "New section", links: [] }] }

        it "removes its retained hidden link" do
          removed_link_id = hidden_link.id
          expect(result).to run_successfully
          expect(index.sidebar_sections.pluck(:title)).to eq(["New section"])
          expect(Documentation::SidebarLink.exists?(removed_link_id)).to be(false)
        end
      end
    end

    context "when sections_data is blank" do
      let(:sections_data) { [] }

      it { is_expected.to run_successfully }

      it "destroys the index" do
        described_class.call(
          params: {
            category_id: category.id,
            sections: build_sections(["S", [%w[L /l]]]),
          },
        )
        expect(Documentation::Index.find_by(category_id: category.id)).to be_present

        described_class.call(params: { category_id: category.id, sections: [] })
        expect(Documentation::Index.find_by(category_id: category.id)).to be_nil
      end

      it "does not destroy a topic-mode index" do
        topic = Fabricate(:topic, category: category)
        Fabricate(:doc_categories_index, category: category, index_topic: topic)

        result = described_class.call(params: { category_id: category.id, sections: [] })
        expect(Documentation::Index.find_by(category_id: category.id)).to be_present
      end
    end

    context "when sections is a Hash instead of an Array" do
      let(:sections_data) { { title: "Not an array" } }

      it "does not create an index" do
        result
        expect(Documentation::Index.find_by(category_id: category.id)).to be_nil
      end
    end

    context "with limits" do
      it "fails when sections exceed MAX_SECTIONS" do
        sections =
          (Documentation::Index::MAX_SECTIONS + 1).times.map do |i|
            { title: "Section #{i}", links: [{ title: "Link", href: "/t/s/#{i}" }] }
          end

        result = described_class.call(params: { category_id: category.id, sections: sections })
        expect(result).to fail_a_step(:parse_and_validate_sections)
        expect(Documentation::Index.find_by(category_id: category.id)).to be_nil
      end

      it "fails when links in a section exceed MAX_LINKS_PER_SECTION" do
        links =
          (Documentation::Index::MAX_LINKS_PER_SECTION + 1).times.map do |i|
            { title: "Link #{i}", href: "/t/s/#{i}" }
          end

        result =
          described_class.call(
            params: {
              category_id: category.id,
              sections: [{ title: "Big", links: links }],
            },
          )
        expect(result).to fail_a_step(:parse_and_validate_sections)
        expect(Documentation::Index.find_by(category_id: category.id)).to be_nil
      end

      it "allows exactly MAX_SECTIONS sections" do
        sections =
          Documentation::Index::MAX_SECTIONS.times.map do |i|
            { title: "Section #{i}", links: [{ title: "Link", href: "/t/s/#{i}" }] }
          end

        result = described_class.call(params: { category_id: category.id, sections: sections })
        expect(result).to run_successfully

        index = Documentation::Index.find_by(category_id: category.id)
        expect(index.sidebar_sections.count).to eq(Documentation::Index::MAX_SECTIONS)
      end
    end

    context "with filtering" do
      it "allows the first section to have a blank title" do
        sections = [
          { title: "", links: [{ title: "L", href: "/a" }] },
          { title: "Second", links: [{ title: "L", href: "/b" }] },
        ]

        described_class.call(params: { category_id: category.id, sections: sections })

        index = Documentation::Index.find_by(category_id: category.id)
        expect(index.sidebar_sections.count).to eq(2)
        expect(index.sidebar_sections.first.title).to eq("")
        expect(index.sidebar_sections.second.title).to eq("Second")
      end

      it "skips non-first sections with blank titles" do
        sections = [
          { title: "First", links: [{ title: "L", href: "/a" }] },
          { title: "", links: [{ title: "L", href: "/b" }] },
        ]

        described_class.call(params: { category_id: category.id, sections: sections })

        index = Documentation::Index.find_by(category_id: category.id)
        expect(index.sidebar_sections.count).to eq(1)
        expect(index.sidebar_sections.first.title).to eq("First")
      end

      it "skips links with blank hrefs" do
        described_class.call(
          params: {
            category_id: category.id,
            sections: [{ title: "S", links: [{ title: "No URL", href: "" }] }],
          },
        )

        expect(Documentation::Index.find_by(category_id: category.id)).to be_nil
      end

      it "skips links with no title and no topic_id" do
        described_class.call(
          params: {
            category_id: category.id,
            sections: [{ title: "S", links: [{ title: "", href: "https://external.com" }] }],
          },
        )

        expect(Documentation::Index.find_by(category_id: category.id)).to be_nil
      end

      it "destroys an existing index when all sections are filtered out" do
        described_class.call(
          params: {
            category_id: category.id,
            sections: build_sections(["S", [%w[L /l]]]),
          },
        )
        expect(Documentation::Index.find_by(category_id: category.id)).to be_present

        described_class.call(
          params: {
            category_id: category.id,
            sections: [{ title: "S", links: [{ title: "", href: "" }] }],
          },
        )

        expect(Documentation::Index.find_by(category_id: category.id)).to be_nil
      end
    end

    context "with topic links" do
      fab!(:topic) { Fabricate(:topic, category: category, title: "My topic title for testing") }

      it "extracts topic_id from href URLs" do
        described_class.call(
          params: {
            category_id: category.id,
            sections: [
              { title: "S", links: [{ title: "Custom", href: "/t/#{topic.slug}/#{topic.id}" }] },
            ],
          },
        )

        link =
          Documentation::Index
            .find_by(category_id: category.id)
            .sidebar_sections
            .first
            .sidebar_links
            .first
        expect(link.topic_id).to eq(topic.id)
      end

      it "uses explicit topic_id when provided" do
        described_class.call(
          params: {
            category_id: category.id,
            sections: [
              {
                title: "S",
                links: [{ title: "Custom", href: "/t/whatever/999", topic_id: topic.id }],
              },
            ],
          },
        )

        link =
          Documentation::Index
            .find_by(category_id: category.id)
            .sidebar_sections
            .first
            .sidebar_links
            .first
        expect(link.topic_id).to eq(topic.id)
      end

      it "stores nil title when it matches the topic title (auto title)" do
        described_class.call(
          params: {
            category_id: category.id,
            sections: [
              {
                title: "S",
                links: [
                  { title: topic.title, href: "/t/#{topic.slug}/#{topic.id}", topic_id: topic.id },
                ],
              },
            ],
          },
        )

        link =
          Documentation::Index
            .find_by(category_id: category.id)
            .sidebar_sections
            .first
            .sidebar_links
            .first
        expect(link.title).to be_nil
      end

      it "preserves custom title when it differs from the topic title" do
        described_class.call(
          params: {
            category_id: category.id,
            sections: [
              {
                title: "S",
                links: [
                  {
                    title: "Custom Name",
                    href: "/t/#{topic.slug}/#{topic.id}",
                    topic_id: topic.id,
                  },
                ],
              },
            ],
          },
        )

        link =
          Documentation::Index
            .find_by(category_id: category.id)
            .sidebar_sections
            .first
            .sidebar_links
            .first
        expect(link.title).to eq("Custom Name")
      end
    end

    it "ignores legacy icon values on links" do
      described_class.call(
        params: {
          category_id: category.id,
          sections: [{ title: "S", links: [{ title: "L", href: "/a", icon: "book" }] }],
        },
      )

      link =
        Documentation::Index
          .find_by(category_id: category.id)
          .sidebar_sections
          .first
          .sidebar_links
          .first
      expect(link.attributes).not_to have_key("icon")
      expect(link.href).to eq("/a")
      expect(
        Documentation::Index.find_by(category_id: category.id).sidebar_structure.first[:links],
      ).to eq([{ text: "L", href: "/a" }])
    end

    it "rejects adding a child to the automatic section and retains its generated links" do
      topic = Fabricate(:topic, category: category)
      index = Fabricate(:doc_categories_index, category:, index_topic_id: -1)
      section = index.sidebar_sections.create!(title: "Topics", position: 0, auto_index: true)
      section.sidebar_links.create!(
        topic:,
        href: topic.relative_url,
        position: 0,
        auto_indexed: true,
      )

      result =
        described_class.call(
          params: {
            category_id: category.id,
            sections: [
              {
                id: section.id,
                title: "Topics",
                items: [
                  { type: "link", topic_id: topic.id, href: topic.relative_url },
                  { type: "section", title: "Child", links: [{ title: "Guide", href: "/guide" }] },
                ],
              },
            ],
          },
        )

      expect(result).to fail_a_step(:parse_and_validate_sections)
      expect(result["result.step.parse_and_validate_sections"].error).to eq(
        I18n.t("documentation.errors.auto_index_section_cannot_have_subsections"),
      )
      expect(index.reload.auto_index_section).to eq(section)
      expect(section.sidebar_links.pluck(:topic_id, :auto_indexed)).to eq([[topic.id, true]])
    end

    it "rejects moving the automatic section below another section" do
      index = Fabricate(:doc_categories_index, category:, index_topic_id: -1)
      section = Fabricate(:doc_categories_sidebar_section, index:, auto_index: true)
      result =
        described_class.call(
          params: {
            category_id: category.id,
            sections: [
              {
                title: "Parent",
                items: [{ type: "section", id: section.id, title: section.title, links: [] }],
              },
            ],
          },
        )

      expect(result).to fail_a_step(:parse_and_validate_sections)
      expect(result["result.step.parse_and_validate_sections"].error).to eq(
        I18n.t("documentation.errors.auto_index_section_must_be_at_root"),
      )
      expect(index.reload.auto_index_section).to eq(section)
      expect(index.sidebar_sections.count).to eq(1)
    end
  end
end
