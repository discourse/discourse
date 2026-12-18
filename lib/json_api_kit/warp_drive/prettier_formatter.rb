# frozen_string_literal: true

require "open3"

module JsonApiKit
  module WarpDrive
    class PrettierFormatter
      Error = Class.new(WarpDrive::Error)

      SCRIPT = <<~JS
        const { readFileSync } = require("node:fs");
        const prettier = require("prettier");

        (async () => {
          const input = JSON.parse(readFileSync(0, "utf8"));
          const output = {};

          for (const [filepath, content] of Object.entries(input)) {
            const config = (await prettier.resolveConfig(filepath)) ?? {};
            output[filepath] = await prettier.format(content, { ...config, filepath });
          }

          process.stdout.write(JSON.stringify(output));
        })().catch((error) => {
          process.stderr.write(error.stack || String(error));
          process.exit(1);
        });
      JS
      private_constant :SCRIPT

      def initialize(root: Rails.root)
        @root = Pathname(root)
      end

      def format(files)
        return {} if files.empty?

        payload = files.transform_keys(&:to_s)
        stdout, stderr, status =
          Open3.capture3("node", "-e", SCRIPT, stdin_data: JSON.generate(payload), chdir: root.to_s)

        raise Error, "Prettier formatting failed:\n#{stderr}" unless status.success?

        JSON.parse(stdout).transform_keys { Pathname(it) }
      end

      private

      attr_reader :root
    end
  end
end
