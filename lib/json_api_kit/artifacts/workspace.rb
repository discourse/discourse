# frozen_string_literal: true

module JsonApiKit
  module Artifacts
    class Workspace
      UnsafePath = Class.new(Error)

      def initialize(owned_directories:, root: Rails.root)
        root_path = Pathname(root)
        @directories =
          owned_directories.map do
            Directory.new(root: root_path, owned_directory: OwnedDirectory.wrap(it))
          end
      end

      def read
        directories.each(&:verify_safe!)
        directories.each_with_object({}) { |directory, files| files.merge!(directory.files) }
      end

      def apply(changes)
        writes = changes.writes.transform_keys { target_for(it) }
        deletions = changes.obsolete.map { target_for(it) }

        directories.each(&:verify_safe!)
        writes.each_key(&:verify_safe!)
        deletions.each(&:verify_safe!)

        writes.each { |target, content| target.write(content) }
        deletions.each(&:delete)
      end

      private

      attr_reader :directories

      def target_for(raw_path)
        path = Pathname(raw_path).cleanpath
        directory = directories.detect { it.contains?(path) } or
          raise UnsafePath, "Refusing to write or delete unowned path #{path}."

        directory.target(path)
      end

      class Directory < Data.define(:root, :owned_directory)
        PLUGINS = Pathname("plugins")
        private_constant :PLUGINS

        def contains?(path) = owned_directory.contains?(path)

        def target(path) = Target.new(root:, owned_directory:, path:)

        def verify_safe!
          owned_directory.path.descend do |ancestor|
            location = root.join(ancestor)

            if location.symlink? && !plugin_root?(ancestor)
              raise UnsafePath, "Refusing to operate through symlinked directory #{ancestor}."
            end

            if (location.symlink? || location.exist?) && !location.directory?
              raise UnsafePath, "Refusing to operate through non-directory #{ancestor}."
            end
          end
        end

        def files
          location = root.join(owned_directory.path)
          return {} unless location.directory?

          location
            .glob("**/*")
            .sort
            .each_with_object({}) do |entry, contents|
              path = entry.relative_path_from(root)
              raise UnsafePath, "Refusing to follow symlink #{path}." if entry.symlink?

              contents[path] = entry.read if entry.file?
            end
        end

        private

        def plugin_root?(ancestor) = ancestor.dirname == PLUGINS
      end
      private_constant :Directory

      class Target < Data.define(:root, :owned_directory, :path)
        def verify_safe!
          owned_entries = path.descend.select { owned_directory.contains?(it) }
          ancestors = owned_entries[0...-1]

          if owned_entries.any? { location(it).symlink? }
            raise UnsafePath, "Refusing to write or delete through symlink #{path}."
          end

          if (blocker = ancestors.detect { location(it).exist? && !location(it).directory? })
            raise UnsafePath, "Refusing to operate through non-directory #{blocker}."
          end

          if location.exist? && !location.file?
            raise UnsafePath, "Refusing to replace non-file #{path}."
          end
        end

        def write(content)
          location.dirname.mkpath
          # Unlink before writing so an existing hard link is replaced rather than mutated in place.
          location.delete if location.exist?
          location.write(content)
        end

        def delete
          location.delete if location.exist?
          prune_empty_ancestors
        end

        private

        def location(relative_path = path) = root.join(relative_path)

        def prune_empty_ancestors
          path.dirname.ascend do |ancestor|
            break unless owned_directory.contains_directory?(ancestor)

            ancestor_location = location(ancestor)
            if ancestor_location.symlink? || !ancestor_location.directory? ||
                 !ancestor_location.empty?
              break
            end

            ancestor_location.rmdir
          end
        end
      end
      private_constant :Target
    end
  end
end
