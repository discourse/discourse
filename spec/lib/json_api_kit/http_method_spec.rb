# frozen_string_literal: true

RSpec.describe JsonApiKit::HttpMethod do
  describe ".from_verb" do
    subject(:methods) { described_class.from_verb(verb) }

    context "with multiple supported verbs" do
      let(:verb) { "GET|DELETE" }

      it "returns a frozen array with one HttpMethod per verb" do
        expect(methods).to eq([described_class::GET, described_class::DELETE]).and be_frozen
      end
    end

    context "with an empty verb" do
      let(:verb) { "" }

      it "raises Unsupported" do
        expect { methods }.to raise_error(described_class::Unsupported, /HTTP method/i)
      end
    end

    context "with an unsupported verb" do
      let(:verb) { "GET|PUT" }

      it "raises Unsupported" do
        expect { methods }.to raise_error(described_class::Unsupported, /PUT/)
      end
    end
  end

  describe ".for" do
    subject(:http_method) { described_class.for(value) }

    context "when given an HttpMethod instance" do
      let(:value) { described_class::POST }

      it "returns the same instance" do
        expect(http_method).to equal(value)
      end
    end

    context "when given a string or symbol" do
      let(:value) { :head }

      it "normalizes to an uppercase HttpMethod" do
        expect(http_method).to eq(described_class.new("HEAD"))
      end
    end
  end

  describe "#supported?" do
    it "returns true only for GET, POST, PATCH, and DELETE" do
      expect(
        %w[GET POST PATCH DELETE HEAD PUT].select { described_class.new(it).supported? },
      ).to eq(%w[GET POST PATCH DELETE])
    end
  end

  describe "predicates" do
    it "matches the corresponding HTTP method", :aggregate_failures do
      expect(described_class::GET).to be_get
      expect(described_class::POST).to be_post
      expect(described_class::PATCH).to be_patch
      expect(described_class::DELETE).to be_delete
    end
  end
end
