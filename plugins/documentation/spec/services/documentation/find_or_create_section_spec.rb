# frozen_string_literal: true

RSpec.describe Documentation::FindOrCreateSection do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:category_id) }
    it { is_expected.not_to allow_values(" ", ["Setup"], 1).for(:title) }

    it do
      is_expected.not_to allow_value(
        "a" * (Documentation::SidebarSection::MAX_TITLE_LENGTH + 1),
      ).for(:title)
    end
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:acting_user, :admin)
    fab!(:category)
    fab!(:index) { Fabricate(:doc_categories_index, category:, index_topic_id: -1) }

    let(:params) { { category_id: category.id, title: " Setup " } }
    let(:dependencies) { { guardian: acting_user.guardian } }

    before { SiteSetting.documentation_enabled = true }

    context "without a title" do
      let(:params) { super().except(:title) }

      it { is_expected.to fail_a_contract }
    end

    context "when the category no longer exists" do
      let(:params) { super().merge(category_id: -1) }

      it { is_expected.to fail_to_find_a_model(:category) }
    end

    context "when the user cannot manage the category sidebar" do
      fab!(:acting_user, :user)

      it { is_expected.to fail_a_policy(:can_edit_index) }
    end

    context "when the category has no visual index" do
      fab!(:other_category, :category)
      let(:params) { super().merge(category_id: other_category.id) }

      it { is_expected.to fail_a_policy(:visual_index_active) }
    end

    context "when only a subsection has the requested title" do
      fab!(:parent) { Fabricate(:doc_categories_sidebar_section, index:, title: "Guides") }
      fab!(:child) do
        Fabricate(:doc_categories_sidebar_section, index:, parent_section: parent, title: "Setup")
      end

      it "creates a root section with the normalized title" do
        expect(result).to run_successfully
        expect(index.sidebar_sections).to contain_exactly(parent, child, result.section)
        expect(result.section).to have_attributes(title: "Setup", parent_section_id: nil)
      end
    end

    context "when the root section already exists with different capitalization" do
      fab!(:section) { Fabricate(:doc_categories_sidebar_section, index:, title: "SETUP") }

      it "returns the existing section" do
        expect(result).to run_successfully
        expect(result.section).to eq(section)
      end
    end

    context "when the root section has reached its link limit" do
      fab!(:section) { Fabricate(:doc_categories_sidebar_section, index:, title: "Setup") }

      before do
        Fabricate(
          :doc_categories_sidebar_link,
          sidebar_section: section,
          href: "https://example.com",
        )
      end

      it "rejects the full section" do
        stub_const(Documentation::Index, :MAX_LINKS_PER_SECTION, 1) do
          expect(result).to fail_a_policy(:section_has_room)
        end
      end
    end

    context "when the index has reached its section limit" do
      fab!(:section) { Fabricate(:doc_categories_sidebar_section, index:, title: "Guides") }

      it "rejects a new section and preserves the existing one" do
        stub_const(Documentation::Index, :MAX_SECTIONS, 1) do
          expect(result).to fail_a_policy(:sidebar_has_room)
          expect(index.sidebar_sections).to contain_exactly(section)
        end
      end
    end
  end
end
