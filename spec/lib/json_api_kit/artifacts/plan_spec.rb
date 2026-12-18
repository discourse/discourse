# frozen_string_literal: true

RSpec.describe JsonApiKit::Artifacts::Plan do
  subject(:plan) { described_class.new }

  let(:owned_directories) { [Pathname("schemas/json-api")] }
  let(:files) { { "schemas/json-api/./users.ts" => "users\n" } }
  let(:artifact_generator) { generator(files:, owned_directories:) }

  def generator(files:, owned_directories:)
    Struct.new(:files, :owned_directories).new(files, owned_directories)
  end

  describe "#add" do
    subject(:add) { plan.add(:warp_drive, artifact_generator) }

    it "records emitted files" do
      expect { add }.to change(plan, :files).to(Pathname("schemas/json-api/users.ts") => "users\n")
    end

    it "records owned directories" do
      expect { add }.to change(plan, :owned_directories).to(
        [JsonApiKit::Artifacts::OwnedDirectory.new("schemas/json-api")],
      )
    end

    context "when a generator emits two paths that normalize to the same file" do
      let(:files) do
        { "schemas/json-api/users.ts" => "a\n", "schemas/json-api/./users.ts" => "b\n" }
      end

      it "raises Collision" do
        expect { add }.to raise_error(described_class::Collision, %r{schemas/json-api/users\.ts})
      end
    end

    context "when a generator emits a parent file before a nested file" do
      let(:files) do
        { "schemas/json-api/items" => "file\n", "schemas/json-api/items/index.ts" => "nested\n" }
      end

      it "raises Collision" do
        expect { add }.to raise_error(described_class::Collision, %r{schemas/json-api/items})
      end
    end

    context "when a generator emits a nested file before its parent file" do
      let(:files) do
        { "schemas/json-api/items/index.ts" => "nested\n", "schemas/json-api/items" => "file\n" }
      end

      it "raises Collision" do
        expect { add }.to raise_error(described_class::Collision, %r{schemas/json-api/items})
      end
    end

    context "when a generator emits a file outside its owned directories" do
      let(:files) { { Pathname("other/users.ts") => "users\n" } }

      it "raises UnownedPath" do
        expect { add }.to raise_error(described_class::UnownedPath, %r{other/users\.ts})
      end
    end

    context "when a generator emits a file inside another generator's owned directory" do
      let(:files) { { Pathname("docs/openapi/spec.json") => "{}\n" } }

      before do
        plan.add(:open_api, generator(files: {}, owned_directories: [Pathname("docs/openapi")]))
      end

      it "raises UnownedPath" do
        expect { add }.to raise_error(described_class::UnownedPath, %r{docs/openapi/spec\.json})
      end
    end

    context "when a generator claims overlapping owned directories" do
      let(:owned_directories) { [Pathname("schemas"), Pathname("schemas/json-api")] }
      let(:files) { {} }

      it "raises Collision" do
        expect { add }.to raise_error(described_class::Collision, /schemas/)
      end
    end

    context "when another generator claims an overlapping owned directory" do
      let(:artifact_generator) do
        Class
          .new do
            def owned_directories = [Pathname("schemas/json-api")]

            def files = raise("should not evaluate files")
          end
          .new
      end

      before { plan.add(:outer, generator(files: {}, owned_directories: [Pathname("schemas")])) }

      it "raises Collision before requesting files" do
        expect { add }.to raise_error(described_class::Collision, /schemas/)
      end
    end

    context "when owned directories are added out of order" do
      let(:owned_directories) { [Pathname("z/json-api"), Pathname("a/json-api")] }
      let(:files) { {} }

      it "returns owned directories sorted by path" do
        expect { add }.to change(plan, :owned_directories).to(
          [
            JsonApiKit::Artifacts::OwnedDirectory.new("a/json-api"),
            JsonApiKit::Artifacts::OwnedDirectory.new("z/json-api"),
          ],
        )
      end
    end
  end
end
