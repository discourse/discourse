# frozen_string_literal: true

describe Jobs::DocumentationAutoIndex do
  subject(:job) { described_class.new }

  it "raises when action is missing" do
    expect { job.execute({}) }.to raise_error(Discourse::InvalidParameters)
  end

  it "raises when action is invalid" do
    expect { job.execute(action: "invalid") }.to raise_error(Discourse::InvalidParameters)
  end

  it "processes a job queued under the standalone plugin name" do
    category = Fabricate(:category_with_definition)
    topic = Fabricate(:topic, category:)
    index =
      Fabricate(
        :doc_categories_index,
        category:,
        index_topic_id: Documentation::Index::INDEX_TOPIC_ID_DIRECT,
      )
    section = Fabricate(:doc_categories_sidebar_section, index:, auto_index: true)
    SiteSetting.documentation_enabled = true

    Sidekiq::Testing.inline! do
      Sidekiq::Client.push(
        "class" => "Jobs::DocCategoriesAutoIndex",
        "args" => [{ "action" => "add", "topic_id" => topic.id }],
      )
    end

    expect(section.sidebar_links.pluck(:topic_id)).to eq([topic.id])
  end

  it "calls AddTopic service for the add action" do
    allow(Documentation::AutoIndexer::AddTopic).to receive(:call).and_return(true)

    job.execute(action: "add", topic_id: 1)

    expect(Documentation::AutoIndexer::AddTopic).to have_received(:call).with(
      params: {
        topic_id: 1,
      },
    )
  end

  it "raises when add action is missing topic_id" do
    expect { job.execute(action: "add") }.to raise_error(Discourse::InvalidParameters)
  end

  it "calls RemoveTopic service for the remove action" do
    allow(Documentation::AutoIndexer::RemoveTopic).to receive(:call).and_return(true)

    job.execute(action: "remove", topic_id: 1)

    expect(Documentation::AutoIndexer::RemoveTopic).to have_received(:call).with(
      params: {
        topic_id: 1,
      },
    )
  end

  it "raises when remove action is missing topic_id" do
    expect { job.execute(action: "remove") }.to raise_error(Discourse::InvalidParameters)
  end

  it "calls Sync service for the sync action" do
    allow(Documentation::AutoIndexer::Sync).to receive(:call).and_return(true)

    job.execute(action: "sync", index_id: 1)

    expect(Documentation::AutoIndexer::Sync).to have_received(:call).with(params: { index_id: 1 })
  end

  it "raises when sync action is missing index_id" do
    expect { job.execute(action: "sync") }.to raise_error(Discourse::InvalidParameters)
  end
end
