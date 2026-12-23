# frozen_string_literal: true

RSpec.describe JsonApiKit::Artifacts::Changes do
  subject(:changes) { described_class.new(expected:, actual:) }

  let(:expected) do
    {
      Pathname("dir/unchanged.ts") => "same\n",
      Pathname("dir/outdated.ts") => "new\n",
      Pathname("dir/missing.ts") => "created\n",
    }
  end
  let(:actual) do
    {
      Pathname("dir/unchanged.ts") => "same\n",
      Pathname("dir/outdated.ts") => "old\n",
      Pathname("dir/obsolete.ts") => "removed\n",
    }
  end

  describe "#missing" do
    it "returns expected paths absent from actual" do
      expect(changes.missing).to contain_exactly(Pathname("dir/missing.ts"))
    end
  end

  describe "#outdated" do
    it "returns paths whose content differs" do
      expect(changes.outdated).to contain_exactly(Pathname("dir/outdated.ts"))
    end
  end

  describe "#obsolete" do
    it "returns actual paths absent from expected" do
      expect(changes.obsolete).to contain_exactly(Pathname("dir/obsolete.ts"))
    end
  end

  describe "#writes" do
    it "maps missing and outdated paths to their expected content" do
      expect(changes.writes).to eq(
        Pathname("dir/missing.ts") => "created\n",
        Pathname("dir/outdated.ts") => "new\n",
      )
    end
  end

  describe "#empty?" do
    let(:base_files) { { Pathname("dir/existing.ts") => "same\n" } }
    let(:expected) { base_files }
    let(:actual) { base_files }

    it { is_expected.to be_empty }

    context "when a file is missing" do
      let(:expected) { super().merge(Pathname("dir/missing.ts") => "created\n") }

      it { is_expected.not_to be_empty }
    end

    context "when a file is outdated" do
      let(:actual) { super().merge(Pathname("dir/existing.ts") => "old\n") }

      it { is_expected.not_to be_empty }
    end

    context "when a file is obsolete" do
      let(:actual) { super().merge(Pathname("dir/obsolete.ts") => "removed\n") }

      it { is_expected.not_to be_empty }
    end

    context "when paths differ only before normalization" do
      let(:actual) { { "dir/./existing.ts" => "same\n" } }

      it { is_expected.to be_empty }
    end
  end
end
