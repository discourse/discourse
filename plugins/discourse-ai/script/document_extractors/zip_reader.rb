# frozen_string_literal: true

require "zip"

module DiscourseAi
  module DocumentExtractors
    class ZipReader
      CHUNK_SIZE = 65_536

      class EntryTooLargeError < StandardError
      end

      class TooManyEntriesError < StandardError
      end

      def self.open(path, max_entries:, max_total_bytes:)
        if ::Zip.respond_to?(:validate_declared_number_of_entries=)
          ::Zip.validate_declared_number_of_entries = true
        end

        if ::Zip::File.respond_to?(:count_entries) && ::Zip::File.count_entries(path) > max_entries
          raise TooManyEntriesError, "Zip archive has too many entries (limit: #{max_entries})"
        end

        ::Zip::File.open(path) do |zip_file|
          if zip_file.size > max_entries
            raise TooManyEntriesError, "Zip archive has too many entries (limit: #{max_entries})"
          end

          yield new(zip_file, max_total_bytes:)
        end
      end

      def initialize(zip_file, max_total_bytes:)
        @zip_file = zip_file
        @max_total_bytes = max_total_bytes
        @total_bytes_read = 0
      end

      def entries
        @zip_file.entries
      end

      def find_entry(name)
        @zip_file.find_entry(name) || find_prefixed_entry(name)
      end

      def read_entry(entry, max_bytes:)
        if entry.size > max_bytes
          raise EntryTooLargeError, "Zip entry #{entry.name.inspect} exceeds #{max_bytes} bytes"
        end

        output = +""
        entry.get_input_stream do |stream|
          while (chunk = stream.read(CHUNK_SIZE))
            if output.bytesize + chunk.bytesize > max_bytes
              raise EntryTooLargeError, "Zip entry #{entry.name.inspect} exceeds #{max_bytes} bytes"
            end

            @total_bytes_read += chunk.bytesize
            if @total_bytes_read > @max_total_bytes
              raise EntryTooLargeError,
                    "Zip archive decompressed size exceeds #{@max_total_bytes} bytes"
            end

            output << chunk
          end
        end

        output
      end

      private

      def find_prefixed_entry(name)
        root_prefix && @zip_file.find_entry("#{root_prefix}#{name}")
      end

      def root_prefix
        return @root_prefix if defined?(@root_prefix)

        @root_prefix = compute_root_prefix
      end

      def compute_root_prefix
        names = entries.map(&:name).reject { |name| metadata_entry?(name) }
        first_segment, separator, _rest = names.first.to_s.partition("/")
        return if separator.empty?

        prefix = "#{first_segment}/"
        prefix if names.all? { |name| name.start_with?(prefix) }
      end

      def metadata_entry?(name)
        name.start_with?("__MACOSX/") || File.basename(name).start_with?(".")
      end
    end
  end
end
