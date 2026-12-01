# frozen_string_literal: true

describe Jobs::DocumentationRefreshIndex do
  fab!(:category, :category_with_definition)

  subject(:job) { described_class.new }

  it "raises when the category id is missing" do
    expect { job.execute({}) }.to raise_error(Discourse::InvalidParameters)
  end

  it "processes a job queued under the standalone plugin name" do
    index_topic = Fabricate(:topic_with_op, category:)
    index_topic.first_post.update!(raw: "## Docs\n\n* [Guide](https://example.com/guide)")
    index_topic.first_post.rebake!
    index = Fabricate(:doc_categories_index, category:, index_topic:)
    SiteSetting.documentation_enabled = true

    Sidekiq::Testing.inline! do
      Sidekiq::Client.push(
        "class" => "Jobs::DocCategoriesRefreshIndex",
        "args" => [{ "category_id" => category.id }],
      )
    end

    expect(index.sidebar_sections.pluck(:title)).to eq(["Docs"])
  end

  it "delegates to the index refresher" do
    allow(Documentation::IndexStructureRefresher).to receive(:call).and_call_original

    job.execute(category_id: category.id)

    expect(Documentation::IndexStructureRefresher).to have_received(:call).with(
      params: {
        category_id: category.id,
      },
    )
  end
end
