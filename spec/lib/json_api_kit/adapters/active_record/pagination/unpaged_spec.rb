# frozen_string_literal: true

RSpec.describe JsonApiKit::Adapters::ActiveRecord::Pagination::Unpaged do
  subject(:page) { JsonApiKit::Adapters::ActiveRecord::Page::Unpaged.new.paginate(scope) }

  fab!(:topic)
  fab!(:posts) { 3.times.map { Fabricate(:post, topic:) } }

  let(:scope) { Post.where(topic_id: topic.id).order(:id) }

  describe "#rows" do
    it "reads every row from the scope" do
      expect(page.rows.map(&:record)).to eq(posts)
    end
  end

  describe "#next" do
    it "returns no cursor" do
      expect(page.next).to be_nil
    end
  end

  describe "#previous" do
    it "returns no cursor" do
      expect(page.previous).to be_nil
    end
  end
end
