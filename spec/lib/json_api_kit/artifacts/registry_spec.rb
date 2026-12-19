# frozen_string_literal: true

RSpec.describe JsonApiKit::Artifacts::Registry do
  subject(:registry) { described_class.new }

  def generator(files:, owned_directories:)
    Struct.new(:files, :owned_directories).new(files, owned_directories)
  end

  describe "#register" do
    subject(:register) do
      registry.register(:warp_drive) { generator(files: {}, owned_directories: []) }
    end

    context "when the same generator name is registered twice" do
      before do
        registry.register(:warp_drive) do
          generator(files: {}, owned_directories: [Pathname("schemas/json-api")])
        end
      end

      it "raises DuplicateGenerator" do
        expect { register }.to raise_error(described_class::DuplicateGenerator, /warp_drive/)
      end
    end
  end

  describe "#plan" do
    subject(:plan) { registry.plan }

    before do
      registry.register(:warp_drive) do
        generator(
          files: {
            Pathname("schemas/json-api/users.ts") => "users\n",
          },
          owned_directories: [Pathname("schemas/json-api")],
        )
      end
      registry.register(:open_api) do
        generator(
          files: {
            Pathname("docs/openapi/spec.json") => "{}\n",
          },
          owned_directories: [Pathname("docs/openapi")],
        )
      end
    end

    it "combines files from every registered generator" do
      expect(plan.files).to eq(
        Pathname("schemas/json-api/users.ts") => "users\n",
        Pathname("docs/openapi/spec.json") => "{}\n",
      )
    end

    it "combines owned directories from every registered generator" do
      expect(plan.owned_directories).to contain_exactly(
        JsonApiKit::Artifacts::OwnedDirectory.new("schemas/json-api"),
        JsonApiKit::Artifacts::OwnedDirectory.new("docs/openapi"),
      )
    end
  end
end
