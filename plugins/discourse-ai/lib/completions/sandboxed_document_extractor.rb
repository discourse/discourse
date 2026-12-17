# frozen_string_literal: true

require "json"
require "rbconfig"
require "discourse/safe_exec"

module DiscourseAi
  module Completions
    class SandboxedDocumentExtractor
      SCRIPT_PATH = File.expand_path("../../script/extract_document_text", __dir__)
      CORE_LIB_PATH = Rails.root.join("lib").to_s
      PLUGIN_LIB_PATH = File.expand_path("..", __dir__)
      DYNAMIC_LINKER_CACHE_PATH = "/etc/ld.so.cache"

      DEFAULT_TIMEOUT_SECONDS = 10
      DEFAULT_CPU_SECONDS = 10
      DEFAULT_MEMORY_BYTES = 512 * 1024 * 1024
      DEFAULT_MAX_OUTPUT_BYTES = 5 * 1024 * 1024
      DEFAULT_OPEN_FILES = 64

      PDF_TIMEOUT_SECONDS = 15
      PDF_CPU_SECONDS = 15
      PDF_MAX_OUTPUT_BYTES = 20 * 1024 * 1024

      FORMAT_GEMS = {
        "docx" => %w[activesupport nokogiri rubyzip].freeze,
        "xlsx" => %w[activesupport nokogiri rubyzip].freeze,
        "odt" => %w[activesupport nokogiri rubyzip].freeze,
        "ods" => %w[activesupport nokogiri rubyzip].freeze,
        "rtf" => %w[activesupport].freeze,
        "html" => %w[activesupport nokogiri].freeze,
        "pdf" => %w[pdf-reader].freeze,
      }.freeze

      def self.extract_text(
        format,
        path,
        timeout: DEFAULT_TIMEOUT_SECONDS,
        cpu_seconds: DEFAULT_CPU_SECONDS,
        memory_bytes: DEFAULT_MEMORY_BYTES,
        max_output_bytes: DEFAULT_MAX_OUTPUT_BYTES
      )
        run(format, path, timeout:, cpu_seconds:, memory_bytes:, max_output_bytes:).force_encoding(
          Encoding::UTF_8,
        )
      end

      def self.extract_pdf_pages(
        path,
        timeout: PDF_TIMEOUT_SECONDS,
        cpu_seconds: PDF_CPU_SECONDS,
        memory_bytes: DEFAULT_MEMORY_BYTES,
        max_output_bytes: PDF_MAX_OUTPUT_BYTES
      )
        output = run("pdf", path, timeout:, cpu_seconds:, memory_bytes:, max_output_bytes:)
        JSON.parse(output)
      end

      def self.run(format, path, timeout:, cpu_seconds:, memory_bytes:, max_output_bytes:)
        gem_names =
          FORMAT_GEMS.fetch(format) { raise ArgumentError, "Unsupported format: #{format}" }
        specs = collect_gem_specs(gem_names)
        load_paths = [CORE_LIB_PATH, PLUGIN_LIB_PATH, *specs.flat_map(&:full_require_paths)].uniq
        gem_roots = specs.map(&:full_gem_path).uniq

        read_paths =
          Discourse::SafeExec.existing_paths(
            [
              *Discourse::SafeExec.default_read_paths,
              DYNAMIC_LINKER_CACHE_PATH,
              RbConfig::CONFIG["rubylibprefix"],
              RbConfig::CONFIG["rubyarchdir"],
              CORE_LIB_PATH,
              PLUGIN_LIB_PATH,
              SCRIPT_PATH,
              *gem_roots,
              path,
            ],
          )
        execute_paths =
          Discourse::SafeExec.existing_paths(
            [*Discourse::SafeExec.default_execute_paths, File.dirname(RbConfig.ruby)],
          )

        rlimits = { cpu_seconds:, file_size_bytes: 0, open_files: DEFAULT_OPEN_FILES }
        rlimits[:memory_bytes] = memory_bytes if !RUBY_PLATFORM.include?("darwin")

        extra_args =
          format == "html" ? ["--allowed-href-schemes", SiteSetting.allowed_href_schemes.to_s] : []

        Discourse::SafeExec.capture(
          RbConfig.ruby,
          "--disable-gems",
          *load_paths.flat_map { |dir| ["-I", dir] },
          SCRIPT_PATH,
          format,
          path,
          *extra_args,
          read: read_paths,
          execute: execute_paths,
          timeout:,
          env: {
            "PATH" => ENV["PATH"].to_s,
            "HOME" => "/tmp",
            "TMPDIR" => "/tmp",
            "MALLOC_ARENA_MAX" => "2",
          },
          unsetenv_others: true,
          rlimits:,
          seccomp_deny_network: true,
          seccomp_deny_child_processes: true,
          max_output_bytes:,
          failure_message: "Failed to extract #{format} document text",
        )
      end
      private_class_method :run

      def self.collect_gem_specs(root_names)
        collected = {}
        queue = root_names.dup

        while (name = queue.shift)
          next if collected.key?(name)

          spec = Gem.loaded_specs[name]
          next if spec.nil?

          collected[name] = spec
          spec.runtime_dependencies.each { |dep| queue << dep.name unless collected.key?(dep.name) }
        end

        collected.values
      end
      private_class_method :collect_gem_specs
    end
  end
end
