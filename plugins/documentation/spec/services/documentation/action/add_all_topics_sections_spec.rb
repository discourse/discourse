# frozen_string_literal: true

RSpec.describe Documentation::Action::AddAllTopicsSections do
  subject(:call) { described_class.call(index:, topics:) }

  fab!(:category, :category_with_definition)
  fab!(:index) { Fabricate(:doc_categories_index, category:, index_topic_id: -1) }
  fab!(:topic) { Fabricate(:topic_with_op, category:, title: "Adding the first reference manual") }
  fab!(:second_topic) do
    Fabricate(:topic_with_op, category:, title: "Building a second reference manual")
  end

  let(:topics) { [topic, second_topic] }
  let(:base_title) { I18n.t("documentation.all_topics") }

  def numbered(number)
    I18n.t("documentation.numbered_section", title: base_title, number:)
  end

  def sections_with_topic_ids
    index
      .sidebar_sections
      .reload
      .order(:position)
      .map { |section| [section.title, section.sidebar_links.order(:position).pluck(:topic_id)] }
  end

  it "adds the topics to an All topics section in order" do
    call
    expect(sections_with_topic_ids).to eq([[base_title, [topic.id, second_topic.id]]])
  end

  it "starts a numbered section when one fills up" do
    stub_const(Documentation::Index, :MAX_LINKS_PER_SECTION, 1) do
      call
      expect(sections_with_topic_ids).to eq(
        [[base_title, [topic.id]], [numbered(2), [second_topic.id]]],
      )
    end
  end

  context "when the sidebar already uses some of the titles" do
    before do
      Fabricate(:doc_categories_sidebar_section, index:, title: base_title, position: 0)
      Fabricate(:doc_categories_sidebar_section, index:, title: numbered(2).upcase, position: 1)
    end

    it "skips them, ignoring case" do
      stub_const(Documentation::Index, :MAX_LINKS_PER_SECTION, 1) do
        call
        expect(sections_with_topic_ids).to eq(
          [
            [base_title, []],
            [numbered(2).upcase, []],
            [numbered(3), [topic.id]],
            [numbered(4), [second_topic.id]],
          ],
        )
      end
    end
  end
end
