# frozen_string_literal: true

RSpec::Matchers.alias_matcher :contain_path, :be_contains
RSpec::Matchers.alias_matcher :contain_directory, :be_contains_directory
RSpec::Matchers.alias_matcher :overlap, :be_overlaps

RSpec.describe JsonApiKit::Artifacts::OwnedDirectory do
  subject(:directory) { described_class.new(raw_path) }

  let(:raw_path) { "schemas/json-api" }

  describe ".new" do
    context "when given a repository-relative subdirectory" do
      let(:raw_path) { "schemas/./json-api/" }

      it "normalizes the path" do
        expect(directory.path).to eq(Pathname("schemas/json-api"))
      end
    end

    context "when given the repository root" do
      let(:raw_path) { "." }

      it "raises Invalid" do
        expect { directory }.to raise_error(described_class::Invalid, /Owned directory \. must/)
      end
    end

    context "when given a path escaping the repository root" do
      let(:raw_path) { "../outside" }

      it "raises Invalid" do
        expect { directory }.to raise_error(described_class::Invalid, /outside/)
      end
    end

    context "when given an absolute path" do
      let(:raw_path) { "/tmp/out" }

      it "raises Invalid" do
        expect { directory }.to raise_error(described_class::Invalid, %r{/tmp/out})
      end
    end
  end

  describe ".wrap" do
    subject(:wrapped) { described_class.wrap(value) }

    context "when given an OwnedDirectory" do
      let(:value) { directory }

      it "returns the same instance" do
        expect(wrapped).to equal(directory)
      end
    end

    context "when given a Pathname" do
      let(:value) { Pathname("schemas/json-api") }

      it "wraps the Pathname" do
        expect(wrapped).to eq(directory)
      end
    end
  end

  describe "#contains?" do
    it { is_expected.to contain_path("schemas/json-api/users.ts") }
    it { is_expected.not_to contain_path("schemas/json-api") }
    it { is_expected.not_to contain_path("schemas/json-api-old/users.ts") }
    it { is_expected.not_to contain_path("schemas/json-api/../users.ts") }
    it { is_expected.not_to contain_path("/schemas/json-api/users.ts") }
  end

  describe "#contains_directory?" do
    it { is_expected.to contain_directory("schemas/json-api") }
    it { is_expected.to contain_directory("schemas/json-api/nested") }
    it { is_expected.not_to contain_directory("schemas") }
  end

  describe "#overlaps?" do
    it { is_expected.to overlap(described_class.new("schemas/json-api")) }
    it { is_expected.to overlap(described_class.new("schemas")) }
    it { is_expected.to overlap(described_class.new("schemas/json-api/nested")) }
    it { is_expected.not_to overlap(described_class.new("schemas/json-api-old")) }
  end

  describe "#==" do
    let(:raw_path) { "a/json-api" }

    it "compares paths after normalization" do
      expect(directory).to eq(described_class.new("a/./json-api"))
    end
  end
end
