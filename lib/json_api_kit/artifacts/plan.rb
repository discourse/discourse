# frozen_string_literal: true

module JsonApiKit
  module Artifacts
    class Plan
      Collision = Class.new(Error)
      UnownedPath = Class.new(Error)

      def initialize
        @files = {}
        @directory_claims = {}
      end

      def add(generator_name, generator)
        contribution = Contribution.new(generator_name, generator)
        contribution.directories.each { claim!(it, generator_name) }
        @files.merge!(contribution.files)
        self
      end

      def files = @files.dup.freeze

      def owned_directories = directory_claims.keys.sort_by(&:path).freeze

      private

      attr_reader :directory_claims

      def claim!(directory, generator_name)
        claimed_directory = directory_claims.each_key.detect { it.overlaps?(directory) }
        if claimed_directory
          raise Collision,
                "Owned directory #{directory} (:#{generator_name}) overlaps #{claimed_directory} (:#{directory_claims[claimed_directory]})."
        end

        directory_claims[directory] = generator_name
      end

      class Contribution
        attr_reader :directories

        def initialize(generator_name, generator)
          @generator_name = generator_name
          @generator = generator
          @directories = generator.owned_directories.map { OwnedDirectory.wrap(it) }
        end

        def files
          @files ||=
            generator
              .files
              .each_with_object({}) do |(raw_path, content), validated_files|
                path = Pathname(raw_path).cleanpath
                verify_owned!(path)
                verify_no_conflict!(path, validated_files)
                validated_files[path] = content
              end
        end

        private

        attr_reader :generator_name, :generator

        def verify_owned!(path)
          return if directories.any? { it.contains?(path) }

          raise UnownedPath,
                "Artifact #{path} from :#{generator_name} is outside its owned directories."
        end

        def verify_no_conflict!(path, validated_files)
          conflict =
            validated_files.each_key.detect { it == path || nested?(it, path) || nested?(path, it) }
          return unless conflict

          raise Collision, "Artifact #{path} (:#{generator_name}) conflicts with #{conflict}."
        end

        def nested?(child, parent) = child.to_s.start_with?("#{parent}/")
      end
      private_constant :Contribution
    end
  end
end
