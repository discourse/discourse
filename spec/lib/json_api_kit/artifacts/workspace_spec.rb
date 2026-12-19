# frozen_string_literal: true

RSpec.describe JsonApiKit::Artifacts::Workspace do
  subject(:workspace) { described_class.new(owned_directories:, root:) }

  let(:root) { Pathname(Dir.mktmpdir) }
  let(:owned_directories) { [Pathname("a/json-api"), Pathname("b/json-api")] }

  after { FileUtils.rm_rf(root) }

  describe "#read" do
    subject(:files) { workspace.read }

    before do
      root.join("a/json-api").mkpath
      root.join("a/json-api/users.ts").write("users\n")
      root.join("a/other.ts").write("handwritten\n")
    end

    it "reads only files inside the owned directories" do
      expect(files).to eq(Pathname("a/json-api/users.ts") => "users\n")
    end

    context "when a file inside an owned directory is a symlink" do
      let(:external_file) { root.join("handwritten.ts") }

      before do
        external_file.write("keep\n")
        File.symlink(external_file, root.join("a/json-api/linked.ts"))
      end

      it "raises UnsafePath" do
        expect { files }.to raise_error(described_class::UnsafePath, /linked\.ts/)
      end
    end

    context "when an owned directory is a symlink" do
      let(:handwritten_dir) { root.join("handwritten") }
      let(:owned_directories) { [Pathname("a/linked-json-api")] }

      before do
        handwritten_dir.mkpath
        handwritten_dir.join("custom.ts").write("keep\n")
        File.symlink(handwritten_dir, root.join("a/linked-json-api"))
      end

      it "raises UnsafePath" do
        expect { files }.to raise_error(described_class::UnsafePath, /linked-json-api/)
      end
    end

    context "when an ancestor between a plugin root and the owned directory is a symlink" do
      let(:core_schemas) { root.join("frontend/discourse/app/data/schemas") }
      let(:owned_directories) { [Pathname("plugins/example/assets/schemas/json-api")] }

      before do
        core_schemas.join("json-api").mkpath
        core_schemas.join("json-api/users.ts").write("users\n")
        root.join("plugins/example/assets").mkpath
        File.symlink(core_schemas, root.join("plugins/example/assets/schemas"))
      end

      it "raises UnsafePath" do
        expect { files }.to raise_error(
          described_class::UnsafePath,
          %r{plugins/example/assets/schemas},
        )
      end
    end

    context "when a plugin root itself is a symlink" do
      let(:external_plugin) { Pathname(Dir.mktmpdir) }
      let(:owned_directories) { [Pathname("plugins/linked-plugin/assets/schemas/json-api")] }

      before do
        external_plugin.join("assets/schemas/json-api").mkpath
        external_plugin.join("assets/schemas/json-api/queries.ts").write("queries\n")
        root.join("plugins").mkpath
        File.symlink(external_plugin, root.join("plugins/linked-plugin"))
      end

      after { FileUtils.rm_rf(external_plugin) }

      it "reads files inside the symlinked plugin" do
        expect(files).to eq(
          Pathname("plugins/linked-plugin/assets/schemas/json-api/queries.ts") => "queries\n",
        )
      end
    end
  end

  describe "#apply" do
    subject(:apply) { workspace.apply(changes) }

    let(:changes) { JsonApiKit::Artifacts::Changes.new(expected:, actual:) }
    let(:expected) do
      { Pathname("a/json-api/new.ts") => "new\n", Pathname("a/json-api/changed.ts") => "v2\n" }
    end
    let(:actual) do
      { Pathname("a/json-api/changed.ts") => "v1\n", Pathname("b/json-api/obsolete.ts") => "old\n" }
    end

    before do
      root.join("a/json-api").mkpath
      root.join("a/json-api/changed.ts").write("v1\n")
      root.join("b/json-api").mkpath
      root.join("b/json-api/obsolete.ts").write("old\n")
    end

    it "writes missing files" do
      expect { apply }.to change { root.join("a/json-api/new.ts").exist? }.to(true)
    end

    it "updates outdated files" do
      expect { apply }.to change { root.join("a/json-api/changed.ts").read }.from("v1\n").to("v2\n")
    end

    it "deletes obsolete files" do
      expect { apply }.to change { root.join("b/json-api/obsolete.ts").exist? }.to(false)
    end

    it "removes empty owned directories" do
      expect { apply }.to change { root.join("b/json-api").exist? }.to(false)
    end

    it "preserves unowned parent directories" do
      expect { apply }.not_to change { root.join("b").exist? }
    end

    context "when the last file in a nested directory is obsolete" do
      let(:expected) { {} }
      let(:actual) { { Pathname("b/json-api/nested/obsolete.ts") => "old\n" } }

      before do
        root.join("b/json-api/obsolete.ts").delete
        root.join("b/json-api/nested").mkpath
        root.join("b/json-api/nested/obsolete.ts").write("old\n")
      end

      it "removes empty nested directories up to the owned directory" do
        expect { apply }.to change { root.join("b/json-api").exist? }.to(false)
      end

      it "preserves unowned parent directories" do
        expect { apply }.not_to change { root.join("b").exist? }
      end
    end

    context "when a sibling file remains in an ancestor directory" do
      let(:expected) { { Pathname("b/json-api/keep.ts") => "keep\n" } }
      let(:actual) do
        {
          Pathname("b/json-api/keep.ts") => "keep\n",
          Pathname("b/json-api/nested/obsolete.ts") => "old\n",
        }
      end

      before do
        root.join("b/json-api/obsolete.ts").delete
        root.join("b/json-api/keep.ts").write("keep\n")
        root.join("b/json-api/nested").mkpath
        root.join("b/json-api/nested/obsolete.ts").write("old\n")
      end

      it "removes the empty nested directory" do
        expect { apply }.to change { root.join("b/json-api/nested").exist? }.to(false)
      end

      it "stops pruning at the non-empty ancestor directory" do
        expect { apply }.not_to change { root.join("b/json-api").exist? }
      end
    end

    context "when an existing file is a hard link to an external file" do
      let(:external_file) { root.join("handwritten.ts") }
      let(:expected) { { Pathname("a/json-api/changed.ts") => "v2\n" } }
      let(:actual) { { Pathname("a/json-api/changed.ts") => "v1\n" } }

      before do
        root.join("a/json-api/changed.ts").delete
        external_file.write("v1\n")
        File.link(external_file, root.join("a/json-api/changed.ts"))
      end

      it "writes the new content to the owned file" do
        expect { apply }.to change { root.join("a/json-api/changed.ts").read }.to("v2\n")
      end

      it "leaves the external file untouched" do
        expect { apply }.not_to change { external_file.read }
      end
    end

    context "when a later write destination is a symlink" do
      let(:external_file) { root.join("handwritten.ts") }
      let(:expected) do
        {
          Pathname("a/json-api/first.ts") => "first\n",
          Pathname("a/json-api/second.ts") => "overwritten\n",
        }
      end
      let(:actual) { {} }

      before do
        external_file.write("original\n")
        File.symlink(external_file, root.join("a/json-api/second.ts"))
      end

      it "raises UnsafePath" do
        expect { apply }.to raise_error(described_class::UnsafePath, /second\.ts/)
      end

      it "leaves earlier write destinations untouched" do
        expect { apply }.to raise_error(described_class::UnsafePath).and not_change {
                root.join("a/json-api/first.ts").exist?
              }
      end

      it "leaves the symlink target untouched" do
        expect { apply }.to raise_error(described_class::UnsafePath).and not_change {
                external_file.read
              }
      end
    end

    context "when an owned directory is a symlink" do
      let(:handwritten_dir) { root.join("handwritten") }
      let(:owned_directories) { [Pathname("a/linked-json-api")] }
      let(:expected) { { Pathname("a/linked-json-api/users.ts") => "overwritten\n" } }
      let(:actual) { {} }

      before do
        handwritten_dir.mkpath
        File.symlink(handwritten_dir, root.join("a/linked-json-api"))
      end

      it "raises UnsafePath" do
        expect { apply }.to raise_error(described_class::UnsafePath, /linked-json-api/)
      end
    end

    context "when an intermediate directory inside an owned directory is a symlink" do
      let(:handwritten_dir) { root.join("handwritten") }
      let(:expected) { { Pathname("a/json-api/nested/users.ts") => "overwritten\n" } }
      let(:actual) { {} }

      before do
        handwritten_dir.mkpath
        File.symlink(handwritten_dir, root.join("a/json-api/nested"))
      end

      it "raises UnsafePath" do
        expect { apply }.to raise_error(described_class::UnsafePath, %r{nested/users\.ts})
      end
    end

    context "when a deletion target is a symlink" do
      let(:external_file) { root.join("handwritten.ts") }
      let(:expected) { { Pathname("a/json-api/first.ts") => "first\n" } }
      let(:actual) { { Pathname("a/json-api/linked.ts") => "original\n" } }

      before do
        external_file.write("original\n")
        File.symlink(external_file, root.join("a/json-api/linked.ts"))
      end

      it "raises UnsafePath" do
        expect { apply }.to raise_error(described_class::UnsafePath, /linked\.ts/)
      end

      it "leaves write destinations untouched" do
        expect { apply }.to raise_error(described_class::UnsafePath).and not_change {
                root.join("a/json-api/first.ts").exist?
              }
      end
    end

    context "when a write targets a path outside owned directories" do
      let(:expected) { { Pathname("a/outside.ts") => "bad\n" } }
      let(:actual) { {} }

      it "raises UnsafePath" do
        expect { apply }.to raise_error(described_class::UnsafePath, /outside\.ts/)
      end
    end

    context "when a deletion targets a path outside owned directories" do
      let(:expected) { {} }
      let(:actual) { { Pathname("a/outside.ts") => "bad\n" } }

      it "raises UnsafePath" do
        expect { apply }.to raise_error(described_class::UnsafePath, /outside\.ts/)
      end
    end

    context "when a directory occupies a write destination" do
      let(:expected) { { Pathname("a/json-api/second.ts") => "v2\n" } }
      let(:actual) { {} }

      before { root.join("a/json-api/second.ts").mkpath }

      it "raises UnsafePath" do
        expect { apply }.to raise_error(described_class::UnsafePath, /second\.ts/)
      end
    end

    context "when a file blocks a parent directory for a write destination" do
      let(:expected) { { Pathname("a/json-api/nested/second.ts") => "v2\n" } }
      let(:actual) { {} }

      before { root.join("a/json-api/nested").write("blocker\n") }

      it "raises UnsafePath" do
        expect { apply }.to raise_error(described_class::UnsafePath, /nested/)
      end
    end

    context "when a regular file occupies an owned directory" do
      let(:expected) { { Pathname("b/json-api/second.ts") => "v2\n" } }
      let(:actual) { {} }

      before do
        FileUtils.rm_rf(root.join("b/json-api"))
        root.join("b/json-api").write("blocker\n")
      end

      it "raises UnsafePath" do
        expect { apply }.to raise_error(described_class::UnsafePath, %r{b/json-api})
      end
    end

    context "when a plugin root itself is a symlink" do
      let(:external_plugin) { Pathname(Dir.mktmpdir) }
      let(:owned_directories) { [Pathname("plugins/linked-plugin/assets/schemas/json-api")] }
      let(:expected) do
        { Pathname("plugins/linked-plugin/assets/schemas/json-api/queries.ts") => "queries\n" }
      end
      let(:actual) { {} }

      before do
        root.join("plugins").mkpath
        File.symlink(external_plugin, root.join("plugins/linked-plugin"))
      end

      after { FileUtils.rm_rf(external_plugin) }

      it "writes files inside the symlinked plugin" do
        expect { apply }.to change {
          external_plugin.join("assets/schemas/json-api/queries.ts").exist?
        }.to(true)
      end
    end

    context "when the owned directory is a symlinked plugin root" do
      let(:external_plugin) { Pathname(Dir.mktmpdir) }
      let(:owned_directories) { [Pathname("plugins/linked-plugin")] }
      let(:expected) { {} }
      let(:actual) { { Pathname("plugins/linked-plugin/obsolete.ts") => "old\n" } }

      before do
        external_plugin.join("obsolete.ts").write("old\n")
        root.join("plugins").mkpath
        File.symlink(external_plugin, root.join("plugins/linked-plugin"))
      end

      after { FileUtils.rm_rf(external_plugin) }

      it "deletes the obsolete file" do
        expect { apply }.to change { external_plugin.join("obsolete.ts").exist? }.to(false)
      end

      it "keeps the plugin root symlink" do
        expect { apply }.not_to change { root.join("plugins/linked-plugin").symlink? }
      end
    end

    context "when a plugin root symlink is dangling" do
      let(:owned_directories) { [Pathname("plugins/linked-plugin/assets/json-api")] }
      let(:expected) { { Pathname("plugins/linked-plugin/assets/json-api/items.ts") => "x\n" } }
      let(:actual) { {} }

      before do
        root.join("plugins").mkpath
        File.symlink(root.join("missing-plugin"), root.join("plugins/linked-plugin"))
      end

      it "raises UnsafePath" do
        expect { apply }.to raise_error(described_class::UnsafePath, %r{plugins/linked-plugin})
      end
    end
  end
end
