# frozen_string_literal: true

RSpec.describe Documentation::Sidebar::AddMissingCategoryTopics do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:category_id) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:acting_user, :admin)
    fab!(:category, :category_with_definition)
    fab!(:index) { Fabricate(:doc_categories_index, category:, index_topic_id: -1) }
    fab!(:topic) do
      Fabricate(:topic_with_op, category:, title: "Adding the first reference manual")
    end

    let(:params) { { category_id: category.id } }
    let(:dependencies) { { guardian: acting_user.guardian } }
    let(:messages) { MessageBus.track_publish("/categories") { result } }

    before { SiteSetting.documentation_enabled = true }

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

    context "when the topics exceed the remaining sidebar capacity" do
      it "leaves the topics unsaved" do
        stub_const(Documentation::Index, :MAX_SECTIONS, 0) do
          expect(result).to fail_a_policy(:topics_fit_in_sidebar)
          expect(index.sidebar_sections).to be_empty
        end
      end
    end

    context "with existing topics" do
      it "publishes the completed sidebar once" do
        sections = messages.sole.data.fetch(:categories).sole.fetch(:doc_category_index)
        expect(result).to run_successfully
        expect(sections.pluck("text")).to eq([I18n.t("documentation.all_topics")])
        expect(sections.last.fetch("links").pluck("topic_id")).to eq([topic.id])
      end
    end

    context "when the topic link already exists" do
      before do
        all_topics =
          Fabricate(
            :doc_categories_sidebar_section,
            index:,
            title: I18n.t("documentation.all_topics"),
          )
        Fabricate(
          :doc_categories_sidebar_link,
          sidebar_section: all_topics,
          topic:,
          href: topic.relative_url,
        )
      end

      it "preserves the sidebar without publishing another update" do
        expect { messages }.not_to change(index.sidebar_sections, :count)
        expect(result).to run_successfully
        expect(messages).to be_empty
      end
    end

    context "when the category has no topics to add" do
      before { topic.trash! }

      it "succeeds without publishing anything" do
        expect(messages).to be_empty
        expect(result).to run_successfully
        expect(index.sidebar_sections).to be_empty
      end
    end

    context "when the sidebar is full but no topics are missing" do
      before { topic.trash! }

      it "succeeds without checking capacity" do
        stub_const(Documentation::Index, :MAX_SECTIONS, 0) { expect(result).to run_successfully }
      end
    end

    context "when index activation already publishes the category" do
      let(:dependencies) { super().merge(options: { publish_changes: false }) }

      it "persists the sidebar without a second broadcast" do
        expect(messages).to be_empty
        expect(result).to run_successfully
        expect(index.indexed_topic_ids).to eq([topic.id])
      end
    end
  end
end
