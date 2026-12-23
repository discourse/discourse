# frozen_string_literal: true

RSpec.describe JsonApiKit::WarpDrive::PrettierFormatter do
  subject(:formatter) { described_class.new(root:) }

  let(:root) { Pathname(Dir.mktmpdir) }

  after { FileUtils.rm_rf(root) }

  describe "#format" do
    subject(:formatted) { formatter.format(files) }

    context "when files are empty" do
      let(:files) { {} }

      it { is_expected.to be_empty }
    end

    context "when Prettier is installed" do
      let(:prettier_module) { <<~'JS' }
          module.exports = {
            async resolveConfig(filepath) {
              return filepath.endsWith("configured.ts") ? { suffix: ";" } : null;
            },
            async format(content, options) {
              if (content.includes("INVALID")) {
                throw new SyntaxError(`Unexpected token in ${options.filepath}`);
              }
              return `${options.filepath}:${content.trim()}${options.suffix ?? ""}\n`;
            },
          };
        JS
      let(:configured_path) do
        Pathname("frontend/discourse/app/data/schemas/json-api/configured.ts")
      end
      let(:plain_path) { Pathname("frontend/discourse/app/data/schemas/json-api/plain.ts") }
      let(:files) do
        { configured_path => "  export const a = 1  \n", plain_path => "  export const b = 2  \n" }
      end

      before do
        root.join("node_modules/prettier").mkpath
        root.join("node_modules/prettier/index.js").write(prettier_module)
      end

      it "formats every file with its resolved Prettier configuration" do
        expect(formatted).to eq(
          configured_path => "#{configured_path}:export const a = 1;\n",
          plain_path => "#{plain_path}:export const b = 2\n",
        )
      end

      context "when formatting fails" do
        let(:files) do
          { Pathname("frontend/discourse/app/data/schemas/json-api/broken.ts") => "INVALID\n" }
        end

        it "raises PrettierFormatter::Error" do
          expect { formatted }.to raise_error(
            described_class::Error,
            %r{Unexpected token in frontend/discourse/app/data/schemas/json-api/broken\.ts},
          )
        end
      end
    end
  end
end
