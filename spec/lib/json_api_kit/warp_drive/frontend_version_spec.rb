# frozen_string_literal: true

RSpec.describe JsonApiKit::WarpDrive::FrontendVersion do
  subject(:frontend_version) { described_class.new(core_root:) }

  let(:core_root) { Pathname(Dir.mktmpdir) }
  let(:path) { core_root.join("frontend/discourse/app/data/handlers/json-api.ts") }
  let(:source) { "export const JSON_API_VERSION = \"2026-08-31\";\n" }
  let(:later_change) do
    Class
      .new(JsonApiKit::VersionChange) do
        version "2026-10-01"
        description "Later release on the timeline."
        resource(:topics) { renamed_attribute from: :heading, to: :title }
      end
      .new(__FILE__)
  end
  let(:version_changes) { JsonApiKit::VersionChanges.new([later_change]) }

  before do
    freeze_time(Date.new(2026, 10, 15))
    allow(JsonApiKit::VersionChanges).to receive(:core).and_return(version_changes)
    path.dirname.mkpath
    path.write(source)
  end

  after { FileUtils.rm_rf(core_root) }

  describe "#version" do
    subject(:version) { frontend_version.version }

    context "when the pinned date matches a release" do
      let(:source) { "export const JSON_API_VERSION = \"2026-10-01\";\n" }

      it "returns the pinned release" do
        expect(version).to eq(JsonApiKit::ApiVersion.parse("2026-10-01"))
      end
    end

    context "when the pinned date falls between two releases" do
      let(:source) { "export const JSON_API_VERSION = \"2026-09-10\";\n" }

      it "returns the active release" do
        expect(version).to eq(JsonApiKit::ApiVersion.parse("2026-08-31"))
      end
    end

    context "when the file has no JSON_API_VERSION declaration" do
      let(:source) { "export const OTHER = \"2026-08-31\";\n" }

      it "raises InvalidVersion" do
        expect { version }.to raise_error(
          described_class::InvalidVersion,
          /JSON_API_VERSION.*found 0/,
        )
      end
    end

    context "when the file has two JSON_API_VERSION declarations" do
      let(:source) { super() * 2 }

      it "raises InvalidVersion" do
        expect { version }.to raise_error(
          described_class::InvalidVersion,
          /JSON_API_VERSION.*found 2/,
        )
      end
    end

    context "when the pinned date is in the future" do
      let(:source) { "export const JSON_API_VERSION = \"2026-12-01\";\n" }

      it "raises InvalidVersion" do
        expect { version }.to raise_error(
          described_class::InvalidVersion,
          /json-api\.ts pins 2026-12-01:.*today/,
        )
      end
    end
  end

  describe "#edition" do
    subject(:edition) { frontend_version.edition }

    let(:field) { JsonApiKit::Name::Field.new(value: "title", type: "topics") }
    let(:member_name) { edition.glossary.member_name(field).value }

    context "when the pinned release predates a rename" do
      it "uses the previous attribute name" do
        expect(member_name).to eq("heading")
      end
    end

    context "when the pinned release includes the rename" do
      let(:source) { "export const JSON_API_VERSION = \"2026-10-01\";\n" }

      it "uses the current attribute name" do
        expect(member_name).to eq("title")
      end
    end
  end
end
