# frozen_string_literal: true

RSpec.describe JsonApiKit::Document::RecordAddress do
  subject(:address) { described_class.for(record, urls:) }

  let(:urls) do
    JsonApiKit::Urls.new(
      base: "https://example.com/api",
      current: "https://example.com/api/topics/5",
    )
  end
  let(:record) do
    instance_double(
      JsonApiKit::Record,
      namespace: nil,
      type: "topics",
      id: "5",
      addressable?: addressable,
    )
  end
  let(:addressable) { true }

  describe "#location_header" do
    subject(:header) { address.location_header }

    it "returns the Location header for the record" do
      expect(header).to eq("Location" => "https://example.com/api/topics/5")
    end

    context "when the record is not addressable" do
      let(:addressable) { false }

      it { is_expected.to be_empty }
    end
  end

  describe "#document_links" do
    subject(:links) { address.document_links(self: "https://example.com/api/topics/5") }

    it "returns the supplied document links" do
      expect(links).to eq(self: "https://example.com/api/topics/5")
    end

    context "when the record is not addressable" do
      let(:addressable) { false }

      it { is_expected.to be_empty }
    end
  end

  describe "#resource_links" do
    subject(:links) { address.resource_links }

    it "returns the self link for the record" do
      expect(links).to eq(self: "https://example.com/api/topics/5")
    end

    context "when the record is not addressable" do
      let(:addressable) { false }

      it { is_expected.to be_empty }
    end
  end

  describe "#relationship_links" do
    subject(:links) do
      address.relationship_links(
        "posts",
        parameters: {
          filter: {
            "status" => "open",
          },
        },
        pages: {
          before: nil,
          after: "cursor-1",
        },
      )
    end

    it "returns relationship, related, and page links" do
      expect(links).to eq(
        self: "https://example.com/api/topics/5/relationships/posts?filter[status]=open",
        related: "https://example.com/api/topics/5/posts?filter[status]=open",
        prev: nil,
        next:
          "https://example.com/api/topics/5/relationships/posts?filter[status]=open&page[after]=cursor-1",
      )
    end

    context "when the record is not addressable" do
      let(:addressable) { false }

      it { is_expected.to be_empty }
    end
  end
end
